#import <Foundation/Foundation.h>

// Install-time WebUI translation. Dia's chat panel, new-tab postcard, morning brief, tool tour and the like are
// static HTML/JS inside Contents/Resources, so they can't be reached by a runtime hook — they must be edited in
// the cloned app before it is signed. Returns nil on success, or a "kept ..." note (a warning, install continues).
NSString *DPPrepareChinese(NSString *app, NSString *home, NSArray<NSString *> *identity);
