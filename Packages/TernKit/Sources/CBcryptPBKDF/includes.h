/* Tern: replaces the OpenSSH file with the same name, which needs `configure`. See README.md. */
#ifndef TERN_INCLUDES_H
#define TERN_INCLUDES_H

#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/types.h>

#include "CBcryptPBKDF.h"

/* Own names, so that a system library or BoringSSL cannot have the same symbols. */
#define bcrypt_pbkdf tern_bcrypt_pbkdf
#define Blowfish_encipher tern_Blowfish_encipher
#define Blowfish_decipher tern_Blowfish_decipher
#define Blowfish_initstate tern_Blowfish_initstate
#define Blowfish_expand0state tern_Blowfish_expand0state
#define Blowfish_expandstate tern_Blowfish_expandstate
#define Blowfish_stream2word tern_Blowfish_stream2word
#define blf_key tern_blf_key
#define blf_enc tern_blf_enc
#define blf_dec tern_blf_dec
#define blf_ecb_encrypt tern_blf_ecb_encrypt
#define blf_ecb_decrypt tern_blf_ecb_decrypt
#define blf_cbc_encrypt tern_blf_cbc_encrypt
#define blf_cbc_decrypt tern_blf_cbc_decrypt

/* Functions that exist only on some systems. */
#undef explicit_bzero
#define explicit_bzero tern_wipe
#undef freezero
#define freezero tern_freezero
#undef arc4random_buf
#define arc4random_buf tern_random

void tern_freezero(void *bytes, size_t length);
void tern_random(void *bytes, size_t length);

#include "blf.h"

#endif
