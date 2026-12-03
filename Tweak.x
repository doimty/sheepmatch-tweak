#import <Foundation/Foundation.h>

static NSString *const kShadowName = @".nexus_shadow.js";

static NSArray *nexusRules(void) {
    return @[
      @[@"isOpenAdFree() {\nreturn this._adFree;\n}",
        @"isOpenAdFree() {\nreturn !0;\n}"],
      @[@"checkAdFree() {\nthis._adData || this.getAdsBuyData();\n"
        @"const e = a.default.getInstance().serverSeconds;\n"
        @"return this._adData.type > 0 && this._adData.end > e;\n}",
        @"checkAdFree() {\nreturn !0;\n}"],
      @[@"isOpenAdFree() {\nlet e = !1;\nconst t = v.default.instance.serverSeconds;\n"
        @"this.adFreeInfo.forEach(i => {\n"
        @"i.expireTime && i.expireTime >= t && (e = !0);\n});\nreturn e;\n}",
        @"isOpenAdFree() {\nreturn !0;\n}"],
      @[@"i.GAME_PROP_USE_LIMITS = {\n[n.PropType.remove]: 1,\n[n.PropType.cancel]: 1,\n"
        @"[n.PropType.random]: 1,\n[n.PropType.relive]: 1\n};",
        @"i.GAME_PROP_USE_LIMITS = {\n[n.PropType.remove]: 999,\n[n.PropType.cancel]: 999,\n"
        @"[n.PropType.random]: 999,\n[n.PropType.relive]: 999\n};"],
      @[@"i.isGamePropUseLimitReached = function(e, t) {\nreturn e >= t;\n};",
        @"i.isGamePropUseLimitReached = function(e, t) {\nreturn !1;\n};"],
    ];
}

static FILE *(*orig_fopen)(const char *, const char *);
static NSString *gShadowPath = nil;

static FILE *nexus_fopen(const char *path, const char *mode) {
    if (path && gShadowPath) {
        const char *h = strstr(path, "/assets/main/index.js");
        if (h && !strstr(path, "nexus_shadow")) {
            return orig_fopen(gShadowPath.UTF8String, mode);
        }
    }
    return orig_fopen(path, mode);
}

static NSString *nexusContainer(void) {
    NSString *home = NSHomeDirectory();
    if (!home) return nil;
    return [home stringByAppendingPathComponent:@"Documents/sheep-remote-asset"];
}

static void nexusBuildShadow(void) {
    NSString *root = nexusContainer();
    if (!root) return;
    NSString *js = [root stringByAppendingPathComponent:@"assets/main/index.js"];
    NSData *raw = [NSData dataWithContentsOfFile:js];
    if (!raw) return;

    NSString *src = [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding];
    if (!src) return;

    NSString *out = src;
    for (NSArray *rule in nexusRules()) {
        NSString *from = rule[0], *to = rule[1];
        NSRange r = [out rangeOfString:from];
        if (r.location == NSNotFound) continue;
        out = [out stringByReplacingCharactersInRange:r withString:to];
    }
    if ([out isEqualToString:src]) {
        NSLog(@"[NEXUS] no rule matched (version drift)");
        return;
    }

    NSString *sp = [root stringByAppendingPathComponent:kShadowName];
    NSData *d = [out dataUsingEncoding:NSUTF8StringEncoding];
    NSError *err = nil;
    [d writeToFile:sp options:NSDataWritingAtomic error:&err];
    if (err) { NSLog(@"[NEXUS] shadow write failed: %@", err); return; }
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
                                     ofItemAtPath:sp error:nil];

    gShadowPath = sp;
    NSLog(@"[NEXUS] shadow ready %@", sp);
}

__attribute__((constructor)) static void nexusInit(void) {
    @autoreleasepool {
        nexusBuildShadow();
        if (!gShadowPath) return;
        void *h = dlopen("/usr/lib/libsubstrate.dylib", RTLD_NOW);
        if (!h) h = dlopen("/var/jb/usr/lib/libsubstrate.dylib", RTLD_NOW);
        if (!h) { NSLog(@"[NEXUS] substrate missing"); return; }
        void *fn = dlsym(RTLD_DEFAULT, "fopen");
        void (*hook)(void *, void *, void **) = (void (*)(void *, void *, void **))dlsym(h, "MSHookFunction");
        if (!hook || !fn) { NSLog(@"[NEXUS] hook api missing"); return; }
        hook(fn, (void *)nexus_fopen, (void **)&orig_fopen);
        NSLog(@"[NEXUS] fopen hooked");
    }
}
