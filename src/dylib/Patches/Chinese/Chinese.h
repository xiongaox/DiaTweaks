#import "StdPatch/StdPatch.h"

extern DPPatch DPChinese;

// YES while the Chinese Localization switch is on. Every translation path reads this and passes the
// original through when it is off, so the patch can be toggled without installing or removing hooks.
extern BOOL DPChineseTranslate;

// The dictionary and the menu-key whitelist embedded from dia-zh-patch's zh-Hans.strings / menu-keys.txt.
NSDictionary<NSString *, NSString *> *DPChineseCatalog(void);
NSSet<NSString *> *DPChineseMenuKeys(void);

// DiaTweaks' own settings text (patch titles, descriptions, sections, buttons), embedded separately because it
// does not go through Dia's localization. DPZh maps an English string to Chinese while the switch is on, and
// returns the input unchanged when the switch is off or there is no translation.
NSDictionary<NSString *, NSString *> *DPChineseTweaksCatalog(void);
NSString *DPZh(NSString *text);

// Install the runtime hooks once at launch (both ignore the switch themselves; they check DPChineseTranslate).
void DPChineseInstallMenus(void);
void DPChineseInstallBundleHook(void);
