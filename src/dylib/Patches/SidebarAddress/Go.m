#import "SidebarAddress.h"
#import "Patches/CompactCommandBar/CompactCommandBar.h"

// The pill Dia shows in the sidebar, while it is fully in.
static NSView *DPShownSidebarPill(NSWindow *window) {
    if (!window || DPSidebarAddressProgress() < 1) return nil;
    NSView *pill = DPFindView(window.contentView, ^BOOL(NSView *view) { return DPIsSidebarPill(view); });
    return pill.hiddenOrHasHiddenAncestor ? nil : pill;
}

static BOOL DPIsAddressBar(NSView *popover) {
    return !DPIsFloatingChat(popover) && DPFindView(popover, ^BOOL(NSView *view) { return DPIsKind(view, DPDiaCommandBar); });
}

// The popover Dia's command bar opened in, while the sidebar's pill is showing. The bar itself keeps Dia's own size and
// place, so it looks like the ⌘L bar everywhere else — wide and rounded like the app's own, not squeezed into the pill.
static NSView *DPAnchoredPopover(NSView *view) {
    NSView *popover = view;
    while (popover && !DPIsKind(popover, DPDiaPopover)) popover = popover.superview;
    return popover && DPShownSidebarPill(popover.window) && DPIsAddressBar(popover) ? popover : nil;
}

// In a bar the sidebar's width, Go's label takes the room the address needs; its ↵ alone still says what it does.
static const CGFloat DPIconWidth = 32;
static char DPDiaWidthKey, DPLabelKey;

// Dia gives Go a minimum width that fits its label.
static NSLayoutConstraint *DPMinimumWidth(NSView *go) {
    for (NSLayoutConstraint *constraint in go.constraints)
        if (constraint.firstItem == go && constraint.firstAttribute == NSLayoutAttributeWidth && constraint.relation == NSLayoutRelationGreaterThanOrEqual)
            return constraint;
    return nil;
}

static NSTextField *DPLabel(NSView *go) {
    return (NSTextField *)DPFindView(go, ^BOOL(NSView *view) { return [view isKindOfClass:NSTextField.class] && [(NSTextField *)view stringValue].length; });
}

static void DPShowAsIcon(NSView *go, BOOL icon) {
    NSLayoutConstraint *minimum = DPMinimumWidth(go);
    NSNumber *dia = DPGet(go, &DPDiaWidthKey);
    NSTextField *label = DPGet(go, &DPLabelKey) ?: DPLabel(go);
    if (icon) {
        if (!dia && minimum) DPSet(go, &DPDiaWidthKey, @(minimum.constant));
        DPSet(go, &DPLabelKey, label);
        if (minimum.constant != DPIconWidth) minimum.constant = DPIconWidth;
        if (!label.hidden) label.hidden = YES;
    } else if (dia) {
        minimum.constant = dia.doubleValue;
        label.hidden = NO;
        DPSet(go, &DPDiaWidthKey, nil);
        DPSet(go, &DPLabelKey, nil);
    }
}

static void DPGoButton_layout(NSView *self, SEL _cmd) {
    NSView *bar = self.superview;
    while (bar && !DPIsKind(bar, DPDiaCommandBar)) bar = bar.superview;
    if (bar && self == DPGoButton(DPCommandBarPart(bar, DPDiaCommandBarToolbar))) DPShowAsIcon(self, DPAnchoredPopover(bar) != nil);
    DPCallOriginal(DPGoButton_layout, self);
}

void DPInstallSidebarGo(void) {
    DPHook(DPDiaCommandBarButton, @selector(layout), (IMP)DPGoButton_layout);
}
