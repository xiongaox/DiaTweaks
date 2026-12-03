#import "SidebarAddress.h"
#import "Patches/Chinese/Chinese.h"
#import "Settings/Settings.h"

static const CGFloat DPPillHeight = 36, DPPillGap = 6, DPNavigationSpace = 4;
// Dia insets the tab list (pinned grid, folders, tabs) 6pt from the sidebar's sides. We inset it to the pill's own side
// margin so the whole column lines up, instead of only the address pill being wider apart.
static const CGFloat DPContentSideInset = 6;
// The pill's left/right margin and how far the tab list is inset to match it. Saved so it can be adjusted in Settings.
static NSString *const DPInsetSetting = @"sidebarInset";
CGFloat DPPillSideInset(void) {
    id saved = [DPSettingsDefaults() objectForKey:DPInsetSetting];
    double inset = [saved isKindOfClass:NSNumber.class] ? [saved doubleValue] : 10;
    return MIN(MAX(inset, DPContentSideInset), 20);
}
static NSHashTable<NSView *> *DPSidebarRoots;
static char DPContentFrameKey, DPProfileHomeKey, DPProfileWidthKey;

// The space/profile menu ("new ▾") sits in the sidebar's header row and shares it with our navigation buttons, which is
// what squeezes it. This option moves that button to the sidebar's bottom-left instead, above the footer.
static NSString *const DPProfileBottomSetting = @"sidebarProfileBottom";
static BOOL DPProfileToBottom(void) { return [DPSettingsDefaults() boolForKey:DPProfileBottomSetting]; }

static NSView *DPProfileButton(NSView *root) {
    if (!root) return nil;
    Class cls = NSClassFromString(@(DPDiaProfileIndicator));
    return cls ? DPFindView(root, ^BOOL(NSView *view) { return [view isKindOfClass:cls]; }) : nil;
}

// Kept from the moment it's moved so the option can put it back: the row it came from, its frame there, and whether
// Dia had Auto Layout driving it.
// The footer's row: the space dots, and the recent tabs chevron beside them. Either marks where the bottom row sits.
static NSView *DPFooterRow(NSView *root) {
    NSView *footer = DPSubview(root, DPDiaSidebarFooter);
    if (!footer) return nil;
    Class dots = NSClassFromString(@(DPDiaSpaceSwitcher));
    NSView *row = dots ? DPFindView(footer, ^BOOL(NSView *view) { return [view isKindOfClass:dots]; }) : nil;
    return row ?: footer;
}

// The title's own width plus its left inset on both sides, so the hover background hugs the text. Dia's title view is
// the one child with a real width; the rest are full-size or empty decoration.
static CGFloat DPProfileButtonWidth(NSView *button) {
    CGFloat left = 0, right = 0;
    for (NSView *sub in button.subviews) {
        if (sub.hidden || NSWidth(sub.frame) < 1 || NSWidth(sub.frame) >= NSWidth(button.frame) - 0.5) continue;
        left = left > 0 ? MIN(left, NSMinX(sub.frame)) : NSMinX(sub.frame);
        right = MAX(right, NSMaxX(sub.frame));
    }
    if (right <= left) return MAX(28, ceil(button.fittingSize.width));
    return ceil(right + left);
}

