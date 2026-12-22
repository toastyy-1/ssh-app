/* Tern: small replacements for functions that do not exist on each system. */
#include <stdint.h>
#include <stdlib.h>
#if defined(__linux__)
#include <unistd.h>
#endif

#include "CBcryptPBKDF.h"

void tern_freezero(void *bytes, size_t length);
void tern_random(void *bytes, size_t length);

void tern_wipe(void *bytes, size_t length) {
    volatile uint8_t *byte = bytes;
    while (length-- > 0) *byte++ = 0;
}

void tern_freezero(void *bytes, size_t length) {
    if (bytes == NULL) return;
    tern_wipe(bytes, length);
    free(bytes);
}

/* bcrypt_pbkdf() fills the key with random bytes when it fails, for a caller that does not check the result. */
void tern_random(void *bytes, size_t length) {
#if defined(__linux__)
    uint8_t *next = bytes;
    while (length > 0) {
        size_t count = length < 256 ? length : 256;
        if (getentropy(next, count) != 0) abort();
        next += count;
        length -= count;
    }
#else
    arc4random_buf(bytes, length);
#endif
}
