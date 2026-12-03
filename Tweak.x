#import <Foundation/Foundation.h>
#import "fishhook.h"

#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <pthread.h>
#include <limits.h>
#include <string.h>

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

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static char gSrc[PATH_MAX];
static char gShadow[PATH_MAX];

static BOOL nexusReadFile(const char *p, NSMutableData *out) {
    int fd = open(p, O_RDONLY);
    if (fd < 0) return NO;
    char buf[65536];
    ssize_t n;
    while ((n = read(fd, buf, sizeof(buf))) > 0) {
        [out appendBytes:buf length:(NSUInteger)n];
    }
    close(fd);
    return n >= 0;
}

static BOOL nexusWriteFile(const char *p, NSData *d) {
    int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (fd < 0) return NO;
    const uint8_t *b = d.bytes;
    size_t left = d.length;
    while (left > 0) {
        ssize_t n = write(fd, b, left);
        if (n <= 0) { close(fd); return NO; }
        b += n;
        left -= (size_t)n;
    }
    close(fd);
    return YES;
}

// 在首次读取 index.js 的那一刻现场生成影子文件。
// 目录、热更时机都不再有前置依赖：热更写完文件，这里就能读到。
static void nexusEnsureShadow(const char *jsPath) {
    pthread_mutex_lock(&gLock);
    @autoreleasepool {
        if (gShadow[0] && strcmp(gSrc, jsPath) == 0) {
            struct stat ss, sh;
            if (stat(jsPath, &ss) == 0 && stat(gShadow, &sh) == 0 &&
                sh.st_mtime >= ss.st_mtime) {
                pthread_mutex_unlock(&gLock);
                return;
            }
            gShadow[0] = '\0';
        }

        char root[PATH_MAX];
        strlcpy(root, jsPath, sizeof(root));
        char *suffix = strstr(root, "/assets/main/index.js");
        if (!suffix) { pthread_mutex_unlock(&gLock); return; }
        *suffix = '\0';

        char sp[PATH_MAX];
        snprintf(sp, sizeof(sp), "%s/.nexus_shadow.js", root);

        NSMutableData *md = [NSMutableData data];
        if (!nexusReadFile(jsPath, md) || md.length == 0) {
            pthread_mutex_unlock(&gLock);
            return;
        }

        NSString *src = [[NSString alloc] initWithData:md encoding:NSUTF8StringEncoding];
        if (src.length == 0) { pthread_mutex_unlock(&gLock); return; }

        NSString *out = src;
        NSUInteger applied = 0;
        for (NSArray<NSString *> *rule in nexusRules()) {
            NSRange r = [out rangeOfString:rule[0]];
            if (r.location == NSNotFound) continue;
            out = [out stringByReplacingCharactersInRange:r withString:rule[1]];
            applied++;
        }

        if (applied == 0) {
            NSLog(@"[NEXUS] no rule matched (version drift), passthrough");
            pthread_mutex_unlock(&gLock);
            return;
        }

        NSData *od = [out dataUsingEncoding:NSUTF8StringEncoding];
        if (!nexusWriteFile(sp, od)) {
            NSLog(@"[NEXUS] shadow write failed");
            pthread_mutex_unlock(&gLock);
            return;
        }

        strlcpy(gShadow, sp, sizeof(gShadow));
        strlcpy(gSrc, jsPath, sizeof(gSrc));
        NSLog(@"[NEXUS] shadow ready rules=%lu", (unsigned long)applied);
    }
    pthread_mutex_unlock(&gLock);
}

static FILE *nexus_fopen(const char *path, const char *mode) {
    if (path && strstr(path, "/assets/main/index.js") && !strstr(path, "nexus_shadow")) {
        nexusEnsureShadow(path);

        char sp[PATH_MAX];
        BOOL has = NO;
        pthread_mutex_lock(&gLock);
        if (gShadow[0]) { strlcpy(sp, gShadow, sizeof(sp)); has = YES; }
        pthread_mutex_unlock(&gLock);

        if (has) return orig_fopen(sp, mode);
    }
    return orig_fopen(path, mode);
}

__attribute__((constructor)) static void nexusInit(void) {
    struct rebinding rb = { "fopen", (void *)nexus_fopen, (void **)&orig_fopen };
    int rc = rebind_symbols(&rb, 1);
    NSLog(@"[NEXUS] loaded, fishhook fopen rc=%d", rc);
}