static void DPPlaceProfileButton(NSView *root) {
    NSView *button = DPProfileButton(root);
    if (!button) return;
    if (!DPProfileToBottom()) {
        NSArray *home = DPGet(button, &DPProfileHomeKey);
        if (!home) return;
        NSView *row = home[0];
        NSLayoutConstraint *wide = DPGet(button, &DPProfileWidthKey);
        if (wide) { wide.active = NO; DPSet(button, &DPProfileWidthKey, nil); }
        button.translatesAutoresizingMaskIntoConstraints = [home[2] boolValue];
        if (row && button.superview != row) [row addSubview:button];
        button.hidden = NO;
        button.frame = [home[1] rectValue];
        DPSet(button, &DPProfileHomeKey, nil);
        [row setNeedsLayout:YES];
        return;
    }
    if (!DPGet(button, &DPProfileHomeKey)) {
        NSView *row = button.superview;
        if (!row) return;
        DPSet(button, &DPProfileHomeKey, @[ row, @(button.frame), @(button.translatesAutoresizingMaskIntoConstraints) ]);
    }
    // The header builds its row with a stack view; a plain frame only holds once the button stops asking Auto Layout.
    button.translatesAutoresizingMaskIntoConstraints = YES;
    if (button.superview != root) [root addSubview:button positioned:NSWindowAbove relativeTo:nil];
    CGFloat inset = DPPillSideInset();
    CGFloat height = MAX(22, MIN(NSHeight(button.frame), 30));
    // Only as wide as its title plus the same padding on both sides. Dia lays the title out at x=9 and sizes the button
    // independently, so a short name sat at the left of a much wider button and hovering showed a band of empty
    // background to its right. A plain frame loses to Dia's own width constraint, so pin the width instead.
    CGFloat width = MIN(DPProfileButtonWidth(button), MAX(0, NSWidth(root.bounds) - 2 * inset));
    NSLayoutConstraint *wide = DPGet(button, &DPProfileWidthKey);
    if (!wide) {
        DPSet(button, &DPProfileWidthKey, wide = [button.widthAnchor constraintEqualToConstant:width]);
        wide.active = YES;
    }
    if (fabs(wide.constant - width) > 0.5) wide.constant = width;
    // Level with the footer's own row (the space dots and the recent tabs chevron), not floating above it: measure that
    // row and put the button's middle on it.
    NSView *row = DPFooterRow(root);
    CGFloat middle;
    if (row) {
        NSRect rowFrame = [root convertRect:row.bounds fromView:row];
        middle = NSMidY(rowFrame);
    } else {
        NSView *footer = DPSubview(root, DPDiaSidebarFooter);
        CGFloat bottom = footer ? NSMinY([root convertRect:footer.bounds fromView:footer]) : NSMinY(root.bounds);
        middle = root.isFlipped ? bottom - height / 2 - 4 : NSHeight(root.bounds) - bottom + height / 2 + 4;
    }
    button.frame = NSMakeRect(inset, round(middle - height / 2), width, height);
    button.hidden = NO;
}

static void DPApplyProfileButton(void) {
    for (NSView *root in DPSidebarRoots.allObjects) DPPlaceProfileButton(root);
}

CGFloat DPSidebarAddressProgress(void) { return DPSidebarAddress.progress * DPHideToolbar.progress; }

static NSView *DPOurs(NSView *parent, BOOL (*is)(NSView *)) {
    for (NSView *sub in parent.subviews) if (is(sub)) return sub;
    return nil;
}

static NSRect DPLaidOutContent(NSView *view) {
    return [DPDiaValue(view, &DPContentFrameKey, @(view.frame)) rectValue];
}

// The tab list: the full-width view Dia puts straight under the header.
static NSView *DPSidebarContent(NSView *root, NSView *header) {
    for (NSView *sub in root.subviews) {
        NSRect laidOut = DPLaidOutContent(sub);
        BOOL theirs = sub != header && !DPIsSidebarPill(sub) && !DPIsKind(sub, DPDiaSidebarFooter);
        if (theirs && NSWidth(laidOut) == NSWidth(root.bounds) && fabs(NSMinY(laidOut) - NSMaxY(header.frame)) < 0.5) return sub;
    }
    return nil;
}

