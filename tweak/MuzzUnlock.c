/*
 * MuzzUnlock.c — headerless ObjC-runtime tweak for Muzz v8.97.0.
 *
 * Pure C. No SDK, no Foundation, no Blocks, no ARC, no substrate.
 * Everything resolves through the ObjC runtime at load time.
 *
 * Strategy: Muzz is Swift, so most of its models never appear in the ObjC
 * class list. What DOES appear is anything @objc-visible — Realm objects
 * (RealmLikesBalance), NSObject subclasses, UIKit controllers, and the
 * UserDefaults store. That is the entire attack surface on a non-jailbroken
 * device without a disassembler, and it happens to include the counter the
 * client actually reads to decide whether to block you.
 *
 * It sweeps every registered class by selector NAME and return type, so it
 * keeps working when Muzz renames classes between versions.
 *
 * What it cannot do: create likes on Muzz's server. Their backend answers
 * NO_MORE_LIKES once the window is spent. This removes the client's own
 * refusal so every like the server will accept actually goes out.
 */

/* ---- runtime ABI ------------------------------------------------------- */

typedef struct objc_class *Class;
typedef struct objc_object *id;
typedef struct objc_selector *SEL;
typedef struct objc_method *Method;
typedef void *IMP;

extern Class objc_getClass(const char *name);
extern int objc_getClassList(Class *buffer, int bufferCount);
extern const char *class_getName(Class cls);
extern Class class_getSuperclass(Class cls);
extern Method class_getInstanceMethod(Class cls, SEL name);
extern Method *class_copyMethodList(Class cls, unsigned int *outCount);
extern SEL method_getName(Method m);
extern IMP method_getImplementation(Method m);
extern IMP method_setImplementation(Method m, IMP imp);
extern const char *method_getTypeEncoding(Method m);
extern SEL sel_registerName(const char *str);
extern const char *sel_getName(SEL sel);
extern Class object_getClass(id obj);
extern void free(void *);

extern int printf(const char *fmt, ...);

/* File logging: printf goes nowhere useful on iOS, but a log in the app's
   Documents folder is readable from LiveContainer's file browser. */
extern char *getenv(const char *name);
extern int open(const char *path, int flags, ...);
extern long write(int fd, const void *buf, unsigned long n);
extern int close(int fd);
extern int snprintf(char *buf, unsigned long size, const char *fmt, ...);

#define O_WRONLY 0x0001
#define O_CREAT  0x0200
#define O_APPEND 0x0008

static char g_logpath[512];

static void log_init(void) {
    const char *home = getenv("HOME");
    if (!home) return;
    snprintf(g_logpath, sizeof(g_logpath), "%s/Documents/muzzunlock.log", home);
}

static void logfmt(const char *fmt, ...);

/* The real one, with stdarg (clang builtin header available without an SDK). */
#include <stdarg.h>

extern int vsnprintf(char *buf, unsigned long size, const char *fmt, va_list ap);

