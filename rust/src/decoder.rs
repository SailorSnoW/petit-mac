#![forbid(unsafe_code)]

use std::fmt;
use std::io::{Cursor, ErrorKind, Read};

use ruzstd::decoding::errors::{
    BlockHeaderReadError, DecodeBlockContentError, DecompressBlockError, FrameDecoderError,
    ReadFrameHeaderError,
};
use ruzstd::decoding::{BlockDecodingStrategy, FrameDecoder};

const DRAIN_CHUNK_BYTES: usize = 65_536;

/// Errors produced while decompressing a Zstandard stream.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ZstdDecodeError {
    /// Decompression failed because the stream is invalid or corrupted.
    DecompressionFailed(String),
    /// Decompressed payload exceeded the configured byte limit.
    OutputLimitExceeded(usize),
    /// Input ended before the Zstandard frame completed.
    TruncatedFrame,
}

impl fmt::Display for ZstdDecodeError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::DecompressionFailed(reason) => {
                write!(f, "Zstandard decompression failed: {reason}")
            }
            Self::OutputLimitExceeded(limit) => {
                write!(
                    f,
                    "Decompressed payload exceeded safety limit ({limit} bytes)."
                )
            }
            Self::TruncatedFrame => {
                write!(f, "Zstandard stream ended before frame completion.")
            }
        }
    }
}

impl std::error::Error for ZstdDecodeError {}

/// Decompresses one or more concatenated Zstandard frames (including skippable frames)
/// from `input`, enforcing `max_output_bytes` as an upper bound on output size.
pub fn decompress(input: &[u8], max_output_bytes: usize) -> Result<Vec<u8>, ZstdDecodeError> {
    if input.is_empty() {
        return Ok(Vec::new());
    }

    let mut cursor = Cursor::new(input);
    let mut frame_decoder = FrameDecoder::new();
    let mut output = Vec::new();
    let mut scratch = vec![0u8; DRAIN_CHUNK_BYTES];

    while (cursor.position() as usize) < input.len() {
        match frame_decoder.reset(&mut cursor) {
            Ok(()) => {}
            Err(FrameDecoderError::ReadFrameHeaderError(ReadFrameHeaderError::SkipFrame {
                length,
                ..
            })) => {
                let remaining = input.len().saturating_sub(cursor.position() as usize);
                let skip_len = usize::try_from(length).map_err(|_| {
                    ZstdDecodeError::DecompressionFailed(format!(
                        "skippable frame length overflow: {length}"
                    ))
                })?;
                if remaining < skip_len {
                    return Err(ZstdDecodeError::TruncatedFrame);
                }
                cursor.set_position(cursor.position().saturating_add(u64::from(length)));
                continue;
            }
            Err(err) => return Err(classify_frame_error(err)),
        }

        // Fail fast if the frame header declares an uncompressed size beyond our limit.
        let declared_size = frame_decoder.content_size();
        if declared_size > 0 {
            let projected = (output.len() as u64).saturating_add(declared_size);
            if projected > max_output_bytes as u64 {
                return Err(ZstdDecodeError::OutputLimitExceeded(max_output_bytes));
            }
            if let Ok(extra) = usize::try_from(declared_size) {
                // Cap preallocation so malformed headers cannot trigger huge upfront reservations.
                output.reserve(extra.min(4 * 1024 * 1024));
            }
        }

        while !frame_decoder.is_finished() {
            frame_decoder
                .decode_blocks(&mut cursor, BlockDecodingStrategy::UptoBlocks(1))
                .map_err(classify_frame_error)?;

            drain_decoder(
                &mut frame_decoder,
                &mut scratch,
                &mut output,
                max_output_bytes,
            )?;
        }

        // Drain any bytes retained in the sliding window once the final block completes.
        drain_decoder(
            &mut frame_decoder,
            &mut scratch,
            &mut output,
            max_output_bytes,
        )?;

        // Verify optional content checksum (xxHash64 lower 32 bits) per RFC 8878.
        if let Some(expected) = frame_decoder.get_checksum_from_data()
            && let Some(actual) = frame_decoder.get_calculated_checksum()
            && expected != actual
        {
            return Err(ZstdDecodeError::DecompressionFailed(format!(
                "content checksum mismatch (expected 0x{expected:08x}, got 0x{actual:08x})"
            )));
        }
    }

    Ok(output)
}

