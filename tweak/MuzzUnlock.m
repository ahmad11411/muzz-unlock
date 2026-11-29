// MuzzUnlock — self-targeting tweak for the Muzz iOS app (v8.97.0).
//
// What it does (evidence-based, see NOTES.md):
//   1. Any integer getter whose selector mentions remainingLikes / likesBalance
//      returns a large number, so the client-side counter never stalls you.
//   2. Any BOOL getter that looks like a "can I like" gate returns YES, and
//      "at limit" checks return NO — the app always asks the server instead of
//      blocking locally. This is the part that recovers likes you'd otherwise
//      lose to a stale cached counter.
//   3. NSUserDefaults counters (com_muzz_remaining_likes and friends) are pinned.
//   4. Upsell / paywall view controllers never get presented.
//
// It does NOT mint server-side inventory. Likes, boosts and compliments are
// counted by Muzz's backend (/consumables/balance, NO_MORE_LIKES). The patch
// removes every client-side reason you'd stop before the server says stop.
//
// Build: Theos. Load: LiveContainer tweak folder. No dependencies.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <UIKit/UIKit.h>

static const long kBigBalance = 9999;

#pragma mark - selector matching

static BOOL sel_has(NSString *sel, NSString *needle) {
    return [sel rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static BOOL sel_any(NSString *sel, NSArray<NSString *> *needles) {
    for (NSString *n in needles) if (sel_has(sel, n)) return YES;
    return NO;
}

static char return_type(Method m) {
    const char *t = method_getTypeEncoding(m);
    return t ? t[0] : '?';
}

static BOOL is_integer_return(char c) {
    return c == 'q' || c == 'Q' || c == 'i' || c == 'I' || c == 'l' || c == 'L' || c == 's' || c == 'S';
}

static BOOL is_bool_return(char c) {
    return c == 'B' || c == 'c';
}

#pragma mark - IMP factories

static IMP imp_long(long value) {
    return imp_implementationWithBlock(^long(id _self, SEL _cmd) { return value; });
}

static IMP imp_bool(BOOL value) {
    return imp_implementationWithBlock(^BOOL(id _self, SEL _cmd) { return value; });
}

#pragma mark - core sweep

static NSUInteger g_hooked = 0;

static void sweep_class(Class cls) {
    NSString *clsName = NSStringFromClass(cls);
    if (!clsName || [clsName hasPrefix:@"_TtC12NSAttribute"] || [clsName hasPrefix:@"NSKVONotifying_"]) return;

    unsigned int n = 0;
    Method *methods = class_copyMethodList(cls, &n);
    if (!methods) return;

    static NSArray<NSString *> *limitGetters;
    static NSArray<NSString *> *likeGates;
    static NSArray<NSString *> *atLimit;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        limitGetters = @[ @"remaininglikes", @"likesbalance", @"remaininglikecount",
                          @"likebalance", @"likesremaining" ];
        likeGates    = @[ @"canlike", @"cansendlike", @"haslikes", @"haslikeremaining",
                          @"iseligibletolike", @"canswipe" ];
        atLimit      = @[ @"atlikelimit", @"isatlimit", @"likelimited", @"islikelimited" ];
    });

    for (unsigned int i = 0; i < n; i++) {
        Method m = methods[i];
        NSString *sel = NSStringFromSelector(method_getName(m));
        if (!sel) continue;
        char rt = return_type(m);

        BOOL did = NO;

        if (is_integer_return(rt) && sel_any(sel, limitGetters)) {
            method_setImplementation(m, imp_long(kBigBalance));
            did = YES;
        } else if (is_bool_return(rt) && sel_any(sel, likeGates)) {
            method_setImplementation(m, imp_bool(YES));
            did = YES;
        } else if (is_bool_return(rt) && sel_any(sel, atLimit)) {
            method_setImplementation(m, imp_bool(NO));
            did = YES;
        }

        if (did) {
            g_hooked++;
            NSLog(@"[MuzzUnlock] -[%@ %@] -> %s", clsName, sel,
                  is_bool_return(rt) ? "bool" : "int");
        }
    }
    free(methods);
}

