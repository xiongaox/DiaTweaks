#import "ChineseLocalization.h"
#import "TweakPrefs.h"
#include <mach-o/getsect.h>

extern const struct mach_header_64 _mh_execute_header;

// Ported from dia-zh-patch's derive-webui-manifest.mjs / patch-webui.jxa (MIT). A word-list entry is only
// replaced in one of four exact quoting shapes, so bare words in code are never touched; per-file counts are
// simulated first, and nothing is written unless every source string is fully consumed with no leftovers.

static NSString *DPCLNormalized(NSString *path) {
    return [path stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
}

static BOOL DPCLExcluded(NSString *relative) {
    NSString *n = DPCLNormalized(relative);
    for (NSString *fragment in @[ @".map", @"/agents/", @"/prompts/", @"-prompt.txt", @"/spec.yaml" ])
        if ([n containsString:fragment]) return YES;
    return NO;
}

static BOOL DPCLSkipDirectory(NSString *name) {
    return [@[ @"DevTools", @"__pycache__", @".git" ] containsObject:name];
}

static BOOL DPCLSkipRoot(NSString *name) {
    if ([name hasPrefix:@"Highlightr_"] || [name hasPrefix:@"SDWebImage"]) return YES;
    if ([name isEqual:@"BoostBrowser_SupertabEngine"] || [name isEqual:@"BoostBrowser_SupertabEngine.bundle"]) return YES;
    if ([name isEqual:@"DevTools"]) return YES;
    return NO;
}

static BOOL DPCLSkipFile(NSString *name) {
    NSString *l = name.lowercaseString;
    for (NSString *needle in @[ @"credits", @"license", @"licence", @"third-party", @"third_party", @"thirdparty" ])
        if ([l containsString:needle]) return YES;
    return [l hasSuffix:@".min.js"];
}

static BOOL DPCLIsWebFile(NSString *name) {
    NSString *extension = name.pathExtension.lowercaseString;
    return [extension isEqual:@"js"] || [extension isEqual:@"html"];
}

// The dictionary embedded from zh-Hans.strings (same one the dylib uses), read from our own __TEXT section.
static NSDictionary<NSString *, NSString *> *DPCLCatalog(void) {
    unsigned long size = 0;
    const uint8_t *bytes = getsectiondata(&_mh_execute_header, "__TEXT", "__zh_hans", &size);
    if (!bytes || !size) return @{};
    NSData *data = [NSData dataWithBytesNoCopy:(void *)bytes length:size freeWhenDone:NO];
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:nil];
    return [plist isKindOfClass:NSDictionary.class] ? plist : @{};
}

// Mirror of the "chineseLocalization" switch: unset means its default (on), paused/safe mode means off.
static BOOL DPCLEnabled(NSString *home) {
    NSFileManager *files = NSFileManager.defaultManager;
    if ([files fileExistsAtPath:[home stringByAppendingPathComponent:@"paused"]]) return NO;
    if ([[NSDictionary dictionaryWithContentsOfFile:[home stringByAppendingPathComponent:@"safe-mode.plist"]][@"level"] integerValue] > 0) return NO;
    id value = DPPref(@"chineseLocalization");
    if (!value) return YES;  // defaultOn
    return [value respondsToSelector:@selector(boolValue)] && [value boolValue];
}

static BOOL DPCLRun(NSArray<NSString *> *arguments, NSString **output) {
    NSTask *task = [NSTask new];
    task.launchPath = arguments.firstObject;
    task.arguments = [arguments subarrayWithRange:NSMakeRange(1, arguments.count - 1)];
    NSPipe *pipe = [NSPipe pipe];
    task.standardOutput = pipe;
    task.standardError = pipe;
    @try { [task launch]; } @catch (NSException *exception) { if (output) *output = exception.reason; return NO; }
    NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
    [task waitUntilExit];
    if (output) *output = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return task.terminationStatus == 0;
}

// ---- discovery ----

static BOOL DPCLDirectoryHasText(NSString *directory, NSString *relative) {
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *name in [files contentsOfDirectoryAtPath:directory error:NULL]) {
        NSString *child = relative.length ? [relative stringByAppendingPathComponent:name] : name;
        if (DPCLExcluded(child)) continue;
        NSString *full = [directory stringByAppendingPathComponent:name];
        BOOL isDirectory = NO;
        if (![files fileExistsAtPath:full isDirectory:&isDirectory]) continue;
        if (isDirectory) {
            if (DPCLSkipDirectory(name) || DPCLSkipRoot(name)) continue;
            if (DPCLDirectoryHasText(full, child)) return YES;
        } else if (DPCLIsWebFile(name) && !DPCLSkipFile(name)) {
            return YES;
        }
    }
    return NO;
}

