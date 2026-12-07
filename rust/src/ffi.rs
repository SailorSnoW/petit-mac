use std::panic::{AssertUnwindSafe, catch_unwind};
use std::ptr;
use std::slice;

use crate::decoder::{ZstdDecodeError, decompress};

pub const PETIT_ZSTD_STATUS_OK: u32 = 0;
pub const PETIT_ZSTD_STATUS_DECOMPRESSION_FAILED: u32 = 1;
pub const PETIT_ZSTD_STATUS_OUTPUT_LIMIT_EXCEEDED: u32 = 2;
pub const PETIT_ZSTD_STATUS_TRUNCATED_FRAME: u32 = 3;
pub const PETIT_ZSTD_STATUS_INVALID_ARGUMENT: u32 = 4;

/// FFI result returned by [`petit_zstd_decompress`].
///
/// When `status == PETIT_ZSTD_STATUS_OK`, `(data_ptr, data_len)` holds the decompressed bytes.
/// On error, `(data_ptr, data_len)` holds an optional UTF-8 diagnostic message.
/// Callers must always release the buffer with [`petit_zstd_result_free`].
#[repr(C)]
pub struct PetitZstdResult {
    pub status: u32,
    pub data_ptr: *mut u8,
    pub data_len: usize,
}

impl PetitZstdResult {
    fn from_bytes(status: u32, bytes: Vec<u8>) -> Self {
        if bytes.is_empty() {
            return Self {
                status,
                data_ptr: ptr::null_mut(),
                data_len: 0,
            };
        }
        let boxed = bytes.into_boxed_slice();
        let data_len = boxed.len();
        let data_ptr = Box::into_raw(boxed).cast::<u8>();
        Self {
            status,
            data_ptr,
            data_len,
        }
    }

    fn error(status: u32, message: impl Into<String>) -> Self {
        Self::from_bytes(status, message.into().into_bytes())
    }
}

/// Decompresses a Zstandard byte buffer for C/Swift callers.
///
/// # Safety
/// - If `input_len > 0`, `input_ptr` must be non-null and valid for reads of `input_len` bytes
///   for the duration of this call.
/// - The returned [`PetitZstdResult`] must be freed once via [`petit_zstd_result_free`].
#[unsafe(no_mangle)]
pub unsafe extern "C" fn petit_zstd_decompress(
    input_ptr: *const u8,
    input_len: usize,
    max_output_bytes: usize,
) -> PetitZstdResult {
    let outcome = catch_unwind(AssertUnwindSafe(|| {
        if input_len == 0 {
            return PetitZstdResult::from_bytes(PETIT_ZSTD_STATUS_OK, Vec::new());
        }
        if input_ptr.is_null() {
            return PetitZstdResult::error(
                PETIT_ZSTD_STATUS_INVALID_ARGUMENT,
                "Input pointer was null with non-zero length.",
            );
        }

        // SAFETY: Caller guarantees `input_ptr` is valid for reads of `input_len` bytes
        // when `input_len > 0`, and we checked `input_ptr` is non-null above.
        let input = unsafe { slice::from_raw_parts(input_ptr, input_len) };

        match decompress(input, max_output_bytes) {
            Ok(decoded) => PetitZstdResult::from_bytes(PETIT_ZSTD_STATUS_OK, decoded),
            Err(ZstdDecodeError::OutputLimitExceeded(_)) => {
                PetitZstdResult::from_bytes(PETIT_ZSTD_STATUS_OUTPUT_LIMIT_EXCEEDED, Vec::new())
            }
            Err(ZstdDecodeError::TruncatedFrame) => {
                PetitZstdResult::from_bytes(PETIT_ZSTD_STATUS_TRUNCATED_FRAME, Vec::new())
            }
            Err(ZstdDecodeError::DecompressionFailed(reason)) => {
                PetitZstdResult::error(PETIT_ZSTD_STATUS_DECOMPRESSION_FAILED, reason)
            }
        }
    }));

    match outcome {
        Ok(result) => result,
        Err(_) => PetitZstdResult::error(
            PETIT_ZSTD_STATUS_DECOMPRESSION_FAILED,
            "Internal panic while decompressing Zstandard stream.",
        ),
    }
}

/// Releases a buffer allocated by [`petit_zstd_decompress`].
///
/// # Safety
/// - `result` must have been returned by [`petit_zstd_decompress`] and not previously freed.
/// - Passing a null `data_ptr` or zero `data_len` is a safe no-op.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn petit_zstd_result_free(result: PetitZstdResult) {
    if result.data_ptr.is_null() || result.data_len == 0 {
        return;
    }

    // SAFETY: `data_ptr` and `data_len` were produced by `Box::into_raw(Vec::into_boxed_slice())`
    // in `PetitZstdResult::from_bytes` and are reclaimed exactly once here.
    unsafe {
        let slice_ptr = ptr::slice_from_raw_parts_mut(result.data_ptr, result.data_len);
        drop(Box::from_raw(slice_ptr));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ffi_roundtrip_and_free() {
        let payload = b"Petit Planet";
        let mut frame = vec![0x28, 0xB5, 0x2F, 0xFD, 0x20, 0x0C, 0x61, 0x00, 0x00];
        frame.extend_from_slice(payload);

        // SAFETY: `frame` is a valid slice for the duration of the FFI call.
        let result = unsafe { petit_zstd_decompress(frame.as_ptr(), frame.len(), 1024) };
        assert_eq!(result.status, PETIT_ZSTD_STATUS_OK);
        assert_eq!(result.data_len, payload.len());
        // SAFETY: `result` holds a valid allocated buffer of `data_len` bytes until freed below.
        let decoded = unsafe { slice::from_raw_parts(result.data_ptr, result.data_len) };
        assert_eq!(decoded, payload);
        // SAFETY: `result` was returned by `petit_zstd_decompress` and is freed once.
        unsafe { petit_zstd_result_free(result) };
    }

    #[test]
    fn ffi_handles_null_and_empty_inputs() {
        // SAFETY: Zero length does not dereference `input_ptr`.
        let empty = unsafe { petit_zstd_decompress(ptr::null(), 0, 1024) };
        assert_eq!(empty.status, PETIT_ZSTD_STATUS_OK);
        assert!(empty.data_ptr.is_null());
        assert_eq!(empty.data_len, 0);
        // SAFETY: Null pointer free is a no-op.
        unsafe { petit_zstd_result_free(empty) };

        // SAFETY: Non-zero length with null pointer is validated before dereferencing.
        let invalid = unsafe { petit_zstd_decompress(ptr::null(), 8, 1024) };
        assert_eq!(invalid.status, PETIT_ZSTD_STATUS_INVALID_ARGUMENT);
        assert!(!invalid.data_ptr.is_null());
        // SAFETY: `invalid` was returned by `petit_zstd_decompress` and is freed once.
        unsafe { petit_zstd_result_free(invalid) };
    }
}