static void run_sweep(void) {
    int total = objc_getClassList(NULL, 0);
    if (total <= 0) return;
    Class *classes = (Class *)malloc(sizeof(Class) * (size_t)total);
    total = objc_getClassList(classes, total);
    for (int i = 0; i < total; i++) sweep_class(classes[i]);
    free(classes);
    NSLog(@"[MuzzUnlock] swept %d classes, %lu hooks", total, (unsigned long)g_hooked);
}

#pragma mark - UserDefaults counters

static NSArray<NSString *> *defaults_key_targets(void) {
    static NSArray *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[ @"remaining_likes", @"remaininglikes", @"likes_used", @"likesused",
                  @"likes_count", @"like_count", @"likecount", @"last_like",
                  @"likes_reset", @"likes_remaining" ];
    });
    return keys;
}

static BOOL key_targeted(NSString *key) {
    if (![key isKindOfClass:[NSString class]]) return NO;
    for (NSString *n in defaults_key_targets()) {
        if (sel_has(key, n)) return YES;
    }
    return NO;
}

static void install_defaults_hooks(void) {
    Class ud = objc_getClass("NSUserDefaults");
    if (!ud) return;

    SEL selInt = @selector(integerForKey:);
    Method mInt = class_getInstanceMethod(ud, selInt);
    if (mInt) {
        IMP orig = method_getImplementation(mInt);
        method_setImplementation(mInt, imp_implementationWithBlock(^long(id _self, NSString *key) {
            if (key_targeted(key)) return kBigBalance;
            long (*f)(id, SEL, NSString *) = (void *)orig;
            return f(_self, selInt, key);
        }));
    }

    SEL selObj = @selector(objectForKey:);
    Method mObj = class_getInstanceMethod(ud, selObj);
    if (mObj) {
        IMP orig = method_getImplementation(mObj);
        method_setImplementation(mObj, imp_implementationWithBlock(^id(id _self, NSString *key) {
            if (key_targeted(key)) return @(kBigBalance);
            id (*f)(id, SEL, NSString *) = (void *)orig;
            return f(_self, selObj, key);
        }));
    }

    SEL selDbl = @selector(doubleForKey:);
    Method mDbl = class_getInstanceMethod(ud, selDbl);
    if (mDbl) {
        IMP orig = method_getImplementation(mDbl);
        method_setImplementation(mDbl, imp_implementationWithBlock(^double(id _self, NSString *key) {
            if (key_targeted(key)) return (double)kBigBalance;
            double (*f)(id, SEL, NSString *) = (void *)orig;
            return f(_self, selDbl, key);
        }));
    }
}

#pragma mark - paywall / upsell suppression

static BOOL class_is_paywall(Class cls) {
    NSString *n = NSStringFromClass(cls).lowercaseString;
    if (!n) return NO;
    return [n containsString:@"paywall"] ||
           [n containsString:@"upsell"] ||
           [n containsString:@"limitedlikes"] ||
           [n containsString:@"goldupsell"] ||
           [n containsString:@"blueprintupgrade"];
}

static void install_presentation_gate(void) {
    Class vc = objc_getClass("UIViewController");
    if (!vc) return;

    SEL sel = @selector(presentViewController:animated:completion:);
    Method m = class_getInstanceMethod(vc, sel);
    if (!m) return;

    IMP orig = method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(
        ^void(id _self, UIViewController *target, BOOL animated, void (^completion)(void)) {
            if (target && class_is_paywall([target class])) {
                NSLog(@"[MuzzUnlock] suppressed %@", NSStringFromClass([target class]));
                if (completion) completion();
                return;
            }
            void (*f)(id, SEL, UIViewController *, BOOL, void (^)(void)) = (void *)orig;
            f(_self, sel, target, animated, completion);
        }));
}

#pragma mark - entry

__attribute__((constructor))
static void muzzunlock_init(void) {
    install_defaults_hooks();
    install_presentation_gate();

    // Classes register lazily in some frameworks; sweep late enough that the
    // app's own Swift/Realm types are all realised.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        run_sweep();
        // Second pass for anything instantiated after first render.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ run_sweep(); });
    });
}
