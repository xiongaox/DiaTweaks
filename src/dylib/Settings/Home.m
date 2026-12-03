#import "Settings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static NSString *const DPRepo = @"https://github.com/JaceThings/DiaTweaks";

static NSView *DPWebRow(NSString *title, NSString *path) {
    NSURL *url = [NSURL URLWithString:[DPRepo stringByAppendingString:path]];
    return DPLinkRow(DPRow(DPLabel(title, 13, NSFontWeightRegular, NSColor.labelColor), DPSymbol(@"arrow.up.right", 11, NSColor.secondaryLabelColor)),
                     title, ^{ [NSWorkspace.sharedWorkspace openURL:url]; });
}

static NSString *DPUpdateSummary(DPUpdates *updates) {
    NSUInteger available = 0, staged = 0;
    for (NSString *part in @[DPDia, DPTweaks]) {
        available += [updates available:part];
        staged += [updates staged:part];
    }
    if (staged) return DPZh(@"Ready to install");
    if (available) return DPChineseTranslate ? [NSString stringWithFormat:@"%lu 个更新", (unsigned long)available]
                                             : [NSString stringWithFormat:@"%lu update%@", available, available == 1 ? @"" : @"s"];
    if (updates.checking) return DPZh(@"Checking…");
    if (updates.checkProblem) return DPZh(@"Couldn’t check");
    return updates.found ? DPZh(@"Up to date") : @"";
}

@implementation DPHomeView {
    NSTextField *_version, *_updateSummary, *_pauseLabel;
    NSButton *_pauseButton;
    NSSwitch *_experimental;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _version = DPLabel(@"", 11, NSFontWeightRegular, NSColor.secondaryLabelColor);
    NSStackView *about = DPColumn(@[DPIconTileOfSize(@"wand.and.stars", NSColor.systemPurpleColor, 56),
                                    DPLabel(@"DiaTweaks", 15, NSFontWeightSemibold, NSColor.labelColor), _version], 2);
    about.alignment = NSLayoutAttributeCenterX;
    [about setCustomSpacing:10 afterView:about.arrangedSubviews.firstObject];

    _updateSummary = DPLabel(@"", 13, NSFontWeightRegular, NSColor.secondaryLabelColor);
    NSStackView *leading = [NSStackView stackViewWithViews:@[
        DPIconTile(@"gearshape.arrow.triangle.2.circlepath", NSColor.systemGrayColor),
        DPLabel(@"Software Update", 13, NSFontWeightRegular, NSColor.labelColor),
    ]];
    leading.spacing = 10;
    __weak DPHomeView *weakSelf = self;
    NSView *updateRow = DPLinkRow(DPRow(leading, DPDisclosure(_updateSummary)), @"Software Update", ^{
        if (weakSelf.open) weakSelf.open(@"Software Update", [DPSoftwareUpdateView new]);
    });
    _pauseLabel = DPLabel(@"", 13, NSFontWeightRegular, NSColor.labelColor);
    _pauseButton = [NSButton buttonWithTitle:@"" target:self action:@selector(togglePause:)];
    NSView *pauseRow = DPRow(_pauseLabel, _pauseButton);
    NSView *restoreRow = DPRow(DPLabel(@"Restore the original Dia without patches.", 13, NSFontWeightRegular, NSColor.labelColor),
                               [NSButton buttonWithTitle:DPZh(@"Restore…") target:self action:@selector(restore:)]);

    _experimental = [NSSwitch new];
    _experimental.controlSize = NSControlSizeSmall;
    _experimental.accessibilityLabel = DPZh(@"Show Experimental Tweaks");
    _experimental.target = self;
    _experimental.action = @selector(toggleExperimental:);
    NSView *experimentalRow = DPRow(DPColumn(@[DPLabel(@"Show Experimental Tweaks", 13, NSFontWeightRegular, NSColor.labelColor),
                                               DPLabel(@"Show tweaks that are still being tested and may break when Dia updates.", 11, NSFontWeightRegular, NSColor.secondaryLabelColor)], 2),
                                    _experimental);
    NSView *fileRows = DPGroup(@[
        DPRow(DPLabel(@"Save your tweaks and their settings to a file.", 13, NSFontWeightRegular, NSColor.labelColor),
              [NSButton buttonWithTitle:DPZh(@"Export…") target:self action:@selector(exportSettings:)]),
        DPRow(DPLabel(@"Load tweaks and settings from a file.", 13, NSFontWeightRegular, NSColor.labelColor),
              [NSButton buttonWithTitle:DPZh(@"Import…") target:self action:@selector(importSettings:)]),
    ]);

    NSTextField *notice = DPLabel(@"DiaTweaks is unofficial and not affiliated with The Browser Company.", 11, NSFontWeightRegular, NSColor.tertiaryLabelColor);
    NSView *help = DPGroup(@[DPWebRow(@"Wiki", @"/wiki"), DPWebRow(@"Report a Bug", @"/issues/new/choose"), DPWebRow(@"GitHub", @"")]);
    DPFillStack(self, @[about, DPGroup(@[updateRow]), DPGroup(@[experimentalRow]), DPHeader(@"Settings File"), fileRows, DPHeader(@"Help"), help,
                        DPGroup(@[pauseRow, restoreRow]), notice]);
    [self setCustomSpacing:20 afterView:about];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updatesDidChange) name:DPUpdatesDidChangeNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(syncRows) name:DPPatchesDidChangeNotification object:nil];
    [self updatesDidChange];
    [self syncRows];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)updatesDidChange {
    DPUpdates *updates = DPUpdates.shared;
    _updateSummary.stringValue = DPUpdateSummary(updates);

    id installed = updates.found[DPTweaks][@"installed"];
    if ([installed isKindOfClass:NSString.class]) {
        NSString *v = [installed hasPrefix:@"v"] ? [installed substringFromIndex:1] : installed;
        _version.stringValue = DPChineseTranslate ? [NSString stringWithFormat:@"版本 %@", v] : [@"Version " stringByAppendingString:v];
    } else _version.stringValue = updates.found ? DPZh(@"Development build") : @"";
    _version.hidden = !_version.stringValue.length;
}

