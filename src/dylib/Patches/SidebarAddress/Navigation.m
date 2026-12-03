#import "SidebarAddress.h"
#import "Commands/GroupTabs/GroupTabs.h"
#import "Patches/LittleDia/LittleDia.h"
#import <objc/message.h>

static const CGFloat DPNavigationButton = 28, DPNavigationGap = 2;
static NSString *const DPNavigationSymbols[] = {@"chevron.left", @"chevron.right", @"arrow.clockwise"};
static NSString *const DPNavigationLabels[] = {@"Back", @"Forward", @"Reload"};

// The page in the window's active tab. Newer Dia builds don't expose the toolbar's buttons by an accessibility label
// ("Go back" is gone), so instead of mirroring the toolbar we drive the page's own navigation controller, which is what
// the toolbar's buttons call anyway. This keeps the sidebar buttons in step with the real history and reload state.
id DPSidebarActivePage(NSWindow *window) {
    id browser = DPBrowserOfWindow(window);
    if (!browser) return nil;
    long long active = DPActiveSession(browser);
    id first = nil;
    for (id contents in DPTrackedContents(browser)) {
        if (![contents respondsToSelector:@selector(url)] || ![contents respondsToSelector:@selector(navigationController)]) continue;
        if (!first) first = contents;
        if (active > 0 && DPSessionOf(contents) == active) return contents;
    }
    return active > 0 ? nil : first;
}

NSURL *DPSidebarFullURL(NSWindow *window) {
    id page = DPSidebarActivePage(window);
    id url = page ? DPMsg(page, @selector(url)) : nil;
    return [url isKindOfClass:NSURL.class] ? url : nil;
}

static void DPSidebarNavigate(NSWindow *window, SEL action) {
    id page = DPSidebarActivePage(window);
    id nav = page && [page respondsToSelector:@selector(navigationController)] ? DPMsg(page, @selector(navigationController)) : nil;
    if ([nav respondsToSelector:action]) ((void (*)(id, SEL))objc_msgSend)(nav, action);
}

@interface DPSidebarNavigation : NSView
@property (nonatomic) NSArray<NSButton *> *buttons;
@end

@implementation DPSidebarNavigation

- (instancetype)init {
    if (!(self = [super initWithFrame:(NSRect){NSZeroPoint, DPSidebarNavigationSize()}])) return nil;
    NSMutableArray<NSButton *> *buttons = [NSMutableArray new];
    __weak DPSidebarNavigation *weak = self;
    SEL actions[] = {@selector(goBack), @selector(goForward), @selector(reload)};
    for (NSUInteger i = 0; i < 3; i++) {
        SEL action = actions[i];
        NSButton *button = DPMakeBarButton(DPNavigationSymbols[i], DPNavigationLabels[i], nil, ^{
            DPSidebarNavigate(weak.window, action);
        });
        button.frame = NSMakeRect(i * (DPNavigationButton + DPNavigationGap), 0, DPNavigationButton, DPNavigationButton);
        [self addSubview:button];
        [buttons addObject:button];
    }
    _buttons = buttons;
    return self;
}

- (void)refresh {
    id page = DPSidebarActivePage(self.window);
    BOOL back = page && DPMsgBool(page, @selector(canGoBack));
    BOOL forward = page && DPMsgBool(page, @selector(canGoForward));
    self.buttons[0].enabled = back;
    self.buttons[1].enabled = forward;
    self.buttons[2].enabled = page != nil;
}

@end

NSView *DPMakeSidebarNavigation(void) { return [DPSidebarNavigation new]; }
BOOL DPIsSidebarNavigation(NSView *view) { return [view isKindOfClass:DPSidebarNavigation.class]; }
NSSize DPSidebarNavigationSize(void) { return NSMakeSize(3 * DPNavigationButton + 2 * DPNavigationGap, DPNavigationButton); }
void DPRefreshSidebarNavigation(NSView *navigation) { if (DPIsSidebarNavigation(navigation)) [(DPSidebarNavigation *)navigation refresh]; }