static void DPPlacePill(NSView *root) {
    NSView *header = DPSubview(root, DPDiaSidebarHeader), *content = header && root.isFlipped ? DPSidebarContent(root, header) : nil;
    if (!content) return;
    CGFloat progress = DPSidebarAddressProgress(), shift = round((DPPillHeight + DPPillGap) * progress);
    NSView *pill = DPOurs(root, DPIsSidebarPill);
    if (!pill && progress > 0) [root addSubview:pill = DPMakeSidebarPill()];
    pill.hidden = progress == 0;
    pill.alphaValue = progress;
    CGFloat inset = DPPillSideInset();
    pill.frame = NSMakeRect(inset, NSMaxY(header.frame) + shift - DPPillHeight - DPPillGap, MAX(0, NSWidth(root.bounds) - 2 * inset), DPPillHeight);
    DPRefreshSidebarPill(pill);

    NSRect laidOut = DPLaidOutContent(content), frame = laidOut;
    CGFloat side = MAX(0, inset - DPContentSideInset);
    frame.origin.x += side;
    frame.size.width = MAX(0, NSWidth(laidOut) - 2 * side);
    frame.origin.y += shift;
    frame.size.height = MAX(0, NSHeight(laidOut) - shift);
    DPOverride(content, &DPContentFrameKey, @(laidOut), @(frame));
    if (!NSEqualRects(content.frame, frame) && DPMayAdjust(content)) content.frame = frame;
}

// Right of the profile button, where the header is empty. A sidebar too narrow for both goes without the buttons.
static void DPPlaceNavigation(NSView *header) {
    CGFloat progress = DPSidebarAddressProgress();
    NSView *navigation = DPOurs(header, DPIsSidebarNavigation), *row = DPSubview(header, "NSStackView");
    if (!row || (!navigation && progress == 0)) return;
    if (!navigation) [header addSubview:navigation = DPMakeSidebarNavigation()];
    CGFloat left = NSMinX(row.frame), right = NSMaxX(row.frame);
    for (NSView *item in row.subviews) {
        if (item.hidden) continue;
        // The profile button's wrapper fills the row, so measure what it holds. Moving the profile button to the bottom
        // leaves that wrapper empty but still full-width; measuring it would push `left` past `right` and hide us.
        NSView *shown = item.subviews.count == 1 ? item.subviews.firstObject : item;
        if (!shown.subviews.count && NSWidth(shown.frame) > NSWidth(row.frame) / 2) continue;
        NSRect frame = [header convertRect:shown.bounds fromView:shown];
        if (NSMidX(frame) > NSMidX(row.frame) && NSWidth(frame) < NSWidth(row.frame) / 2) right = MIN(right, NSMinX(frame) - DPNavigationSpace);
        else left = MAX(left, NSMaxX(frame) + DPNavigationSpace);
    }
    // A running download puts TabSurface's downloads button at the header's right; keep our buttons to its left so the
    // two don't overlap while it animates in, instead of only settling once the download ends and the header relayouts.
    NSView *downloads = DPFindView(header, ^BOOL(NSView *view) {
        return DPIsKind(view, DPDiaDownloadsButton) && !view.hiddenOrHasHiddenAncestor;
    });
    if (!downloads && header.window) downloads = DPFindView(header.window.contentView, ^BOOL(NSView *view) {
        return DPIsKind(view, DPDiaDownloadsButton) && !view.hiddenOrHasHiddenAncestor;
    });
    if (downloads) {
        NSRect df = [header convertRect:downloads.bounds fromView:downloads];
        if (df.size.width > 1 && NSIntersectsRect(df, header.bounds)) right = MIN(right, NSMinX(df) - DPNavigationSpace);
    }
    NSSize size = DPSidebarNavigationSize();
    navigation.hidden = progress == 0 || right - left < size.width;
    navigation.alphaValue = progress;
    navigation.frame = NSMakeRect(right - size.width, round(NSMidY(row.frame) - size.height / 2), size.width, size.height);
    DPRefreshSidebarNavigation(navigation);
}

