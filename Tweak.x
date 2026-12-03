#import <Foundation/Foundation.h>
#import "fishhook.h"

static NSString *const kShadowName = @".nexus_shadow.js";

static NSArray<NSArray<NSString *> *> *nexusRules(void) {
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

      @[@"if (e === s.PropType.random && this._isRandomPropDisabled) {\n"
        @"cc.game.emit(s.EMITKEY.SHOWMAINTIPS,",
        @"if (!1) {\ncc.game.emit(s.EMITKEY.SHOWMAINTIPS,"],
    ];
}

static FILE *(*orig_fopen)(const char *, const char *);
static char gShadowPath[PATH_MAX];

static FILE *nexus_fopen(const char *path, const char *mode) {
    if (path && gShadowPath[0] && strstr(path, "/assets/main/index.js")
        && !strstr(path, "nexus_shadow")) {
        return orig_fopen(gShadowPath, mode);
    }
    return orig_fopen(path, mode);
}

static NSString *nexusAssetRoot(void) {
    NSString *home = NSHomeDirectory();
    if (home.length == 0) return nil;
    return [home stringByAppendingPathComponent:@"Documents/sheep-remote-asset"];
}

static void nexusBuildShadow(void) {
    NSString *root = nexusAssetRoot();
    if (!root) return;

    NSString *js = [root stringByAppendingPathComponent:@"assets/main/index.js"];
    NSString *sp = [root stringByAppendingPathComponent:kShadowName];
    NSFileManager *fm = NSFileManager.defaultManager;

    NSDictionary *srcAttr = [fm attributesOfItemAtPath:js error:nil];
    NSDictionary *shaAttr = [fm attributesOfItemAtPath:sp error:nil];
    if (srcAttr && shaAttr &&
        [shaAttr[NSFileModificationDate] compare:srcAttr[NSFileModificationDate]] != NSOrderedAscending) {
        strlcpy(gShadowPath, sp.fileSystemRepresentation, sizeof(gShadowPath));
        NSLog(@"[NEXUS] shadow up-to-date, reuse");
        return;
    }

    NSData *raw = [NSData dataWithContentsOfFile:js];
    if (!raw) return;
    NSString *src = [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding];
    if (!src) { NSLog(@"[NEXUS] js not utf8"); return; }

    NSString *out = src;
    NSUInteger applied = 0;
    for (NSArray<NSString *> *rule in nexusRules()) {
        NSRange r = [out rangeOfString:rule[0]];
        if (r.location == NSNotFound) continue;
        out = [out stringByReplacingCharactersInRange:r withString:rule[1]];
        applied++;
    }
    if (applied == 0) { NSLog(@"[NEXUS] no rule matched, leaving original"); return; }

    NSError *err = nil;
    if (![[out dataUsingEncoding:NSUTF8StringEncoding] writeToFile:sp options:NSDataWritingAtomic error:&err]) {
        NSLog(@"[NEXUS] shadow write failed %@", err);
        return;
    }
    [fm setAttributes:@{NSFilePosixPermissions: @0600} ofItemAtPath:sp error:nil];

    strlcpy(gShadowPath, sp.fileSystemRepresentation, sizeof(gShadowPath));
    NSLog(@"[NEXUS] shadow ready rules=%lu", (unsigned long)applied);
}

__attribute__((constructor)) static void nexusInit(void) {
    @autoreleasepool {
        nexusBuildShadow();
        if (gShadowPath[0] == 0) return;
        struct rebinding rb = { "fopen", (void *)nexus_fopen, (void **)&orig_fopen };
        int rc = rebind_symbols(&rb, 1);
        NSLog(@"[NEXUS] fishhook fopen rc=%d", rc);
    }
}
