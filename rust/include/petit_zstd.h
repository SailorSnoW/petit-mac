#ifndef PETIT_ZSTD_H
#define PETIT_ZSTD_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

static const uint32_t PETIT_ZSTD_STATUS_OK = 0;
static const uint32_t PETIT_ZSTD_STATUS_DECOMPRESSION_FAILED = 1;
static const uint32_t PETIT_ZSTD_STATUS_OUTPUT_LIMIT_EXCEEDED = 2;
static const uint32_t PETIT_ZSTD_STATUS_TRUNCATED_FRAME = 3;
static const uint32_t PETIT_ZSTD_STATUS_INVALID_ARGUMENT = 4;

typedef struct PetitZstdResult {
    uint32_t status;
    uint8_t *data_ptr;
    size_t data_len;
} PetitZstdResult;

PetitZstdResult petit_zstd_decompress(
    const uint8_t *input_ptr,
    size_t input_len,
    size_t max_output_bytes
);

void petit_zstd_result_free(PetitZstdResult result);

#ifdef __cplusplus
}
#endif

#endif /* PETIT_ZSTD_H */
