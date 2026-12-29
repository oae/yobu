/* The cryptography of SQLCipher on Windows: what Windows itself has (CNG), in place of OpenSSL. A history written with the
   one can be read with the other. */
#ifdef _WIN32
#include <windows.h>
#include <bcrypt.h>
#include <string.h>

/* From sqlite3.c, which has no header for it. */
typedef struct provider {
  int (*init)(void);
  void (*shutdown)(void);
  const char *(*name)(void *);
  int (*add_random)(void *, const void *, int);
  int (*random)(void *, void *, int);
  int (*hmac)(void *, int, const unsigned char *, int, const unsigned char *, int, const unsigned char *, int, unsigned char *);
  int (*kdf)(void *, int, const unsigned char *, int, const unsigned char *, int, int, int, unsigned char *);
  int (*cipher)(void *, int, const unsigned char *, int, const unsigned char *, const unsigned char *, int, unsigned char *);
  const char *(*cipher_name)(void *);
  int (*key_size)(void *);
  int (*iv_size)(void *);
  int (*block_size)(void *);
  int (*hmac_size)(void *, int);
  int (*open)(void **);
  int (*close)(void **);
  int (*fips)(void *);
  const char *(*version)(void *);
  struct provider *next;
} provider;
enum { OK = 0, WRONG = 1, IV = 16, KEY = 32 };

/* SHA-1, SHA-256 and SHA-512, as SQLCipher numbers them. */
static int size_of(void *ctx, int how) { return how == 0 ? 20 : how == 1 ? 32 : how == 2 ? 64 : 0; }
static BCRYPT_ALG_HANDLE hash_of(int how) {
  return how == 0 ? BCRYPT_HMAC_SHA1_ALG_HANDLE : how == 1 ? BCRYPT_HMAC_SHA256_ALG_HANDLE : how == 2 ? BCRYPT_HMAC_SHA512_ALG_HANDLE : NULL;
}
static const char *name(void *ctx) { return "cng"; }
static const char *version(void *ctx) { return "1"; }
static const char *cipher_name(void *ctx) { return "AES-256-CBC"; }
static int key_size(void *ctx) { return KEY; }
static int iv_size(void *ctx) { return IV; }
static int none(void *ctx) { return 0; }
static int nothing(void **ctx) { return OK; }
/* Windows gathers its own. */
static int add_random(void *ctx, const void *p, int n) { return OK; }
static int give_random(void *ctx, void *p, int n) {
  return BCryptGenRandom(NULL, p, n, BCRYPT_USE_SYSTEM_PREFERRED_RNG) == 0 ? OK : WRONG;
}

static int hmac(void *ctx, int how, const unsigned char *key, int key_n, const unsigned char *a, int a_n, const unsigned char *b, int b_n,
                unsigned char *out) {
  BCRYPT_HASH_HANDLE h = NULL;
  BCRYPT_ALG_HANDLE alg = hash_of(how);
  if (!alg || !a || BCryptCreateHash(alg, &h, NULL, 0, (PUCHAR)key, key_n, 0) != 0) return WRONG;
  int ok = BCryptHashData(h, (PUCHAR)a, a_n, 0) == 0 && (!b || BCryptHashData(h, (PUCHAR)b, b_n, 0) == 0)
    && BCryptFinishHash(h, out, size_of(ctx, how), 0) == 0;
  BCryptDestroyHash(h);
  return ok ? OK : WRONG;
}

static int kdf(void *ctx, int how, const unsigned char *pass, int pass_n, const unsigned char *salt, int salt_n, int times, int n, unsigned char *out) {
  BCRYPT_ALG_HANDLE alg = hash_of(how);
  if (!alg || times < 1) return WRONG;
  return BCryptDeriveKeyPBKDF2(alg, (PUCHAR)pass, pass_n, (PUCHAR)salt, salt_n, times, out, n, 0) == 0 ? OK : WRONG;
}

/* `mode` 1 encrypts. There is no padding: a page is whole blocks. */
static int cipher(void *ctx, int mode, const unsigned char *key, int key_n, const unsigned char *iv, const unsigned char *in, int n, unsigned char *out) {
  BCRYPT_KEY_HANDLE k = NULL;
  unsigned char now[IV]; /* It is changed on the way. */
  ULONG got = 0;
  if (key_n != KEY || BCryptGenerateSymmetricKey(BCRYPT_AES_CBC_ALG_HANDLE, &k, NULL, 0, (PUCHAR)key, key_n, 0) != 0) return WRONG;
  memcpy(now, iv, IV);
  NTSTATUS s = mode ? BCryptEncrypt(k, (PUCHAR)in, n, NULL, now, IV, out, n, &got, 0) : BCryptDecrypt(k, (PUCHAR)in, n, NULL, now, IV, out, n, &got, 0);
  BCryptDestroyKey(k);
  return s == 0 && got == (ULONG)n ? OK : WRONG;
}

int yobu_cng(provider *p) {
  *p = (provider){ .name = name, .add_random = add_random, .random = give_random, .hmac = hmac, .kdf = kdf, .cipher = cipher, .cipher_name = cipher_name,
    .key_size = key_size, .iv_size = iv_size, .block_size = iv_size, .hmac_size = size_of, .open = nothing, .close = nothing, .fips = none, .version = version,
    .next = p->next };
  return OK;
}
#endif
