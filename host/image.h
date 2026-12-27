#ifndef IMAGE_H
#define IMAGE_H
#include <stddef.h>
#include <stdint.h>
typedef struct { uint8_t *data; size_t size; uint64_t va; } Seg;
typedef struct { Seg seg[32]; int n; } Image;
/* NULL on success, or the reason. Accepts ELF or an already decrypted SELF. */
const char *image_load(Image *im, const char *path);
void image_free(Image *im);
const uint8_t *image_find_tdb(const Image *im, size_t *avail);
#endif