static void DPSidebarAddress_viewDidLayout(NSViewController *self, SEL _cmd) {
    DPCallOriginal(DPSidebarAddress_viewDidLayout, self);
    [DPSidebarRoots addObject:self.view];
    DPPlacePill(self.view);
    DPPlaceProfileButton(self.view);
}

static void DPSidebarAddressHeader_layout(NSView *self, SEL _cmd) {
    DPCallOriginal(DPSidebarAddressHeader_layout, self);
    DPPlaceNavigation(self);
    DPPlaceProfileButton(self.superview);
}

static void DPRelayoutSidebarAddress(void) {
    for (NSView *root in DPSidebarRoots) DPSubview(root, DPDiaSidebarHeader).needsLayout = YES;
    DPRelayoutViews(DPSidebarRoots);
    DPApplyProfileButton();
}

// Dia tells nobody here when the page or its history changes, so the sidebar looks at the toolbar a few times a second.
static void DPInstallSidebarAddress(void) {
    DPSidebarRoots = [NSHashTable weakObjectsHashTable];
    DPHook(DPDiaSidebarController, @selector(viewDidLayout), (IMP)DPSidebarAddress_viewDidLayout);
    DPHook(DPDiaSidebarHeader, @selector(layout), (IMP)DPSidebarAddressHeader_layout);
    DPInstallSidebarGo();
    NSTimer *timer = [NSTimer timerWithTimeInterval:0.25 repeats:YES block:^(NSTimer *t) {
        if (DPSidebarAddressProgress() == 0) return;
        for (NSView *root in DPSidebarRoots.allObjects) {
            if (!root.window.visible) continue;
            DPRefreshSidebarPill(DPOurs(root, DPIsSidebarPill));
            NSView *header = DPSubview(root, DPDiaSidebarHeader);
            if (header) DPPlaceNavigation(header);
            DPPlaceProfileButton(root);
        }
    }];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
}

static NSString *DPVerifySidebarAddress(DPPatch *patch) {
    BOOL on = patch->on && DPHideToolbar.on;
    for (NSView *header in DPFindViews(DPDiaSidebarHeader)) {
        NSView *root = header.superview, *pill = DPOurs(root, DPIsSidebarPill);
        if (header.hiddenOrHasHiddenAncestor || !root.isFlipped) continue;
        BOOL shown = pill && !pill.hidden && pill.alphaValue > 0.99;
        if (shown != on) return on ? @"no address in the sidebar" : @"address still shows in the sidebar";
        CGFloat edge = on ? NSMaxY(pill.frame) + DPPillGap : NSMaxY(header.frame);
        if (on && fabs(NSMinY(pill.frame) - NSMaxY(header.frame)) > 0.5) return @"address isn't under the sidebar's header";
        NSView *below = nil;
        for (NSView *sub in root.subviews)
            if (sub != header && sub != pill && !sub.hidden && !DPIsKind(sub, DPDiaSidebarFooter) && fabs(NSMinY(sub.frame) - edge) < 0.5) below = sub;
        if (!below) return on ? @"tabs didn't move down to make room for the address" : @"tabs aren't back under the sidebar's header";
    }
    return nil;
}

@interface DPInsetRow : NSStackView <NSTextFieldDelegate>
@property NSSlider *slider;
@property NSTextField *field;
@end

@implementation DPInsetRow
- (void)tune:(NSControl *)control {
    double inset = round(MIN(MAX(control.doubleValue, DPContentSideInset), 20));
    self.slider.doubleValue = self.field.doubleValue = inset;
    [DPSettingsDefaults() setDouble:inset forKey:DPInsetSetting];
    for (NSView *root in DPSidebarRoots.allObjects) DPPlacePill(root);
}
- (void)moveProfile:(NSControl *)control {
    [DPSettingsDefaults() setBool:((NSSwitch *)control).state == NSControlStateValueOn forKey:DPProfileBottomSetting];
    DPApplyProfileButton();
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (command == @selector(moveUp:)) self.field.doubleValue += 1;
    else if (command == @selector(moveDown:)) self.field.doubleValue -= 1;
    else return NO;
    [self tune:self.field];
    [textView selectAll:nil];
    return YES;
}
@end