static void logfmt(const char *fmt, ...) {
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (n <= 0) return;

    printf("%s", buf);

    if (!g_logpath[0]) log_init();
    if (!g_logpath[0]) return;

    int fd = open(g_logpath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;
    write(fd, buf, (unsigned long)(n < (int)sizeof(buf) ? n : (int)sizeof(buf) - 1));
    close(fd);
}

/* ---- config ------------------------------------------------------------ */

#define BIG_BALANCE 9999L

static const char *kBalanceNeedles[] = {
    "remaininglikes", "likesbalance", "remaininglikecount",
    "likebalance", "likesremaining", "remaining_likes",
    0
};

static const char *kGateNeedles[] = {
    "canlike", "cansendlike", "haslikes", "haslikeremaining",
    "iseligibletolike", "canswipe", "allowlike",
    0
};

static const char *kAtLimitNeedles[] = {
    "atlikelimit", "isatlimit", "likelimited", "islikelimited",
    0
};

static const char *kDefaultsNeedles[] = {
    "remaining_likes", "remaininglikes", "likes_used", "likesused",
    "likes_count", "like_count", "likecount", "last_like", "likes_remaining",
    0
};

static const char *kPaywallNeedles[] = {
    "paywall", "upsell", "limitedlikes", "goldupsell", "blueprintupgrade",
    0
};

/* ---- tiny string helpers (no libc deps beyond the compiler's inlining) - */

static int ci_contains(const char *hay, const char *needle) {
    if (!hay || !needle || !*needle) return 0;
    const char *h = hay;
    for (; *h; h++) {
        const char *x = h, *y = needle;
        while (*x && *y) {
            char c = *x, d = *y;
            if (c >= 'A' && c <= 'Z') c = (char)(c + 32);
            if (d >= 'A' && d <= 'Z') d = (char)(d + 32);
            if (c != d) break;
            x++; y++;
        }
        if (!*y) return 1;
    }
    return 0;
}

static int matches_any(const char *s, const char **needles) {
    for (int i = 0; needles[i]; i++) {
        if (ci_contains(s, needles[i])) return 1;
    }
    return 0;
}

static int starts_with(const char *s, const char *prefix) {
    while (*prefix) {
        if (*s != *prefix) return 0;
        s++; prefix++;
    }
    return 1;
}

/* Only touch the app's own classes: Swift types (_TtC...) and Realm objects.
   Keeps the sweep from swizzling random SDK internals. */
static int is_app_class(const char *cname) {
    if (!cname) return 0;
    if (starts_with(cname, "_TtC")) return 1;
    if (starts_with(cname, "RLM")) return 1;
    if (ci_contains(cname, "Muzz")) return 1;
    return 0;
}

/* ---- forced IMPs ------------------------------------------------------- */

static long imp_big(id self, SEL _cmd) { (void)self; (void)_cmd; return BIG_BALANCE; }
static int  imp_yes(id self, SEL _cmd) { (void)self; (void)_cmd; return 1; }
static int  imp_no(id self, SEL _cmd)  { (void)self; (void)_cmd; return 0; }

/* ---- sweep ------------------------------------------------------------- */

static int g_swept = 0;
static int g_hooked = 0;

static int is_integer_return(char c) {
    return c == 'q' || c == 'Q' || c == 'i' || c == 'I'
        || c == 'l' || c == 'L' || c == 's' || c == 'S';
}

static int is_bool_return(char c) {
    return c == 'B' || c == 'c';
}

static void sweep_class(Class cls) {
    const char *cname = class_getName(cls);
    if (!cname) return;
    if (!is_app_class(cname)) return;
    if (starts_with(cname, "NSKVONotifying_")) return;
    if (starts_with(cname, "__NSCF")) return;

    unsigned int n = 0;
    Method *methods = class_copyMethodList(cls, &n);
    if (!methods) return;

    for (unsigned int i = 0; i < n; i++) {
        Method m = methods[i];
        const char *sname = sel_getName(method_getName(m));
        if (!sname) continue;

        const char *enc = method_getTypeEncoding(m);
        char rt = enc ? enc[0] : '?';

        if (is_integer_return(rt) && matches_any(sname, kBalanceNeedles)) {
            method_setImplementation(m, (IMP)imp_big);
            g_hooked++;
            logfmt("[MuzzUnlock] int  -[%s %s]\n", cname, sname);
        } else if (is_bool_return(rt) && matches_any(sname, kGateNeedles)) {
            method_setImplementation(m, (IMP)imp_yes);
            g_hooked++;
            logfmt("[MuzzUnlock] YES  -[%s %s]\n", cname, sname);
        } else if (is_bool_return(rt) && matches_any(sname, kAtLimitNeedles)) {
            method_setImplementation(m, (IMP)imp_no);
            g_hooked++;
            logfmt("[MuzzUnlock] NO   -[%s %s]\n", cname, sname);
        }
    }
    free(methods);
}

static void run_sweep(void) {
    if (g_swept) return;
    g_swept = 1;

    int total = objc_getClassList(0, 0);
    if (total <= 0) return;
    if (total > 65536) total = 65536;

    static Class classes[65536];
    total = objc_getClassList(classes, total);

    for (int i = 0; i < total; i++) sweep_class(classes[i]);
    logfmt("[MuzzUnlock] swept %d classes, %d hooks\n", total, g_hooked);
}

/* Diagnostic: dump every selector on the app's own classes so the exact
   counter/reward/gate names can be hard-targeted. Written once. */
static void dump_all(void) {
    const char *home = getenv("HOME");
    if (!home) return;
    char marker[512];
    snprintf(marker, sizeof(marker), "%s/Documents/muzzunlock.dumped", home);
    int mfd = open(marker, 0);
    if (mfd >= 0) { close(mfd); return; }   /* already dumped */

    int total = objc_getClassList(0, 0);
    if (total <= 0) return;
    if (total > 65536) total = 65536;
    static Class classes[65536];
    total = objc_getClassList(classes, total);

    logfmt("\n=== CLASS DUMP BEGIN ===\n");
    for (int i = 0; i < total; i++) {
        const char *cname = class_getName(classes[i]);
        if (!cname || !is_app_class(cname)) continue;
        unsigned int n = 0;
        Method *methods = class_copyMethodList(classes[i], &n);
        if (!methods || n == 0) { free(methods); continue; }

        logfmt("C %s\n", cname);
        for (unsigned int j = 0; j < n; j++) {
            const char *s = sel_getName(method_getName(methods[j]));
            const char *enc = method_getTypeEncoding(methods[j]);
            if (s) logfmt("  %c %s\n", enc ? enc[0] : '?', s);
        }
        free(methods);
    }
    logfmt("=== CLASS DUMP END ===\n");

    int fd = open(marker, O_WRONLY | O_CREAT, 0644);
    if (fd >= 0) close(fd);
}

/* Diagnostic: report every class/selector that looks like a like/boost
   counter, ignoring the app-class filter. If the hooks miss, this log tells
   us exactly where the real one lives. */
static void diagnose_selectors(void) {
    int total = objc_getClassList(0, 0);
    if (total <= 0) return;
    if (total > 65536) total = 65536;
    static Class classes[65536];
    total = objc_getClassList(classes, total);

    int found = 0;
    for (int i = 0; i < total; i++) {
        const char *cname = class_getName(classes[i]);
        if (!cname) continue;
        unsigned int n = 0;
        Method *methods = class_copyMethodList(classes[i], &n);
        if (!methods) continue;
        for (unsigned int j = 0; j < n && found < 200; j++) {
            const char *s = sel_getName(method_getName(methods[j]));
            if (!s) continue;
            int likeish = ci_contains(s, "like") || ci_contains(s, "boost")
                       || ci_contains(s, "compliment") || ci_contains(s, "quota");
            int countish = ci_contains(s, "remain") || ci_contains(s, "balance")
                        || ci_contains(s, "limit") || ci_contains(s, "count");
            if (likeish && countish) {
                const char *enc = method_getTypeEncoding(methods[j]);
                logfmt("[MuzzUnlock] DIAG -[%s %s] ret=%c\n", cname, s, enc ? enc[0] : '?');
                found++;
            }
        }
        free(methods);
    }
    logfmt("[MuzzUnlock] diag done: %d candidates\n", found);
}

/* ---- NSUserDefaults counters ------------------------------------------- */

static int key_targeted(const char *key) {
    return key && matches_any(key, kDefaultsNeedles);
}

static long (*orig_integerForKey)(id, SEL, id);
static int  (*orig_boolForKey)(id, SEL, id);
static double (*orig_doubleForKey)(id, SEL, id);

/* NSString's UTF8String has a stable ABI; that's how we read the key name
   without linking Foundation. */
typedef const char *(*utf8_fn)(id, SEL);

static const char *nsstring_utf8(id s) {
    if (!s) return 0;
    SEL sel = sel_registerName("UTF8String");
    Class c = object_getClass(s);
    Method m = class_getInstanceMethod(c, sel);
    if (!m) return 0;
    utf8_fn f = (utf8_fn)method_getImplementation(m);
    return f(s, sel);
}

static long hook_integerForKey2(id self, SEL _cmd, id key) {
    const char *k = nsstring_utf8(key);
    if (key_targeted(k)) return BIG_BALANCE;
    return orig_integerForKey ? orig_integerForKey(self, _cmd, key) : 0;
}

static int hook_boolForKey2(id self, SEL _cmd, id key) {
    const char *k = nsstring_utf8(key);
    if (key_targeted(k)) return 1;
    return orig_boolForKey ? orig_boolForKey(self, _cmd, key) : 0;
}

static double hook_doubleForKey2(id self, SEL _cmd, id key) {
    const char *k = nsstring_utf8(key);
    if (key_targeted(k)) return (double)BIG_BALANCE;
    return orig_doubleForKey ? orig_doubleForKey(self, _cmd, key) : 0.0;
}

static void install_defaults_hooks(void) {
    Class ud = objc_getClass("NSUserDefaults");
    if (!ud) return;

    SEL s1 = sel_registerName("integerForKey:");
    Method m1 = class_getInstanceMethod(ud, s1);
    if (m1) {
        orig_integerForKey = (long (*)(id, SEL, id))method_getImplementation(m1);
        method_setImplementation(m1, (IMP)hook_integerForKey2);
    }

    SEL s2 = sel_registerName("boolForKey:");
    Method m2 = class_getInstanceMethod(ud, s2);
    if (m2) {
        orig_boolForKey = (int (*)(id, SEL, id))method_getImplementation(m2);
        method_setImplementation(m2, (IMP)hook_boolForKey2);
    }

    SEL s3 = sel_registerName("doubleForKey:");
    Method m3 = class_getInstanceMethod(ud, s3);
    if (m3) {
        orig_doubleForKey = (double (*)(id, SEL, id))method_getImplementation(m3);
        method_setImplementation(m3, (IMP)hook_doubleForKey2);
    }

    logfmt("[MuzzUnlock] defaults hooks installed\n");
}

/* ---- paywall presentation gate ---------------------------------------- */

static int class_is_paywall(Class cls) {
    const char *n = cls ? class_getName(cls) : 0;
    return n && matches_any(n, kPaywallNeedles);
}

static void (*orig_present)(id, SEL, id, int, id);
static void (*orig_push)(id, SEL, id, int);

static void hook_presentViewController(id self, SEL _cmd, id target, int animated, id completion) {
    run_sweep(); /* lazy second chance, first presentation is well after launch */
    if (target && class_is_paywall(object_getClass(target))) {
        logfmt("[MuzzUnlock] suppressed present %s\n", class_getName(object_getClass(target)));
        return;
    }
    if (orig_present) orig_present(self, _cmd, target, animated, completion);
}

static void hook_pushViewController(id self, SEL _cmd, id target, int animated) {
    run_sweep();
    if (target && class_is_paywall(object_getClass(target))) {
        logfmt("[MuzzUnlock] suppressed push %s\n", class_getName(object_getClass(target)));
        return;
    }
    if (orig_push) orig_push(self, _cmd, target, animated);
}

static void install_presentation_gate(void) {
    Class vc = objc_getClass("UIViewController");
    if (!vc) return;

    SEL sel = sel_registerName("presentViewController:animated:completion:");
    Method m = class_getInstanceMethod(vc, sel);
    if (!m) return;
    orig_present = (void (*)(id, SEL, id, int, id))method_getImplementation(m);
    method_setImplementation(m, (IMP)hook_presentViewController);

    Class nav = objc_getClass("UINavigationController");
    if (nav) {
        SEL ps = sel_registerName("pushViewController:animated:");
        Method m2 = class_getInstanceMethod(nav, ps);
        if (m2) {
            orig_push = (void (*)(id, SEL, id, int))method_getImplementation(m2);
            method_setImplementation(m2, (IMP)hook_pushViewController);
        }
    }

    logfmt("[MuzzUnlock] presentation gate installed\n");
}

/* ---- entry ------------------------------------------------------------- */

__attribute__((constructor))
static void muzzunlock_init(void) {
    logfmt("[MuzzUnlock] loaded\n");
    install_defaults_hooks();
    install_presentation_gate();
    run_sweep();
    diagnose_selectors();
    dump_all();
}
