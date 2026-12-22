#ifndef TERN_CBCRYPT_PBKDF_H
#define TERN_CBCRYPT_PBKDF_H

#include <stddef.h>
#include <stdint.h>

/// Writes the 64-byte SHA-512 hash of `length` bytes to `digest`. The caller supplies it, so that this target contains
/// no second copy of SHA-512 and needs no crypto library.
typedef void (*tern_sha512)(uint8_t *_Nonnull digest, const uint8_t *_Nonnull bytes, size_t length);

/// The key derivation of encrypted OpenSSH private keys. Returns 0, or -1 if an argument is not valid.
int tern_bcrypt_pbkdf(const char *_Nonnull pass, size_t passlen, const uint8_t *_Nonnull salt, size_t saltlen,
                      uint8_t *_Nonnull key, size_t keylen, unsigned int rounds, tern_sha512 _Nonnull sha512);

/// Overwrites memory with zeros. The compiler cannot remove this call.
void tern_wipe(void *_Nullable bytes, size_t length);

#endif
