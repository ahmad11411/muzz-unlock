// PinningBypass — C-function interposition, no fishhook needed.
// Kills the two paths ~all iOS pinning implementations go through:
//   SecTrustEvaluateWithError / SecTrustEvaluate  (Security.framework)
//   SSL_CTX_set_verify                            (BoringSSL / OpenSSL callers)
//
// Use with mitmproxy to see whether a limit is enforced client- or server-side.

#import <Foundation/Foundation.h>
#import <Security/Security.h>
#include <dlfcn.h>

#define DYLD_INTERPOSE(_replacement, _replacee)                                  \
    __attribute__((used)) static struct {                                        \
        const void *replacement;                                                 \
        const void *replacee;                                                    \
    } _interpose_##_replacee __attribute__((section("__DATA,__interpose"))) = {  \
        (const void *)(unsigned long)&_replacement,                              \
        (const void *)(unsigned long)&_replacee};

#pragma mark - Security.framework

static OSStatus (*orig_SecTrustEvaluate)(SecTrustRef, SecTrustResultType *);

static OSStatus my_SecTrustEvaluate(SecTrustRef trust, SecTrustResultType *result) {
    if (result) *result = kSecTrustResultProceed;
    return errSecSuccess;
}
DYLD_INTERPOSE(my_SecTrustEvaluate, SecTrustEvaluate)

static bool (*orig_SecTrustEvaluateWithError)(SecTrustRef, CFErrorRef *);

static bool my_SecTrustEvaluateWithError(SecTrustRef trust, CFErrorRef *error) {
    if (error) *error = NULL;
    return true;
}
DYLD_INTERPOSE(my_SecTrustEvaluateWithError, SecTrustEvaluateWithError)

static OSStatus (*orig_SecTrustGetResult)(SecTrustRef, SecTrustResultType *);

static OSStatus my_SecTrustGetResult(SecTrustRef trust, SecTrustResultType *result) {
    if (result) *result = kSecTrustResultProceed;
    return errSecSuccess;
}
DYLD_INTERPOSE(my_SecTrustGetResult, SecTrustGetResult)

#pragma mark - SSL

// void SSL_CTX_set_verify(SSL_CTX *ctx, int mode, int (*cb)(int, X509_STORE_CTX *));
typedef void (*ssl_ctx_set_verify_t)(void *, int, void *);
static ssl_ctx_set_verify_t orig_SSL_CTX_set_verify;

static void my_SSL_CTX_set_verify(void *ctx, int mode, void *cb) {
    if (!orig_SSL_CTX_set_verify) orig_SSL_CTX_set_verify = dlsym(RTLD_NEXT, "SSL_CTX_set_verify");
    if (orig_SSL_CTX_set_verify) orig_SSL_CTX_set_verify(ctx, 0 /* SSL_VERIFY_NONE */, NULL);
}
DYLD_INTERPOSE(my_SSL_CTX_set_verify, SSL_CTX_set_verify)

// int SSL_set_verify(SSL *ssl, int mode, int (*cb)(int, X509_STORE_CTX *));
typedef void (*ssl_set_verify_t)(void *, int, void *);
static ssl_set_verify_t orig_SSL_set_verify;

static void my_SSL_set_verify(void *ssl, int mode, void *cb) {
    if (!orig_SSL_set_verify) orig_SSL_set_verify = dlsym(RTLD_NEXT, "SSL_set_verify");
    if (orig_SSL_set_verify) orig_SSL_set_verify(ssl, 0, NULL);
}
DYLD_INTERPOSE(my_SSL_set_verify, SSL_set_verify)

__attribute__((constructor))
static void pinning_init(void) {
    // Optional: also blanket-trust NSURLAuthenticationMethodServerTrust handlers
    // that compare certificate hashes in ObjC. Left to per-app rules.
    NSLog(@"[PinningBypass] loaded");
}