static NSArray<NSView *> *DPSidebarAddressRows(void) {
    DPInsetRow *row = [DPInsetRow new];
    double inset = DPPillSideInset();
    row.slider = [NSSlider sliderWithValue:inset minValue:DPContentSideInset maxValue:20 target:row action:@selector(tune:)];
    row.field = [NSTextField textFieldWithString:@""];
    NSNumberFormatter *whole = [NSNumberFormatter new];
    whole.maximumFractionDigits = 0;
    row.field.formatter = whole;
    row.field.doubleValue = inset;
    row.field.alignment = NSTextAlignmentRight;
    row.field.target = row.field.delegate = row;
    row.field.action = @selector(tune:);
    [row.field.widthAnchor constraintEqualToConstant:44].active = YES;
    [row.slider setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSTextField *hint = [NSTextField wrappingLabelWithString:DPZh(@"The left and right margin of the address pill, and of the tabs below it. 6 pt is Dia’s own; 10 pt matches Arc.")];
    hint.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    hint.textColor = NSColor.secondaryLabelColor;
    NSStackView *controls = [NSStackView stackViewWithViews:@[ row.slider, row.field, [NSTextField labelWithString:@"pt"] ]];
    [row setViews:@[ [NSTextField labelWithString:DPZh(@"Side Inset")], controls, hint ] inGravity:NSStackViewGravityTop];
    row.orientation = NSUserInterfaceLayoutOrientationVertical;
    row.alignment = NSLayoutAttributeLeading;
    [controls.widthAnchor constraintEqualToAnchor:row.widthAnchor].active = YES;

    NSSwitch *toggle = [NSSwitch new];
    toggle.state = DPProfileToBottom() ? NSControlStateValueOn : NSControlStateValueOff;
    toggle.target = row;
    toggle.action = @selector(moveProfile:);
    // DPRow is what every other switch in Settings uses: it pins the control 12pt from the row's right edge. The title
    // and its hint go in as one column so the switch sits beside them, the way the toolbar switches read.
    NSTextField *title = DPLabel(DPZh(@"Profile at Bottom Left"), 13, NSFontWeightRegular, NSColor.labelColor);
    NSTextField *profileHint = [NSTextField wrappingLabelWithString:DPZh(@"Move Dia’s space and profile switcher out of the header to the sidebar’s bottom left, leaving room for the buttons.")];
    profileHint.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    profileHint.textColor = NSColor.secondaryLabelColor;
    NSView *switchRow = DPRow(DPColumn(@[ title, profileHint ], 2), toggle);
    return @[ row, switchRow ];
}

DP_PATCH(DPSidebarAddress) {
    .key = @"sidebarAddress",
    .order = 47,
    .title = @"Show Address in Sidebar",
    .detail = @"Show the page’s address at the top of the sidebar, with back, forward and reload beside the window buttons. Click the address or press ⌘L to open Dia’s command bar over it.",
    .symbol = @"sidebar.squares.left",
    .tint = @"systemIndigoColor",
    .requires = @"hideToolbar",
    .section = @"Showing the Toolbar",
    .classes = DPClasses(DPDiaSidebarController, DPDiaSidebarHeader, DPDiaToolbar, DPDiaAddressField, DPDiaPopover, DPDiaCommandBar),
    .settings = DPSettingList({DPSettingNumber, @"sidebarInset", .defaultNumber = 10, .min = 6, .max = 20},
                              {DPSettingBool, @"sidebarProfileBottom", .defaultBool = NO}),
    .rows = DPSidebarAddressRows,
    .install = DPInstallSidebarAddress,
    .relayout = DPRelayoutSidebarAddress,
    .verify = DPVerifySidebarAddress,
};
