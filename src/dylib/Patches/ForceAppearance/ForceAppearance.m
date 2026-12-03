#import "ForceAppearance.h"

static NSMenu *DPAppearanceChoices(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Appearance"];
    for (NSArray *item in @[ @[ @"Follow System", @"system" ], @[ @"Always Light", @"light" ], @[ @"Always Dark", @"dark" ] ]) {
        NSMenuItem *entry = [[NSMenuItem alloc] initWithTitle:item[0] action:nil keyEquivalent:@""];
        entry.representedObject = item[1];
        [menu addItem:entry];
    }
    return menu;
}

static NSString *DPChosenAppearance(void) { return DPChoice(&DPForceAppearance) ?: @"system"; }

// nil hands the look back to macOS, which is what "Follow System" means.
static NSAppearance *DPWantedAppearance(void) {
    NSString *choice = DPChosenAppearance();
    if ([choice isEqualToString:@"light"]) return [NSAppearance appearanceNamed:NSAppearanceNameAqua];
    if ([choice isEqualToString:@"dark"]) return [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    return nil;
}

// Dia recolours itself from the page it is showing, so opening a dark site flipped Dia back to dark under "Always
// Light". Substitute the wanted look at the moment it is written: putting it back afterwards from a timer left the
// dark value on screen for a frame or two, which is the flash. Dia's recolor goes through the window's setter, not
// -[NSApplication setAppearance:], which is why hooking only the latter caught nothing.
static NSAppearance *DPForcedAppearance(void) {
    return DPForceAppearance.on ? DPWantedAppearance() : nil;
}

static void DPWindow_setAppearance(NSWindow *self, SEL _cmd, NSAppearance *appearance) {
    NSAppearance *forced = DPIsKind(self, DPDiaWindow) ? DPForcedAppearance() : nil;
    DPCallOriginal(DPWindow_setAppearance, self, forced ?: appearance);
}

static void DPApplication_setAppearance(NSApplication *self, SEL _cmd, NSAppearance *appearance) {
    DPCallOriginal(DPApplication_setAppearance, self, DPForcedAppearance() ?: appearance);
}

static void DPPutBackAppearance(void) {
    NSAppearance *wanted = DPForcedAppearance();
    if (!wanted) return;
    if (NSApp.appearance != wanted) NSApp.appearance = wanted;
    for (NSWindow *window in NSApp.windows)
        if (window.appearance != wanted && !window.sheetParent && DPIsKind(window, DPDiaWindow)) window.appearance = wanted;
}

// Runs whether or not the patch was already on at launch: DPSetPatch returns early for a patch that was on before, so
// .apply alone left a forced look unapplied until the choice was touched again. The timer is only a backstop for any
// path that bypasses both setters, so it can be slow enough not to matter.
static void DPInstallForceAppearance(void) {
    static NSTimer *guard;
    DPHookClass(NSWindow.class, @selector(setAppearance:), (IMP)DPWindow_setAppearance);
    DPHookClass(NSApplication.class, @selector(setAppearance:), (IMP)DPApplication_setAppearance);
    [guard invalidate];
    guard = [NSTimer timerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) { DPPutBackAppearance(); }];
    [NSRunLoop.mainRunLoop addTimer:guard forMode:NSRunLoopCommonModes];
}

static void DPApplyForceAppearance(DPPatch *patch) { DPPutBackAppearance(); }

DP_PATCH(DPForceAppearance) {
    .key = @"forceAppearance",
    .order = 118,
    .defaultOn = NO,
    .title = @"Force Appearance",
    .detail = @"Keep Dia’s own windows, sidebar and menus in a light or dark look whatever macOS is set to, even when "
              @"a page asks for the other one. Pages themselves follow the site and the system, which Chromium decides.",
    .symbol = @"circle.lefthalf.filled",
    .tint = @"systemYellowColor",
    .section = @"App",
    .classes = DPClasses(DPDiaAppConfiguration),
    .install = DPInstallForceAppearance,
    .choice = @"forceAppearanceChoice",
    .defaultChoice = @"system",
    .choices = DPAppearanceChoices,
    .apply = DPApplyForceAppearance,
};