static void DPCLWalkRoots(NSString *resources, NSString *relative, NSMutableArray<NSString *> *roots) {
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *name in [files contentsOfDirectoryAtPath:resources error:NULL]) {
        NSString *child = relative.length ? [relative stringByAppendingPathComponent:name] : name;
        if (DPCLExcluded(child)) continue;
        NSString *full = [resources stringByAppendingPathComponent:name];
        BOOL isDirectory = NO;
        if (![files fileExistsAtPath:full isDirectory:&isDirectory] || !isDirectory) continue;
        if (DPCLSkipDirectory(name) || DPCLSkipRoot(name)) continue;
        if (DPCLDirectoryHasText(full, child)) [roots addObject:[@"Contents/Resources" stringByAppendingPathComponent:child]];
        else DPCLWalkRoots(full, child, roots);
    }
}

static NSArray<NSDictionary<NSString *, NSString *> *> *DPCLCollectFiles(NSString *app, NSString *root) {
    NSMutableArray<NSDictionary<NSString *, NSString *> *> *out = [NSMutableArray new];
    NSString *rootAbsolute = [app stringByAppendingPathComponent:root];
    NSFileManager *files = NSFileManager.defaultManager;
    for (NSString *relative in [files enumeratorAtPath:rootAbsolute]) {
        NSString *webRelative = [root stringByAppendingPathComponent:relative];
        if (DPCLExcluded(webRelative)) continue;
        if (!DPCLIsWebFile(relative) || DPCLSkipFile(relative.lastPathComponent)) continue;
        NSString *full = [rootAbsolute stringByAppendingPathComponent:relative];
        BOOL isDirectory = NO;
        [files fileExistsAtPath:full isDirectory:&isDirectory];
        if (isDirectory) continue;
        [out addObject:@{ @"full" : full, @"rel" : webRelative }];
    }
    return out;
}

// ---- quoting variants ----

