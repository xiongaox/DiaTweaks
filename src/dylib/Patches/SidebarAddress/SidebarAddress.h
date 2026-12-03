#import "StdPatch/StdPatch.h"

extern DPPatch DPSidebarAddress, DPHideToolbar;

// How far the address has moved into the sidebar, 0 to 1. It needs the toolbar hidden, or the address would show twice.
CGFloat DPSidebarAddressProgress(void);

// Dia's own toolbar keeps running while hidden, so the sidebar shows what it shows and presses what it has.
NSView *DPToolbarFor(NSWindow *window);
NSString *DPToolbarAddress(NSView *toolbar);
void DPEditAddress(NSWindow *window);

// The active tab's page, and its full address, read from Dia's own model (not the toolbar's shortened text).
id DPSidebarActivePage(NSWindow *window);
NSURL *DPSidebarFullURL(NSWindow *window);

void DPInstallSidebarGo(void);

NSView *DPMakeSidebarPill(void);
BOOL DPIsSidebarPill(NSView *view);
void DPRefreshSidebarPill(NSView *pill);

NSView *DPMakeSidebarNavigation(void);
BOOL DPIsSidebarNavigation(NSView *view);
NSSize DPSidebarNavigationSize(void);
void DPRefreshSidebarNavigation(NSView *navigation);
