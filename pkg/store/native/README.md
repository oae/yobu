# SQLCipher 4.14.0 (SQLite 3.51.3)

`sqlite3.c` is the unmodified amalgamation of the official release, the same version today's Rust app bundles.

- Source: https://github.com/sqlcipher/sqlcipher/archive/refs/tags/v4.14.0.tar.gz
  sha256 `67fb27e967a4a6968c0905691c89c908e7250dddc581b887c19ef981c737e473`
- Made with, in an empty folder beside the unpacked source (needs `tclsh`):

  ```
  ../src/configure --with-tempstore=yes LDFLAGS=-lcrypto \
    CFLAGS="-DSQLITE_HAS_CODEC -DSQLITE_EXTRA_INIT=sqlcipher_extra_init -DSQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown"
  make sqlite3.c
  ```
- Result: sha256 `ea0bf0b08f688ca5d9312b2e33e7f81b3f4ae54b5016fb062ae1f2632a30a1b9`

`../package.blood` compiles it with SQLCipher's own OpenSSL provider against the system libcrypto
(build: OpenSSL headers; run: the same major version of `libcrypto` as at the build). The `SQLITE_OMIT_*` flags there are only
those that do not touch the generated parser, so the amalgamation needs no rebuild for them. `OMIT_MEMLOCK` leaves out an
mlock and a munlock for every allocation; `systemd/yobu.service` keeps the daemon out of swap as a whole.

Licences: SQLCipher is BSD style (`LICENSE.txt`), SQLite is in the public domain.
