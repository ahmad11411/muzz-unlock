// MZDumper — runtime recon for a LiveContainer guest app.
// Enumerates classes, methods, and NSUserDefaults, then POSTs JSON to your PC.
// No substrate, no fishhook. Pure ObjC runtime.
//
// Build with DUMP_HOST = your PC's LAN IP.

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

#ifndef DUMP_HOST
#define DUMP_HOST "http://192.168.1.50:8080"
#endif

#ifndef DUMP_DELAY
#define DUMP_DELAY 4.0
#endif

// Classes whose name or any method name matches one of these get a full method dump.
static NSString *const kKeywords[] = {
    @"like", @"match", @"quota", @"limit", @"boost", @"compliment",
    @"premium", @"gold", @"platinum", @"entitle", @"purchas", @"paywall",
    @"subscri", @"credit", @"consume", @"storekit", @"iap", @"product",
    nil
};

static BOOL class_is_interesting(Class cls) {
    NSString *name = NSStringFromClass(cls);
    NSString *lower = name.lowercaseString;
    for (int i = 0; kKeywords[i]; i++) {
        if ([lower containsString:kKeywords[i]]) return YES;
    }

    unsigned int n = 0;
    Method *methods = class_copyMethodList(cls, &n);
    BOOL hit = NO;
    for (unsigned int j = 0; j < n && !hit; j++) {
        NSString *sel = NSStringFromSelector(method_getName(methods[j])).lowercaseString;
        for (int i = 0; kKeywords[i]; i++) {
            if ([sel containsString:kKeywords[i]]) { hit = YES; break; }
        }
    }
    free(methods);
    return hit;
}

static NSDictionary *describe_class(Class cls) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    d[@"name"] = NSStringFromClass(cls);
    if (class_getSuperclass(cls)) d[@"super"] = NSStringFromClass(class_getSuperclass(cls));

    unsigned int n = 0;

    Method *methods = class_copyMethodList(cls, &n);
    NSMutableArray *ms = [NSMutableArray arrayWithCapacity:n];
    for (unsigned int i = 0; i < n; i++) {
        [ms addObject:@{
            @"sel": NSStringFromSelector(method_getName(methods[i])),
            @"types": [NSString stringWithUTF8String:method_getTypeEncoding(methods[i])] ?: @"",
            @"instance": @YES,
        }];
    }
    free(methods);
    d[@"methods"] = ms;

    Method *cmethods = class_copyMethodList(object_getClass((id)cls), &n);
    NSMutableArray *cms = [NSMutableArray arrayWithCapacity:n];
    for (unsigned int i = 0; i < n; i++) {
        [cms addObject:@{
            @"sel": NSStringFromSelector(method_getName(cmethods[i])),
            @"types": [NSString stringWithUTF8String:method_getTypeEncoding(cmethods[i])] ?: @"",
        }];
    }
    free(cmethods);
    d[@"class_methods"] = cms;

    objc_property_t *props = class_copyPropertyList(cls, &n);
    NSMutableArray *ps = [NSMutableArray arrayWithCapacity:n];
    for (unsigned int i = 0; i < n; i++) {
        NSString *attr = [NSString stringWithUTF8String:property_getAttributes(props[i])] ?: @"";
        [ps addObject:@{ @"name": [NSString stringWithUTF8String:property_getName(props[i])] ?: @"",
                         @"attrs": attr }];
    }
    free(props);
    d[@"properties"] = ps;

    return d;
}

static void post_json(NSString *path, id payload) {
    NSError *err = nil;
    NSData *body = [NSJSONSerialization dataWithJSONObject:payload
                                                   options:0
                                                     error:&err];
    if (!body) {
        NSLog(@"[MZDumper] serialize failed: %@", err);
        return;
    }

    NSString *url = [NSString stringWithFormat:@"%s%@", DUMP_HOST, path];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 20;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = body;

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    NSURLSessionDataTask *task =
        [[NSURLSession sharedSession] dataTaskWithRequest:req
                                       completionHandler:^(NSData *data, NSURLResponse *resp, NSError *e) {
            NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
            NSLog(@"[MZDumper] POST %@ → %ld %@ (%lu bytes)",
                  path, (long)code, e ?: @"", (unsigned long)body.length);
            dispatch_semaphore_signal(sem);
        }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 25 * NSEC_PER_SEC));
}

static void run_dump(void) {
    @autoreleasepool {
        NSBundle *main = [NSBundle mainBundle];
        NSDictionary *meta = @{
            @"bundle": main.bundleIdentifier ?: @"",
            @"version": [main objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"",
            @"build": [main objectForInfoDictionaryKey:@"CFBundleVersion"] ?: @"",
            @"executable": [main objectForInfoDictionaryKey:@"CFBundleExecutable"] ?: @"",
        };
        post_json(@"/meta", meta);

        // NSUserDefaults — local counters very often live here
        NSDictionary *defaults = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
        if (defaults) post_json(@"/defaults", defaults);

        int total = objc_getClassList(NULL, 0);
        if (total <= 0) return;

        Class *classes = (Class *)malloc(sizeof(Class) * (size_t)total);
        total = objc_getClassList(classes, total);

        NSMutableArray *all = [NSMutableArray arrayWithCapacity:(NSUInteger)total];
        NSMutableArray *interesting = [NSMutableArray array];

        for (int i = 0; i < total; i++) {
            const char *cn = class_getName(classes[i]);
            if (!cn) continue;
            [all addObject:[NSString stringWithUTF8String:cn]];
            if (class_is_interesting(classes[i])) {
                [interesting addObject:describe_class(classes[i])];
            }
        }
        free(classes);

        post_json(@"/classes", all);
        post_json(@"/interesting", interesting);
        NSLog(@"[MZDumper] done: %lu classes, %lu interesting",
              (unsigned long)all.count, (unsigned long)interesting.count);
    }
}

__attribute__((constructor))
static void mzdumper_init(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(DUMP_DELAY * NSEC_PER_SEC)),
                   dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        run_dump();
    });
}
