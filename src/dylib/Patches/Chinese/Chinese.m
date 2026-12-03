#import "Chinese.h"
#include <mach-o/getsect.h>

extern const struct mach_header_64 __dso_handle;

BOOL DPChineseTranslate;

// The word list is embedded with -Wl,-sectcreate (see the Makefile), so nothing is written next to Dia and
// nothing has to be re-signed. If the sections are missing (a stripped build), both readers return empty and
// Dia simply stays in English instead of crashing.
static NSDictionary<NSString *, NSString *> *DPChineseLoadCatalog(void) {
    unsigned long size = 0;
    const uint8_t *bytes = getsectiondata(&__dso_handle, "__TEXT", "__zh_hans", &size);
    if (!bytes || !size) return @{};
    NSData *data = [NSData dataWithBytesNoCopy:(void *)bytes length:size freeWhenDone:NO];
    NSPropertyListFormat format = 0;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:&format error:nil];
    return [plist isKindOfClass:NSDictionary.class] ? plist : @{};
}

static NSSet<NSString *> *DPChineseLoadMenuKeys(void) {
    unsigned long size = 0;
    const uint8_t *bytes = getsectiondata(&__dso_handle, "__TEXT", "__zh_menu", &size);
    if (!bytes || !size) return [NSSet set];
    NSString *text = [[NSString alloc] initWithBytes:bytes length:size encoding:NSUTF8StringEncoding];
    NSMutableSet<NSString *> *keys = [NSMutableSet set];
    for (NSString *line in [text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSString *key = [line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (key.length && ![key hasPrefix:@"#"]) [keys addObject:key];
    }
    return keys;
}

static NSDictionary<NSString *, NSString *> *DPChineseLoadTweaks(void) {
    unsigned long size = 0;
    const uint8_t *bytes = getsectiondata(&__dso_handle, "__TEXT", "__zh_tweaks", &size);
    if (!bytes || !size) return @{};
    NSData *data = [NSData dataWithBytesNoCopy:(void *)bytes length:size freeWhenDone:NO];
    NSPropertyListFormat format = 0;
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:&format error:nil];
    return [plist isKindOfClass:NSDictionary.class] ? plist : @{};
}

NSDictionary<NSString *, NSString *> *DPChineseCatalog(void) {
    static NSDictionary<NSString *, NSString *> *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ catalog = DPChineseLoadCatalog(); });
    return catalog;
}

NSSet<NSString *> *DPChineseMenuKeys(void) {
    static NSSet<NSString *> *keys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ keys = DPChineseLoadMenuKeys(); });
    return keys;
}

NSDictionary<NSString *, NSString *> *DPChineseTweaksCatalog(void) {
    static NSDictionary<NSString *, NSString *> *catalog;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ catalog = DPChineseLoadTweaks(); });
    return catalog;
}

static void DPZhLogMissing(NSString *text) {
    NSString *path = NSProcessInfo.processInfo.environment[@"DIA_ZH_TWEAKS_LOG"];
    if (!path.length || text.length < 2 || text.length > 200) return;
    if ([text containsString:@"\n"]) return;
    static NSMutableSet<NSString *> *seen;
    if (!seen) seen = [NSMutableSet set];
    if ([seen containsObject:text]) return;
    [seen addObject:text];
    NSString *line = [text stringByAppendingString:@"\n"];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (handle) { @try { [handle seekToEndOfFile]; [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]]; } @finally { [handle closeFile]; } }
    else [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}

NSString *DPZh(NSString *text) {
    if (!DPChineseTranslate || text.length == 0) return text;
    NSDictionary<NSString *, NSString *> *catalog = DPChineseTweaksCatalog();
    NSString *hit = catalog[text];
    if (!hit) hit = catalog[[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]];
    if (!hit) DPZhLogMissing(text);
    return hit ?: text;
}

static void DPChineseInstall(void) {
    // The switch is read before anything hooks, so a disabled launch never translates a single string.
    DPChineseTranslate = DPChinese.on;
    DPChineseInstallMenus();
    DPChineseInstallBundleHook();
}

static void DPChineseApply(DPPatch *patch) {
    DPChineseTranslate = patch->on;
}

// Menus are the visible part, so the check reads the live main menu rather than a hook. A menu that is still
// English while the switch says on means the title hooks never ran.
static NSString *DPChineseVerify(DPPatch *patch) {
    if (DPChineseTranslate != patch->on)
        return patch->on ? @"the switch is on but translation never started" : @"the switch is off but translation is still on";
    NSMenu *main = NSApp.mainMenu;
    if (!patch->on || !main) return nil;
    for (NSMenuItem *item in main.itemArray) {
        if ([item.title isEqualToString:@"File"] || [item.submenu.title isEqualToString:@"File"])
            return @"the File menu is still in English";
    }
    return nil;
}

DP_PATCH(DPChinese) {
    .key = @"chineseLocalization",
    .defaultOn = YES,
    .order = 300,
    .title = @"Chinese Localization",
    .detail = @"Translate Dia’s menus and the native interface into Simplified Chinese. Web page content and AI replies stay as they are.",
    .symbol = @"character.book.closed",
    .tint = @"systemRedColor",
    .section = @"Localization",
    .installLate = YES,
    .install = DPChineseInstall,
    .apply = DPChineseApply,
    .verify = DPChineseVerify,
};
