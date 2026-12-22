/* Tern: replaces the OpenSSH file with the same name. The caller of bcrypt_pbkdf supplies SHA-512. See README.md. */
#ifndef TERN_CRYPTO_API_H
#define TERN_CRYPTO_API_H

#define crypto_hash_sha512_BYTES 64
/* `sha512` is the last parameter of bcrypt_pbkdf(). */
#define crypto_hash_sha512(out, in, inlen) sha512((out), (const uint8_t *)(in), (inlen))

#endif
