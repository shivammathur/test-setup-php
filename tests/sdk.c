#include <lzma.h>
#include <tiffio.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    uint8_t original[128], compressed[1024], actual[128];
    size_t encoded = 0, input = 0, decoded = 0;
    uint64_t memory_limit = UINT64_MAX;
    unsigned i;
    TIFF *tiff;
    for (i = 0; i < sizeof(original); ++i) original[i] = (uint8_t)(i ^ 42);
    if (strcmp(lzma_version_string(), "5.8.5") || LZMA_VERSION != lzma_version_number()) return 1;
    if (lzma_easy_buffer_encode(3, LZMA_CHECK_CRC64, NULL, original, sizeof(original),
        compressed, &encoded, sizeof(compressed)) != LZMA_OK) return 2;
    if (lzma_stream_buffer_decode(&memory_limit, 0, NULL, compressed, &input, encoded,
        actual, &decoded, sizeof(actual)) != LZMA_OK || input != encoded
        || decoded != sizeof(original) || memcmp(original, actual, decoded)) return 3;

    tiff = TIFFOpen("roundtrip.tif", "w");
    if (!tiff) return 4;
    if (!TIFFSetField(tiff, TIFFTAG_IMAGEWIDTH, (uint32_t)sizeof(original))
        || !TIFFSetField(tiff, TIFFTAG_IMAGELENGTH, (uint32_t)1)
        || !TIFFSetField(tiff, TIFFTAG_BITSPERSAMPLE, 8)
        || !TIFFSetField(tiff, TIFFTAG_SAMPLESPERPIXEL, 1)
        || !TIFFSetField(tiff, TIFFTAG_PLANARCONFIG, PLANARCONFIG_CONTIG)
        || !TIFFSetField(tiff, TIFFTAG_PHOTOMETRIC, PHOTOMETRIC_MINISBLACK)
        || !TIFFSetField(tiff, TIFFTAG_COMPRESSION, COMPRESSION_LZMA)
        || TIFFWriteScanline(tiff, original, 0, 0) < 0) return 5;
    TIFFClose(tiff);
    tiff = TIFFOpen("roundtrip.tif", "r");
    if (!tiff) return 6;
    memset(actual, 0, sizeof(actual));
    if (TIFFReadScanline(tiff, actual, 0, 0) < 0 || memcmp(original, actual, sizeof(actual))) return 7;
    TIFFClose(tiff);
    return remove("roundtrip.tif") != 0;
}
