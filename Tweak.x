#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include "fishhook.h"

typedef void (*MSHookFunction_t)(void *symbol, void *replace, void **result);

#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <pthread.h>
#include <limits.h>
#include <string.h>

static NSArray<NSArray<NSString *> *> *sheepRules(void) {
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

static void sheepLog(NSString *fmt, ...) {
    @autoreleasepool {
        va_list ap;
        va_start(ap, fmt);
        NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
        va_end(ap);
        NSLog(@"[SheepAdFree] %@", msg);
        // 同时落盘，便于注入场景排查
        static char logPath[PATH_MAX];
        if (logPath[0] == 0) {
            const char *home = getenv("HOME");
            if (home) snprintf(logPath, sizeof(logPath), "%s/Documents/sheep_adfree.log", home);
        }
        if (logPath[0]) {
            FILE *lf = fopen(logPath, "a");
            if (lf) {
                fprintf(lf, "%s\n", msg.UTF8String);
                fclose(lf);
            }
        }
    }
}

static FILE *(*orig_fopen)(const char *, const char *);

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static char gSrc[PATH_MAX];
static char gShadow[PATH_MAX];

static BOOL sheepReadFile(const char *p, NSMutableData *out) {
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

static BOOL sheepWriteFile(const char *p, NSData *d) {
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
static void sheepEnsureShadow(const char *jsPath) {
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
        if (!strstr(root, "/assets/main/index.js")) { pthread_mutex_unlock(&gLock); return; }

        // 影子文件写到沙盒 Library/Caches：App 包目录在 TrollStore/未热更时不可写
        char sp[PATH_MAX];
        const char *home = getenv("HOME");
        if (!home) { pthread_mutex_unlock(&gLock); return; }
        unsigned long h = 5381;
        for (const char *c = jsPath; *c; c++) h = ((h << 5) + h) + (unsigned char)*c;
        snprintf(sp, sizeof(sp), "%s/Library/Caches/sheepmatch_shadow_%lx.js", home, h);

        NSMutableData *md = [NSMutableData data];
        if (!sheepReadFile(jsPath, md) || md.length == 0) {
            pthread_mutex_unlock(&gLock);
            return;
        }

        NSString *src = [[NSString alloc] initWithData:md encoding:NSUTF8StringEncoding];
        if (src.length == 0) { pthread_mutex_unlock(&gLock); return; }

        NSString *out = src;
        NSUInteger applied = 0;
        for (NSArray<NSString *> *rule in sheepRules()) {
            NSRange r = [out rangeOfString:rule[0]];
            if (r.location == NSNotFound) continue;
            out = [out stringByReplacingCharactersInRange:r withString:rule[1]];
            applied++;
        }

        if (applied == 0) {
            sheepLog(@"no rule matched for %s (version drift), passthrough", jsPath);
            pthread_mutex_unlock(&gLock);
            return;
        }

        NSData *od = [out dataUsingEncoding:NSUTF8StringEncoding];
        if (!sheepWriteFile(sp, od)) {
            sheepLog(@"shadow write failed path=%s", sp);
            pthread_mutex_unlock(&gLock);
            return;
        }

        strlcpy(gShadow, sp, sizeof(gShadow));
        strlcpy(gSrc, jsPath, sizeof(gSrc));
        sheepLog(@"shadow ready rules=%lu src=%s out=%s", (unsigned long)applied, gSrc, gShadow);
    }
    pthread_mutex_unlock(&gLock);
}

static FILE *sheep_fopen(const char *path, const char *mode) {
    if (path && strstr(path, "/assets/main/index.js") && !strstr(path, "sheepmatch_shadow")) {
        static int hits = 0;
        if (hits++ < 3) sheepLog(@"captured index.js read: %s", path);
        sheepEnsureShadow(path);

        char sp[PATH_MAX];
        BOOL has = NO;
        pthread_mutex_lock(&gLock);
        if (gShadow[0]) { strlcpy(sp, gShadow, sizeof(sp)); has = YES; }
        pthread_mutex_unlock(&gLock);

        if (has) return orig_fopen(sp, mode);
    }
    return orig_fopen(path, mode);
}

static void *sheepFindHookAPI(void) {
    // 依次尝试 ellekit / substrate / 全局符号
    const char *paths[] = {
        "/usr/lib/libellekit.dylib",
        "/var/jb/usr/lib/libellekit.dylib",
        "/usr/lib/libsubstrate.dylib",
        "/var/jb/usr/lib/libsubstrate.dylib",
        "/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate",
        NULL
    };
    void *sym = dlsym(RTLD_DEFAULT, "MSHookFunction");
    if (sym) return sym;
    for (int i = 0; paths[i]; i++) {
        void *h = dlopen(paths[i], RTLD_NOW);
        if (!h) continue;
        sym = dlsym(h, "MSHookFunction");
        if (sym) { sheepLog(@"hook api from %s", paths[i]); return sym; }
    }
    return NULL;
}

__attribute__((constructor)) static void sheepInit(void) {
    @autoreleasepool {
        // 越狱（TweakInject）下进程里已有 ElleKit/Substrate，直接内联 hook。
        void *api = sheepFindHookAPI();
        if (api) {
            ((MSHookFunction_t)api)((void *)fopen, (void *)sheep_fopen, (void **)&orig_fopen);
            sheepLog(@"fopen hooked via MSHookFunction");
            return;
        }
        // TrollFools / IPA 注入：没有 hook 框架，也无法改代码页，改用 fishhook 重绑符号指针。
        struct rebinding rb = { "fopen", (void *)sheep_fopen, (void **)&orig_fopen };
        int rc = rebind_symbols(&rb, 1);
        if (!orig_fopen) orig_fopen = fopen;
        sheepLog(@"fopen rebound via fishhook rc=%d", rc);
    }
}