- (void)syncRows {
    DPSyncPauseRow(_pauseLabel, _pauseButton);
    _experimental.state = DPShowsExperimental() ? NSControlStateValueOn : NSControlStateValueOff;
}

- (void)toggleExperimental:(NSSwitch *)sender { DPSetShowsExperimental(sender.state == NSControlStateValueOn); }

- (void)togglePause:(id)sender { DPSetTweaksPaused(!DPPaused, self.window); }

- (void)refresh {
    [self updatesDidChange];
    [self syncRows];
    [DPUpdates.shared checkAutomatically:nil];
}

- (void)restore:(id)sender {
    NSAlert *alert = [NSAlert new];
    alert.messageText = DPZh(@"Restore the original Dia?");
    alert.informativeText = DPZh(@"Dia will relaunch without patches, and its own updater takes over again. Run the installer to patch it again later.");
    [alert addButtonWithTitle:DPZh(@"Restore and Relaunch")];
    [alert addButtonWithTitle:DPZh(@"Cancel")];
    DPPresentAlert(alert, self.window, ^(NSModalResponse response) {
        if (response == NSAlertFirstButtonReturn) DPHandOffAndQuit(@[@"uninstall"]);
    });
}

- (void)report:(NSString *)title text:(NSString *)text {
    NSAlert *alert = [NSAlert new];
    alert.messageText = title;
    alert.informativeText = text ?: @"";
    DPPresentAlert(alert, self.window, ^(NSModalResponse response) {});
}

- (void)exportSettings:(id)sender {
    NSError *error = nil;
    NSData *json = DPExportConfigJSON(&error);
    if (!json) return [self report:DPZh(@"Couldn’t export settings") text:error.localizedDescription];
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[ UTTypeJSON ];
    panel.nameFieldStringValue = @"diatweaks-config.json";
    DPPresentPanel(panel, self.window, ^(NSModalResponse response) {
        NSError *writeError = nil;
        if (response == NSModalResponseOK && ![json writeToURL:panel.URL options:NSDataWritingAtomic error:&writeError])
            [self report:DPZh(@"Couldn’t save the file") text:writeError.localizedDescription];
    });
}

- (void)importSettings:(id)sender {
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowedContentTypes = @[ UTTypeJSON ];
    DPPresentPanel(panel, self.window, ^(NSModalResponse response) {
        NSError *error = nil;
        NSData *data = response == NSModalResponseOK ? [NSData dataWithContentsOfURL:panel.URL options:0 error:&error] : nil;
        if (data) [self confirmImport:data];
        else if (response == NSModalResponseOK) [self report:DPZh(@"Couldn’t read the file") text:error.localizedDescription];
    });
}

