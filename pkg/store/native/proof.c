/* Whether a release of Yobu is from Yobu: a signature (ECDSA on P-256 over SHA-256) and the SHA-256 of a file, each by the
   cryptography of the system. Nothing here is home-made, and no private key ever comes here.
   `key` is the point, 65 bytes that begin with 4; `sig` is r and s, 32 bytes each. */
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#include <bcrypt.h>

static int sum_of(const unsigned char *data, size_t n, unsigned char out[32]) {
  return n <= 0xffffffff && BCryptHash(BCRYPT_SHA256_ALG_HANDLE, NULL, 0, (PUCHAR)data, (ULONG)n, out, 32) == 0;
}
int yobu_proof(const unsigned char *key, const unsigned char *data, size_t n, const unsigned char *sig) {
  struct { BCRYPT_ECCKEY_BLOB head; unsigned char at[64]; } blob = { { BCRYPT_ECDSA_PUBLIC_P256_MAGIC, 32 } };
  unsigned char sum[32];
  BCRYPT_ALG_HANDLE alg = NULL;
  BCRYPT_KEY_HANDLE k = NULL;
  int ok = 0;
  if (key[0] != 4 || !sum_of(data, n, sum)) return 0;
  memcpy(blob.at, key + 1, 64);
  if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_ECDSA_P256_ALGORITHM, NULL, 0) != 0) return 0;
  if (BCryptImportKeyPair(alg, NULL, BCRYPT_ECCPUBLIC_BLOB, &k, (PUCHAR)&blob, sizeof blob, 0) == 0) {
    ok = BCryptVerifySignature(k, NULL, sum, 32, (PUCHAR)sig, 64, 0) == 0;
    BCryptDestroyKey(k);
  }
  BCryptCloseAlgorithmProvider(alg, 0);
  return ok;
}
typedef BCRYPT_HASH_HANDLE summer;
static int begin(summer *s) { return BCryptCreateHash(BCRYPT_SHA256_ALG_HANDLE, s, NULL, 0, NULL, 0, 0) == 0; }
static int more(summer *s, const unsigned char *b, size_t n) { return BCryptHashData(*s, (PUCHAR)b, (ULONG)n, 0) == 0; }
static int end(summer *s, unsigned char out[32]) { int ok = BCryptFinishHash(*s, out, 32, 0) == 0; BCryptDestroyHash(*s); return ok; }
static FILE *open_it(const char *path) {
  wchar_t w[1024];
  return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, w, 1024) > 0 ? _wfopen(w, L"rb") : NULL;
}

#elif defined(__APPLE__)
#include <CommonCrypto/CommonDigest.h>
#include <Security/Security.h>

int yobu_proof(const unsigned char *key, const unsigned char *data, size_t n, const unsigned char *sig) {
  const void *names[] = { kSecAttrKeyType, kSecAttrKeyClass }, *values[] = { kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeyClassPublic };
  CFDictionaryRef how = CFDictionaryCreate(NULL, names, values, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
  CFDataRef point = CFDataCreate(NULL, key, 65), text = CFDataCreate(NULL, data, (CFIndex)n), proof = CFDataCreate(NULL, sig, 64);
  SecKeyRef k = how && point ? SecKeyCreateWithData(point, how, NULL) : NULL;
  int ok = k && text && proof && SecKeyVerifySignature(k, kSecKeyAlgorithmECDSASignatureMessageRFC4754SHA256, text, proof, NULL);
  if (k) CFRelease(k);
  if (proof) CFRelease(proof);
  if (text) CFRelease(text);
  if (point) CFRelease(point);
  if (how) CFRelease(how);
  return ok;
}
typedef CC_SHA256_CTX summer;
static int begin(summer *s) { return CC_SHA256_Init(s); }
static int more(summer *s, const unsigned char *b, size_t n) { return CC_SHA256_Update(s, b, (CC_LONG)n); }
static int end(summer *s, unsigned char out[32]) { return CC_SHA256_Final(out, s); }
static FILE *open_it(const char *path) { return fopen(path, "rbe"); }

#else
#include <openssl/ecdsa.h>
#include <openssl/evp.h>
#include <openssl/x509.h>

int yobu_proof(const unsigned char *key, const unsigned char *data, size_t n, const unsigned char *sig) {
  /* What stands before the point of every public key on this curve (RFC 5480). */
  static const unsigned char head[] = { 0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01,
    0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03, 0x42, 0x00 };
  unsigned char whole[sizeof head + 65], *packed = NULL;
  const unsigned char *at = whole;
  memcpy(whole, head, sizeof head);
  memcpy(whole + sizeof head, key, 65);
  EVP_PKEY *k = d2i_PUBKEY(NULL, &at, sizeof whole);
  ECDSA_SIG *pair = ECDSA_SIG_new();
  BIGNUM *r = BN_bin2bn(sig, 32, NULL), *s = BN_bin2bn(sig + 32, 32, NULL);
  EVP_MD_CTX *c = EVP_MD_CTX_new();
  int ok = 0, len = 0;
  if (pair && r && s && ECDSA_SIG_set0(pair, r, s)) { r = s = NULL; len = i2d_ECDSA_SIG(pair, &packed); }
  if (k && c && len > 0 && EVP_DigestVerifyInit(c, NULL, EVP_sha256(), NULL, k) == 1) ok = EVP_DigestVerify(c, packed, (size_t)len, data, n) == 1;
  OPENSSL_free(packed);
  EVP_MD_CTX_free(c);
  BN_free(r);
  BN_free(s);
  ECDSA_SIG_free(pair);
  EVP_PKEY_free(k);
  return ok;
}
typedef EVP_MD_CTX *summer;
static int begin(summer *s) { *s = EVP_MD_CTX_new(); return *s && EVP_DigestInit_ex(*s, EVP_sha256(), NULL) == 1; }
static int more(summer *s, const unsigned char *b, size_t n) { return EVP_DigestUpdate(*s, b, n) == 1; }
static int end(summer *s, unsigned char out[32]) { int ok = EVP_DigestFinal_ex(*s, out, NULL) == 1; EVP_MD_CTX_free(*s); return ok; }
static FILE *open_it(const char *path) { return fopen(path, "rbe"); }
#endif

/* The SHA-256 of the file at `path`, which ends with a 0. How long it is, or -1 when it cannot be read or is longer than `most`. */
long long yobu_sum(const char *path, long long most, unsigned char *out) {
  static unsigned char room[1 << 18];
  long long all = 0;
  summer s;
  FILE *f = open_it(path);
  if (!f) return -1;
  int begun = begin(&s), ok = begun;
  for (size_t n; ok && (n = fread(room, 1, sizeof room, f)) > 0;) { all += (long long)n; ok = all <= most && more(&s, room, n); }
  ok = ok && !ferror(f);
  fclose(f);
  if (begun) ok = end(&s, out) && ok;
  return ok ? all : -1;
}
