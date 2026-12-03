#import "SidebarAddress.h"

static const CGFloat DPPillTextInset = 10;

@interface DPCopyButton : NSButton
@property (nonatomic) BOOL hovered;
@end

@implementation DPCopyButton
- (BOOL)wantsUpdateLayer { return YES; }
- (void)updateLayer {
    self.layer.cornerRadius = 6;
    self.layer.backgroundColor = [NSColor.labelColor colorWithAlphaComponent:self.hovered ? 0.14 : 0.0].CGColor;
}
- (void)updateTrackingAreas {
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil]];
    [super updateTrackingAreas];
}
- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; self.contentTintColor = NSColor.labelColor; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; self.contentTintColor = NSColor.secondaryLabelColor; self.needsDisplay = YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor]; }
@end

@interface DPSidebarPill : NSView
@property (nonatomic) NSTextField *label;
@property (nonatomic) NSButton *linkButton;
@property (nonatomic) BOOL hovered;
@end

@implementation DPSidebarPill

- (instancetype)init {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.wantsLayer = YES;
    self.layer.cornerRadius = 10;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.accessibilityLabel = @"Address";
    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont systemFontOfSize:13];
    _label.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_label];
    _linkButton = [DPCopyButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"link" accessibilityDescription:@"Copy Link"]
                                        target:self action:@selector(copyLink:)];
    _linkButton.wantsLayer = YES;
    _linkButton.bordered = NO;
    _linkButton.imagePosition = NSImageOnly;
    _linkButton.focusRingType = NSFocusRingTypeNone;
    _linkButton.contentTintColor = NSColor.secondaryLabelColor;
    _linkButton.toolTip = @"Copy Link";
    _linkButton.accessibilityLabel = @"Copy Link";
    [self addSubview:_linkButton];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (NSView *)hitTest:(NSPoint)point {
    NSView *hit = [super hitTest:point];
    if (hit && (hit == self.linkButton || [hit isDescendantOf:self.linkButton])) return self.linkButton;
    return hit ? self : nil;
}
- (void)mouseDown:(NSEvent *)event { DPEditAddress(self.window); }

- (void)updateTrackingAreas {
    for (NSTrackingArea *area in self.trackingAreas) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil]];
    [super updateTrackingAreas];
}

- (void)mouseEntered:(NSEvent *)event { self.hovered = YES; self.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)event { self.hovered = NO; self.needsDisplay = YES; }

- (BOOL)wantsUpdateLayer { return YES; }

// Here, not when the hover changes: labelColor has to be resolved again when the appearance changes.
- (void)updateLayer {
    self.layer.backgroundColor = [NSColor.labelColor colorWithAlphaComponent:self.hovered ? 0.12 : 0.07].CGColor;
}

- (void)layout {
    [super layout];
    CGFloat height = ceil(self.label.intrinsicContentSize.height);
    CGFloat button = 22;
    CGFloat labelWidth = MAX(0, NSWidth(self.bounds) - 2 * DPPillTextInset - button - 6);
    self.label.frame = NSMakeRect(DPPillTextInset, round((NSHeight(self.bounds) - height) / 2), labelWidth, height);
    self.linkButton.frame = NSMakeRect(NSWidth(self.bounds) - DPPillTextInset - button, round((NSHeight(self.bounds) - button) / 2), button, button);
}

// Dia's toolbar shows "host / page title". The pill wants the domain alone, like Arc: the full address comes back when
// the pill is clicked and Dia's command bar opens with it.
static NSString *DPPillDomain(NSString *address) {
    NSString *text = [address stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSRange title = [text rangeOfString:@" / "];
    if (title.location != NSNotFound) text = [text substringToIndex:title.location];
    NSRange scheme = [text rangeOfString:@"://"];
    if (scheme.location != NSNotFound) text = [text substringFromIndex:NSMaxRange(scheme)];
    NSRange path = [text rangeOfString:@"/"];
    if (path.location != NSNotFound) text = [text substringToIndex:path.location];
    return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}

- (void)refresh {
    NSString *address = DPToolbarAddress(DPToolbarFor(self.window));
    NSString *domain = address.length ? DPPillDomain(address) : @"";
    NSString *shown = address.length ? (domain.length ? domain : address) : @"Search or enter address";
    if (![self.label.stringValue isEqualToString:shown]) self.label.stringValue = shown;
    NSColor *color = address.length ? NSColor.labelColor : NSColor.secondaryLabelColor;
    if (![self.label.textColor isEqual:color]) self.label.textColor = color;
    self.toolTip = address.length ? address : nil;
}

// Copies the page's full address, not the shortened domain the pill shows.
- (void)copyLink:(id)sender {
    NSURL *url = DPSidebarFullURL(self.window);
    if (!url.absoluteString.length) return;
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    [board clearContents];
    [board setString:url.absoluteString forType:NSPasteboardTypeString];
    [board setString:url.absoluteString forType:NSPasteboardTypeURL];
    NSImage *link = self.linkButton.image;
    self.linkButton.image = [NSImage imageWithSystemSymbolName:@"checkmark" accessibilityDescription:nil];
    __weak DPSidebarPill *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        weak.linkButton.image = link;
    });
}

@end

NSView *DPMakeSidebarPill(void) { return [DPSidebarPill new]; }
BOOL DPIsSidebarPill(NSView *view) { return [view isKindOfClass:DPSidebarPill.class]; }
void DPRefreshSidebarPill(NSView *pill) { if (DPIsSidebarPill(pill)) [(DPSidebarPill *)pill refresh]; }
