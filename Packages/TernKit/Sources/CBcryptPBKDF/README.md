# CBcryptPBKDF

`bcrypt_pbkdf` from OpenBSD. Tern uses it for one task: to open OpenSSH private key files that have a passphrase.

## Origin

OpenSSH portable, tag `V_10_6_P2`, folder `openbsd-compat/`:

| File | Licence |
|---|---|
| `bcrypt_pbkdf.c` | ISC, (c) 2013 Ted Unangst |
| `blowfish.c`, `blf.h` | BSD 3-clause, (c) 1997 Niels Provos |

The licence text is at the top of each file.

## Changes

`blowfish.c` and `blf.h` are byte for byte the original files.

`bcrypt_pbkdf.c` has two changes. It clears `sha2pass` and `sha2salt` at the end. And `bcrypt_pbkdf()` has a new last parameter `tern_sha512 sha512`. OpenSSH links its own
SHA-512 there. We pass the SHA-512 of CryptoKit or swift-crypto.

These files are ours. They replace the parts that OpenSSH makes with `configure`:

| File | Function |
|---|---|
| `includes.h` | Standard headers. Gives all functions the prefix `tern_`, so that no other library can have the same symbol. |
| `crypto_api.h` | Sends `crypto_hash_sha512` to the parameter `sha512`. |
| `compat.c` | `explicit_bzero`, `freezero` and `arc4random_buf` for iOS, macOS and Linux. |
| `include/CBcryptPBKDF.h` | The interface for Swift. |

## Update

Copy the three files from the new tag, add the parameter again, and run `swift test --filter TernKeysTests`.