- (void)confirmImport:(NSData *)data {
    NSError *error = nil;
    DPConfigPreview *merge = DPPreviewConfigData(data, NO, &error);
    DPConfigPreview *replace = merge ? DPPreviewConfigData(data, YES, &error) : nil;
    if (!replace) return [self report:DPZh(@"Couldn’t import settings") text:error.localizedDescription];
    if (merge.isEmpty && replace.isEmpty) return [self alreadyMatches:merge];

    NSMutableArray<NSString *> *lines = [NSMutableArray new];
    NSString *merged = merge.changes ? [NSString stringWithFormat:@"Merge changes %@.", DPTally(merge.changes, @"value")] : @"Merge changes nothing.";
    NSString *replaced = [NSString stringWithFormat:@"Replace All changes %@.", DPTally(replace.changes, @"value")];
    if (replace.resets) replaced = [replaced stringByAppendingFormat:@" It also resets %@ to defaults.", DPTally(replace.resets, @"value")];
    [lines addObject:merged];
    [lines addObject:[replaced stringByAppendingString:@" Your local tweaks aren’t touched."]];
    [self addNotes:merge to:lines];

    NSAlert *alert = [NSAlert new];
    alert.messageText = DPZh(@"Import settings?");
    alert.informativeText = [lines componentsJoinedByString:@"\n"];
    for (NSString *title in @[ DPZh(@"Merge"), DPZh(@"Replace All"), DPZh(@"Cancel") ]) [alert addButtonWithTitle:title];
    DPPresentAlert(alert, self.window, ^(NSModalResponse response) {
        if (response == NSAlertThirdButtonReturn) return;
        NSError *error = nil;
        DPConfigImport *result = DPImportConfigData(data, response == NSAlertSecondButtonReturn, &error);
        if (result) [self summarize:result];
        else [self report:DPZh(@"Couldn’t import settings") text:error.localizedDescription];
    });
}

static NSString *DPTally(NSUInteger count, NSString *noun) {
    return [NSString stringWithFormat:@"%lu %@%@", count, noun, count == 1 ? @"" : @"s"];
}

- (void)addNotes:(DPConfigPreview *)preview to:(NSMutableArray<NSString *> *)lines {
    [lines addObjectsFromArray:preview.warnings];
    if (preview.unknownKeys.count) [lines addObject:[@"Skipped what this version doesn’t know: " stringByAppendingFormat:@"%@.", [preview.unknownKeys componentsJoinedByString:@", "]]];
    if (preview.setsLaunchFlags) [lines addObject:@"Launch Flags opens Dia with extra options. Only import launch flags from someone you trust."];
}

- (void)alreadyMatches:(DPConfigPreview *)preview {
    NSMutableArray<NSString *> *lines = [NSMutableArray arrayWithObject:@"Nothing in the file differs from this Mac, so nothing needs to change."];
    [self addNotes:preview to:lines];
    NSAlert *alert = [NSAlert new];
    alert.messageText = DPZh(@"Already matches");
    alert.informativeText = [lines componentsJoinedByString:@"\n"];
    [alert addButtonWithTitle:DPZh(@"OK")];
    DPPresentAlert(alert, self.window, ^(NSModalResponse response) {});
}

- (void)summarize:(DPConfigImport *)result {
    NSMutableArray<NSString *> *lines = [NSMutableArray new];
    NSString *applied = [NSString stringWithFormat:@"%lu setting%@ applied", result.appliedCount, result.appliedCount == 1 ? @"" : @"s"];
    [lines addObject:result.resetCount ? [applied stringByAppendingFormat:@" and %lu reset to default.", result.resetCount] : [applied stringByAppendingString:@"."]];
    [lines addObjectsFromArray:result.warnings];
    if (result.unknownKeys.count) [lines addObject:[@"Skipped what this version doesn’t know: " stringByAppendingFormat:@"%@.", [result.unknownKeys componentsJoinedByString:@", "]]];
    if (result.relaunchTitles.count) [lines addObject:[@"Relaunch Dia to finish: " stringByAppendingFormat:@"%@.", [result.relaunchTitles componentsJoinedByString:@", "]]];
    NSAlert *alert = [NSAlert new];
    alert.messageText = DPZh(@"Settings imported");
    alert.informativeText = [lines componentsJoinedByString:@"\n"];
    [alert addButtonWithTitle:result.relaunchTitles.count ? DPZh(@"Relaunch Now") : DPZh(@"OK")];
    if (result.relaunchTitles.count) [alert addButtonWithTitle:DPZh(@"Later")];
    BOOL relaunch = result.relaunchTitles.count > 0;
    DPPresentAlert(alert, self.window, ^(NSModalResponse response) {
        if (relaunch && response == NSAlertFirstButtonReturn) DPHandOffAndQuit(@[@"apply"]);
    });
}
@end
