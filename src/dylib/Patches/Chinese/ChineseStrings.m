#import "Chinese.h"

// Hook NSBundle's localization lookup so every NSLocalizedString the Dia app itself asks for is served from the
// embedded catalog. This replaces dia-zh-patch's approach of writing Localizable.strings into 64 resource
// bundles, so those bundles' code signatures are never touched and nothing has to be re-signed.
static BOOL DPIsDiaBundle(NSBundle *bundle) {
    static NSString *prefix;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ prefix = NSBundle.mainBundle.bundlePath; });
    return prefix.length && [bundle.bundlePath hasPrefix:prefix];
}

// When DIA_ZH_MISSING_LOG names a file, every lookup the word list can't answer is appended once, so new Dia
// strings can be found by opening each settings pane and reading the log instead of guessing.
static void DPChineseLogMissing(NSString *key, NSString *value) {
    const char *path = getenv("DIA_ZH_MISSING_LOG");
    if (!path || !*path) return;
    if (!key.length && !value.length) return;
    if (key.length > 400 || value.length > 400) return;
    if ([key containsString:@"\n"] || [value containsString:@"\n"]) return;
    static NSMutableSet<NSString *> *seen;
    if (!seen) seen = [NSMutableSet set];
    NSString *line = [NSString stringWithFormat:@"%@\t%@", key ?: @"", value ?: @""];
    if ([seen containsObject:line]) return;
    [seen addObject:line];
    NSString *text = [line stringByAppendingString:@"\n"];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:@(path)];
    if (handle) {
        @try { [handle seekToEndOfFile]; [handle writeData:[text dataUsingEncoding:NSUTF8StringEncoding]]; }
        @finally { [handle closeFile]; }
    } else {
        [text writeToFile:@(path) atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    }
}

static NSString *DPChineseBundleLookup(NSBundle *bundle, SEL _cmd, NSString *key, NSString *value, NSString *table) {
    if (DPChineseTranslate && DPIsDiaBundle(bundle)) {
        NSDictionary<NSString *, NSString *> *catalog = DPChineseCatalog();
        // SwiftUI and some Dia views pass a symbolic key with the English text as the fallback value, so a miss
        // on the key still has a chance: translate the fallback value, which is what would actually be shown.
        NSString *translated = key.length ? catalog[key] : nil;
        if (!translated.length && value.length && ![value isEqual:key]) translated = catalog[value];
        if (translated.length) return translated;
        DPChineseLogMissing(key, value);
    }
    return DPCallOriginal(DPChineseBundleLookup, bundle, key, value, table);
}

void DPChineseInstallBundleHook(void) {
    DPHookClass(NSBundle.class, @selector(localizedStringForKey:value:table:), (IMP)DPChineseBundleLookup);
}