static NSArray<NSArray<NSString *> *> *DPCLVariants(NSString *source, NSString *target) {
    NSString *(^doubleQuoted)(NSString *) = ^NSString *(NSString *s) {
        return [[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
    };
    NSString *(^singleQuoted)(NSString *) = ^NSString *(NSString *s) {
        return [[s stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"'" withString:@"\\'"];
    };
    return @[
        @[ [NSString stringWithFormat:@"\"%@\"", doubleQuoted(source)], [NSString stringWithFormat:@"\"%@\"", doubleQuoted(target)] ],
        @[ [NSString stringWithFormat:@"'%@'", singleQuoted(source)], [NSString stringWithFormat:@"'%@'", singleQuoted(target)] ],
        @[ [NSString stringWithFormat:@">%@<", source], [NSString stringWithFormat:@">%@<", target] ],
        @[ [NSString stringWithFormat:@"&quot;%@&quot;", source], [NSString stringWithFormat:@"&quot;%@&quot;", target] ],
    ];
}

static NSUInteger DPCLCount(NSString *text, NSString *needle) {
    if (!needle.length || !text.length) return 0;
    NSUInteger count = 0;
    NSRange search = NSMakeRange(0, text.length);
    while (search.length) {
        NSRange found = [text rangeOfString:needle options:0 range:search];
        if (found.location == NSNotFound) break;
        count++;
        NSUInteger next = NSMaxRange(found);
        if (next >= text.length) break;
        search = NSMakeRange(next, text.length - next);
    }
    return count;
}

NSString *DPPrepareChinese(NSString *app, NSString *home, NSArray<NSString *> *identity) {
    if (!DPCLEnabled(home)) return nil;
    NSDictionary<NSString *, NSString *> *catalog = DPCLCatalog();
    if (!catalog.count) return @"kept Chinese WebUI translation: its word list isn't built in";

    NSMutableArray<NSString *> *roots = [NSMutableArray new];
    DPCLWalkRoots([app stringByAppendingPathComponent:@"Contents/Resources"], @"", roots);
    if (!roots.count) return @"kept Chinese WebUI translation: this Dia has no web UI";

    NSMutableArray<NSDictionary<NSString *, NSString *> *> *files = [NSMutableArray new];
    for (NSString *root in roots) [files addObjectsFromArray:DPCLCollectFiles(app, root)];
    if (!files.count) return @"kept Chinese WebUI translation: no web UI files found";

    NSMutableDictionary<NSString *, NSString *> *contents = [NSMutableDictionary new];
    NSMutableDictionary<NSString *, NSString *> *relation = [NSMutableDictionary new];
    for (NSDictionary<NSString *, NSString *> *file in files) {
        NSData *data = [NSData dataWithContentsOfFile:file[@"full"]];
        NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (!text) continue;
        contents[file[@"full"]] = text;
        relation[file[@"full"]] = file[@"rel"];
    }

    // Build rules: word-list pairs that really occur in this build, with per-file counts.
    NSMutableArray<NSDictionary *> *rules = [NSMutableArray new];
    for (NSString *source in catalog) {
        NSString *target = catalog[source];
        if (source.length <= 2 || [source isEqual:target]) continue;
        NSArray<NSArray<NSString *> *> *variants = DPCLVariants(source, target);
        NSMutableArray<NSDictionary *> *matched = [NSMutableArray new];
        NSUInteger total = 0;
        for (NSString *path in contents) {
            NSString *text = contents[path];
            NSUInteger count = 0;
            for (NSArray<NSString *> *variant in variants) count += DPCLCount(text, variant[0]);
            if (count) { [matched addObject:@{ @"path" : path, @"count" : @(count) }]; total += count; }
        }
        if (total) [rules addObject:@{ @"source" : source, @"target" : target, @"files" : matched }];
    }
    if (!rules.count) return @"kept Chinese WebUI translation: nothing in the word list matches this build";

    // Simulate the whole replacement in memory so any surprise is caught before a byte is written.
    NSMutableDictionary<NSString *, NSMutableString *> *patched = [NSMutableDictionary new];
    for (NSString *path in contents) patched[path] = [contents[path] mutableCopy];
    for (NSDictionary *rule in rules) {
        NSArray<NSArray<NSString *> *> *variants = DPCLVariants(rule[@"source"], rule[@"target"]);
        for (NSDictionary *file in rule[@"files"]) {
            NSMutableString *text = patched[file[@"path"]];
            for (NSArray<NSString *> *variant in variants) {
                NSString *next = [text stringByReplacingOccurrencesOfString:variant[0] withString:variant[1]];
                [text setString:next];
            }
        }
    }
    for (NSDictionary *rule in rules) {
        NSArray<NSArray<NSString *> *> *variants = DPCLVariants(rule[@"source"], rule[@"target"]);
        for (NSDictionary *file in rule[@"files"]) {
            NSString *text = patched[file[@"path"]];
            for (NSArray<NSString *> *variant in variants)
                if (DPCLCount(text, variant[0]) > 0)
                    return [NSString stringWithFormat:@"kept Chinese WebUI translation: %@ still shows \"%@\"", relation[file[@"path"]] ?: file[@"path"], rule[@"source"]];
        }
    }

    // Write only the files that changed, then re-sign each resource bundle we touched (no Mach-O, just a seal).
    NSMutableOrderedSet<NSString *> *changedBundles = [NSMutableOrderedSet new];
    NSUInteger changedFiles = 0;
    for (NSString *path in patched) {
        if ([patched[path] isEqualToString:contents[path]]) continue;
        NSData *data = [patched[path] dataUsingEncoding:NSUTF8StringEncoding];
        if (![data writeToFile:path atomically:YES])
            return [NSString stringWithFormat:@"kept Chinese WebUI translation: couldn't write %@", relation[path] ?: path];
        changedFiles++;
        NSArray<NSString *> *parts = [relation[path] pathComponents];
        if (parts.count > 2 && [parts[2] hasSuffix:@".bundle"]) [changedBundles addObject:parts[2]];
    }

    for (NSString *bundle in changedBundles) {
        NSString *bundlePath = [app stringByAppendingPathComponent:[@"Contents/Resources" stringByAppendingPathComponent:bundle]];
        NSMutableArray<NSString *> *arguments = [@[ @"/usr/bin/codesign", @"--force", @"--timestamp=none", @"--sign" ] mutableCopy];
        [arguments addObjectsFromArray:identity ?: @[ @"-" ]];
        [arguments addObject:bundlePath];
        NSString *message = nil;
        if (!DPCLRun(arguments, &message))
            return [NSString stringWithFormat:@"kept Chinese WebUI translation: couldn't re-sign %@", bundle];
    }

    if (!changedFiles) return nil;
    return [NSString stringWithFormat:@"translated %lu web UI strings in %lu files", (unsigned long)rules.count, (unsigned long)changedFiles];
}