fn drain_decoder(
    frame_decoder: &mut FrameDecoder,
    scratch: &mut [u8],
    output: &mut Vec<u8>,
    max_output_bytes: usize,
) -> Result<(), ZstdDecodeError> {
    while frame_decoder.can_collect() > 0 {
        let bytes_read = frame_decoder
            .read(scratch)
            .map_err(|err| ZstdDecodeError::DecompressionFailed(err.to_string()))?;
        if bytes_read == 0 {
            break;
        }
        let next_len = output
            .len()
            .checked_add(bytes_read)
            .ok_or(ZstdDecodeError::OutputLimitExceeded(max_output_bytes))?;
        if next_len > max_output_bytes {
            return Err(ZstdDecodeError::OutputLimitExceeded(max_output_bytes));
        }
        output.extend_from_slice(&scratch[..bytes_read]);
    }
    Ok(())
}

fn classify_frame_error(err: FrameDecoderError) -> ZstdDecodeError {
    if is_truncated_error(&err) {
        ZstdDecodeError::TruncatedFrame
    } else {
        ZstdDecodeError::DecompressionFailed(err.to_string())
    }
}

fn is_truncated_error(err: &FrameDecoderError) -> bool {
    match err {
        FrameDecoderError::ReadFrameHeaderError(
            ReadFrameHeaderError::MagicNumberReadError(io_err)
            | ReadFrameHeaderError::FrameDescriptorReadError(io_err)
            | ReadFrameHeaderError::WindowDescriptorReadError(io_err)
            | ReadFrameHeaderError::DictionaryIdReadError(io_err)
            | ReadFrameHeaderError::FrameContentSizeReadError(io_err),
        ) => io_err.kind() == ErrorKind::UnexpectedEof,
        FrameDecoderError::FailedToReadBlockHeader(BlockHeaderReadError::ReadError(io_err)) => {
            io_err.kind() == ErrorKind::UnexpectedEof
        }
        FrameDecoderError::FailedToReadBlockBody(
            DecodeBlockContentError::ReadError { source: io_err, .. }
            | DecodeBlockContentError::DecompressBlockError(
                DecompressBlockError::BlockContentReadError(io_err),
            ),
        ) => io_err.kind() == ErrorKind::UnexpectedEof,
        FrameDecoderError::FailedToReadChecksum(io_err) => {
            io_err.kind() == ErrorKind::UnexpectedEof
        }
        FrameDecoderError::FailedToSkipFrame => true,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::{ZstdDecodeError, decompress};
    use ruzstd::encoding::{CompressionLevel, compress_to_vec};

    #[test]
    fn empty_input_returns_empty_output() {
        let decoded = decompress(&[], 1024).expect("empty input should succeed");
        assert!(decoded.is_empty());
    }

    #[test]
    fn decompresses_valid_raw_block_frame_and_enforces_limit() {
        let payload = b"Petit Planet";
        let mut frame = vec![0x28, 0xB5, 0x2F, 0xFD, 0x20, 0x0C, 0x61, 0x00, 0x00];
        frame.extend_from_slice(payload);

        let decoded = decompress(&frame, 64 * 1024).expect("valid raw frame should decode");
        assert_eq!(decoded, payload);

        let err = decompress(&frame, 4).expect_err("limit should reject frame");
        assert_eq!(err, ZstdDecodeError::OutputLimitExceeded(4));
    }

    #[test]
    fn enforces_output_limit_without_declared_content_size() {
        // Frame with Single_Segment=0, FCS_Flag=0 (no declared FCS), Window_Descriptor=0x00 (1 KB),
        // followed by a 12-byte raw last block ("Petit Planet").
        let payload = b"Petit Planet";
        let mut frame = vec![0x28, 0xB5, 0x2F, 0xFD, 0x00, 0x00, 0x61, 0x00, 0x00];
        frame.extend_from_slice(payload);

        assert_eq!(decompress(&frame, 1024).unwrap(), payload);
        assert_eq!(
            decompress(&frame, 4).unwrap_err(),
            ZstdDecodeError::OutputLimitExceeded(4)
        );
    }

    #[test]
    fn decompresses_rle_frame_exceeding_chunk_buffer() {
        let frame = [
            0x28, 0xB5, 0x2F, 0xFD, // Magic
            0xA0, // Single_Segment=1, 4-byte FCS
            0x00, 0x00, 0x04, 0x00, // FCS = 262_144
            0x02, 0x00, 0x10, 0x41, // RLE block 1: 131_072 x 'A'
            0x03, 0x00, 0x10, 0x42, // Last RLE block 2: 131_072 x 'B'
        ];

        let decoded = decompress(&frame, 1024 * 1024).expect("RLE frame should decode");
        assert_eq!(decoded.len(), 262_144);
        assert!(decoded[..131_072].iter().all(|&b| b == 0x41));
        assert!(decoded[131_072..].iter().all(|&b| b == 0x42));
    }

    #[test]
    fn roundtrips_compressed_payload_and_concatenated_frames() {
        let part1 = b"Petit Planet Sophon chunk payload repeated repeated repeated! ".repeat(500);
        let part2 = b"Second concatenated frame with distinct content 1234567890.".repeat(250);

        let mut combined = compress_to_vec(&part1[..], CompressionLevel::Fastest);
        combined.extend_from_slice(&compress_to_vec(&part2[..], CompressionLevel::Fastest));

        let decoded = decompress(&combined, 16 * 1024 * 1024).expect("frames should decode");
        let mut expected = part1;
        expected.extend_from_slice(&part2);
        assert_eq!(decoded, expected);
    }

    #[test]
    fn skips_skippable_frame_before_data_frame() {
        // Skippable frame: magic 0x184D2A50 (LE), length 4, payload [1, 2, 3, 4]
        let mut stream = vec![0x50, 0x2A, 0x4D, 0x18, 0x04, 0x00, 0x00, 0x00, 1, 2, 3, 4];
        let payload = b"After skippable frame";
        stream.extend_from_slice(&compress_to_vec(&payload[..], CompressionLevel::Fastest));

        let decoded = decompress(&stream, 4096).expect("skippable frame should be ignored");
        assert_eq!(decoded, payload);
    }

    #[test]
    fn rejects_corrupt_magic_and_truncated_frames() {
        let corrupt = decompress(&[0xDE, 0xAD, 0xBE, 0xEF], 1024).unwrap_err();
        assert!(matches!(corrupt, ZstdDecodeError::DecompressionFailed(_)));

        // Valid header + raw block declaring 12 bytes, truncated to 4 bytes of payload.
        let mut truncated = vec![0x28, 0xB5, 0x2F, 0xFD, 0x20, 0x0C, 0x61, 0x00, 0x00];
        truncated.extend_from_slice(b"Peti");
        let trunc_err = decompress(&truncated, 1024).unwrap_err();
        assert_eq!(trunc_err, ZstdDecodeError::TruncatedFrame);

        // Truncated magic number (2 bytes).
        let short_err = decompress(&[0x28, 0xB5], 1024).unwrap_err();
        assert_eq!(short_err, ZstdDecodeError::TruncatedFrame);
    }

    #[test]
    fn detects_corrupted_content_checksum() {
        let payload = b"Checksum verified payload";
        let mut frame = compress_to_vec(&payload[..], CompressionLevel::Fastest);
        // ruzstd's encoder writes a 4-byte xxHash64 checksum by default when Content_Checksum_Flag is set;
        // construct an explicit frame with Content_Checksum_Flag (0x04) and a wrong checksum.
        let mut bad_checksum_frame = vec![
            0x28, 0xB5, 0x2F, 0xFD, // Magic
            0x24, // Single_Segment=1, Content_Checksum=1, 1-byte FCS
            0x04, // FCS = 4
            0x21, 0x00, 0x00, // Last raw block, 4 bytes
            b't', b'e', b's', b't', // Payload
            0x00, 0x00, 0x00, 0x00, // Invalid checksum
        ];
        // Ensure compress_to_vec roundtrips cleanly first.
        assert_eq!(decompress(&frame, 4096).unwrap(), payload);
        frame.clear();

        let err = decompress(&bad_checksum_frame, 4096).unwrap_err();
        assert!(matches!(err, ZstdDecodeError::DecompressionFailed(_)));

        // Truncating the checksum should report TruncatedFrame.
        bad_checksum_frame.truncate(bad_checksum_frame.len() - 2);
        assert_eq!(
            decompress(&bad_checksum_frame, 4096).unwrap_err(),
            ZstdDecodeError::TruncatedFrame
        );
    }
}
