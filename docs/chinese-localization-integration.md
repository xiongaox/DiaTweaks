# 把 dia-zh-patch 的中文汉化并进 DiaTweaks —— 技术方案

> 目标：在 **DiaTweaks** 里以“一个开关”的形式提供 dia-zh-patch 的简体中文界面，跟随 Dia 与 DiaTweaks 的更新自动生效，且不与 Dia 官方签名/更新机制打架。
>
> 文档基于本机实测的 Dia `1.59.0 (91664)`、DiaTweaks `0edb086`、dia-zh-patch `v0.2.0-rc.1`。所有路径都相对两个仓库根目录。

---

## 0. 结论先行

推荐做**两条通道**，分阶段落地：

| 阶段 | 内容 | 是否改 DiaTweaks 核心 | 风险 |
|---|---|---|---|
| **P1（MVP）** | 原生菜单 + 原生字符串（运行时 hook） | 否，可先做成 **Local Tweak** | 低 |
| **P2** | 并入 `src/dylib/Patches/Chinese/` 成为内置开关 | 是（只加补丁目录 + 文档） | 低 |
| **P3** | WebUI 静态文案（`web-chat-resources` 等，安装期改文件） | 是（加 `diapatch` 预处理 + 资源包） | 中 |
| **P4** | Chromium 界面（`locale.pak` 替换） | 是（需要重写签名流程） | 高 |

**最重要的技术判断：**

1. **不要再用 dia-zh-patch 的 `DYLD_INSERT_LIBRARIES` + ad-hoc 签名那一套**。DiaTweaks 用 `LC_LOAD_WEAK_DYLIB` 把 `DiaPatches.dylib` 直接链进 Dia 主程序，并用本地证书 `DiaPatches Local Signing` 重签。两套补丁器同时存在会互相破坏签名/注入，**必须先 `dia-zh-patch restore` 恢复官方 Dia** 再装 DiaTweaks。
2. 汉化里 **菜单标题必须运行时 hook**（Dia 的菜单是动态生成/子类覆写的，静态资源改不到）；**原生字符串最省事是 hook `NSBundle` 本地化查找**（不用写文件、不怕校验）；**WebUI 静态文案只能在安装期改文件**；**Chromium `locale.pak` 在 `ArcCore.framework` 内，属于嵌套代码资源，必须深度重签才能动**——这是唯一真正麻烦的部分，可以最后做。

---

## 1. 两套系统各自怎么工作

### 1.1 dia-zh-patch（现有中文补丁）

| 层 | 机制 | 位置 |
|---|---|---|
| Chromium UI | 把 `zh_CN.lproj/locale.pak` 覆盖到 `en.lproj/locale.pak` | `dia-zh.command install_chromium_locale` |
| 原生字符串 | 向主 `Contents/Resources` 与 64 个 `*.bundle` 注入 `Localizable.strings` | `install_localizations` |
| 原生菜单 | `DiaZhMenu.dylib` 注入（`LSEnvironment.DYLD_INSERT_LIBRARIES`），`class_replaceMethod` 钩 `NSMenuItem` 的 `title/attributedTitle` 等 | `native/DiaZhMenu.m` |
| WebUI | 按清单对 `Contents/Resources` 下 JS/HTML 做精确字符串替换 | `scripts/patch-webui.jxa`、`manifests/*` |
| 签名 | ad-hoc 全量重签（内部 Mach-O → 嵌套 Bundle → Framework → App），剥离 Team ID/APS/钥匙串等，保留 Renderer/GPU 的 JIT | `scripts/sign-app.zsh` |

### 1.2 DiaTweaks

- 安装器 `diapatch` 保留一份官方 Dia 到 `~/Library/Application Support/DiaPatches/pristine/Dia.app`；
- 每次给 Dia 打补丁时：**从 pristine 克隆** → 给主可执行文件加 `LC_LOAD_WEAK_DYLIB` 指向 `~/Library/Application Support/DiaPatches/DiaPatches.dylib` → 跑若干安装期预处理 → `codesign` 重签 → 原子换入 `Dia.app`（`src/diapatch/main.m:493-503` `build()`）；
- 运行时 `DiaPatches.dylib` 在 constructor 里加载补丁表，所有 tweak 都是 `DP_PATCH` 注册的运行时 hook（`src/dylib/StdPatch/StdPatch.h`）；
- Dia 官方更新后，`diapatch` 会把新的官方包收进 pristine 并重新 build，所以**安装期预处理每次更新都会重跑**（这对我们非常有利，见 §6）。

关键代码位置：

```
src/diapatch/main.m
  493  build(source)            // 克隆/加 load command/预处理/签名/换入
  453  sign(app)                // 只签主 app，不 deep 重签嵌套代码
  501  ... DPPPrepareIcons(...) && DPPPrepareBriefLanguage(...) && sign(work)
src/dylib/StdPatch/StdPatch.h  // DP_PATCH / DPHook / DPFindViews 等全部 API
src/dylib/StdPatch/Patch.m:213 // getsectiondata 读取补丁表
src/dylib/Local/Build.m:30     // 读取 __TEXT,__dp_headers 的做法（我们照抄）
install.sh:167-183             // 安装哪些文件到 Application Support
scripts/package                // Release ZIP 里放哪些文件
```

---

## 2. 目标与验收标准

**目标功能（对应 Dia→Settings→Patches 里一个开关 `Chinese Localization`）：**

1. 菜单栏、右键菜单、应用菜单为简体中文，且**不翻译**书签、历史、窗口名、网页标题等用户内容；
2. 原生界面（设置窗口、欢迎页、对话框等经 `NSLocalizedString` 的文案）为中文；
3. （P3）WebUI 静态文案（聊天面板按钮、欢迎明信片、晨间简报、工具导览等）为中文；
4. （P4）Chromium 部分（扩展页、PDF、DevTools 等）为中文；
5. 跟随 Dia 更新自动重新生效；关掉开关能干净恢复英文；不破坏登录、同步、扩展、摄像头/麦克风、JIT 渲染。

**验收（每步都要做）：**

- `make && ./install.sh` 后 `Dia → Settings → Patches` 出现开关；
- 菜单栏：`文件 / 编辑 / 显示 / 标签页 / 书签 / 历史记录 / 扩展程序 / 窗口 / 帮助`；
- 书签标题、窗口名、网页标题保持原样；
- `⌘,` 设置各面板中文；普通网页/AI 实时回答不翻译；
- 关开关 → 全英文；开 → 中文；反复切换不崩；
- `codesign --verify --deep --strict /Applications/Dia.app` 通过；
- Dia 更新一次后仍自动中文（跑一遍 `diapatch update-dia` 或等效流程）。

---

## 3. 总体架构

```
                    ┌──────────────────────────────┐
Dia 官方包(pristine) │  diapatch build()            │
        ──────────▶ │  1. clone 官方包             │
                    │  2. 注入 DiaPatches.dylib    │
                    │  3. DPPrepareChinese(...)    │  ← 安装期：改静态资源
                    │  4. 重新签名                 │
                    │  5. 换入 Dia.app             │
                    └──────────────────────────────┘
                                   │ 启动
                                   ▼
                    ┌──────────────────────────────┐
                    │  DiaPatches.dylib             │
                    │  Patches/Chinese/            │  ← 运行时：菜单 + NSBundle
                    │   · 菜单标题 hook            │
                    │   · NSBundle 本地化 hook     │
                    └──────────────────────────────┘
```

- **运行时**负责所有动态/原生内容（菜单、`NSLocalizedString`）；
- **安装期**负责只能靠文件替换的内容（WebUI 文本、Chromium pak）。

**词源唯一**：全部来自 dia-zh-patch 的 `translations/zh-Hans.strings`（608 条）与 `translations/menu-keys.txt`（195 条菜单白名单）。不要在 DiaTweaks 里再维护第二份译文。

---

## 4. 数据与打包

### 4.1 嵌入而不是散放（推荐）

为了不改 `install.sh`、`scripts/package`、`tweaksTargets` 的文件清单，把词表**编译进二进制**：

- 新增 `scripts/build-chinese-strings`：读 `translations/zh-Hans.strings` + `menu-keys.txt`，生成
  - `build/zh-hans.plist`（binary plist，key→value）
  - `build/zh-menu-keys.txt`
- Makefile 给 **`build/diapatch` 和 `build/DiaPatches.dylib` 都加**：

```make
CHINESE_SECTIONS := -Wl,-sectcreate,__TEXT,__zh_hans,$(ZH_PLIST) \
                    -Wl,-sectcreate,__TEXT,__zh_menu,$(ZH_MENU)
```

- 运行时/安装期都用 `getsectiondata` 读取（dylib 里用 `&__dso_handle`，见 `src/dylib/Local/Build.m:30`；`diapatch` 可执行文件用 `&_mh_execute_header`）：

```objc
const uint8_t *bytes = getsectiondata(&__dso_handle, "__TEXT", "__zh_hans", &size);
NSDictionary *catalog = [NSPropertyListSerialization propertyListWithData:
    [NSData dataWithBytes:bytes length:size] ...];
```

> 备选：放 `assets/chinese/` 并在 `install.sh` / `scripts/package` / `tweaksTargets()` 里登记。缺点是所有旧安装都要因为“缺新文件”而触发一次更新，且要多改三处清单。**优先用 section 嵌入。**

### 4.2 词表维护

- 直接以 `dia-zh-patch/translations/zh-Hans.strings` 为源（MIT，保留版权声明）。
- WebUI 不需要预生成 per-build 清单：在安装期**现场推导**（见 §5.3），逻辑移植 `dia-zh-patch/scripts/derive-webui-manifest.mjs` 的规则：只从词表取、只匹配 4 种引号形态、跳过 `.map`/`agents`/`prompts`/`spec`/`min.js`/credits/license、逐文件精确计数、写后校验。
- 这样 Dia 升级后词表里仍存在的串会自动命中，不需要为每个 Build 手工出清单。

---

## 5. 详细改动

### 5.1 运行时补丁：`src/dylib/Patches/Chinese/`

新建目录（建议拆 2-3 个文件，单文件 ≤100 行规则可放宽到目录总量）：

```
src/dylib/Patches/Chinese/
  Chinese.m          // DP_PATCH 注册 + 读取 section + 调用安装
  ChineseMenus.m     // 移植 native/DiaZhMenu.m 的菜单 hook
  ChineseStrings.m   // NSBundle 本地化 hook
  Chinese.h
```

`Chinese.m` 骨架：

```objc
#import "StdPatch/StdPatch.h"
#import "Chinese.h"

DPPatch DPChinese;

DP_PATCH(DPChinese) {
    .key = @"chineseLocalization",
    .defaultOn = YES,
    .order = 300,
    .title = @"Chinese Localization",
    .detail = @"Translate Dia's menus and native interface into Simplified Chinese.",
    .symbol = @"character.book.closed",
    .tint = @"systemRedColor",
    .section = @"Localization",
    .installLate = YES,           // 在其它 hook 之后安装，避免被菜单 hook 覆盖
    .install = DPChineseInstall,  // 启动时安装 hook（不论开关）
    .apply = DPChineseApply,      // 开关切换时刷新/还原
    .verify = DPChineseVerify,    // 用 DPFindViews 检查菜单标题
};
```

`DPChineseInstall()`：

1. 用 `getsectiondata` 读 `__zh_hans`/`__zh_menu`（失败则在 Settings 行显示错误，不崩）；
2. 调用 `DiaZhInstallMenuTranslator()`（移植版）；
3. 调用 `DPChineseInstallBundleHook()`。

### 5.2 菜单 hook：移植 `native/DiaZhMenu.m`

**不要重写**，它已经处理了最难的部分：菜单子类方法、重入、动态文案识别、用户内容保护（`DiaZhProtectedMenuKeys`、书签/历史/窗口名/网页标题白名单）。

移植改动只有两处：

1. `DiaZhResourcePath()` 不再读 `DiaZhPatch/zh-Hans.strings` 文件，而是返回 §4.1 的 section 数据解析结果；
2. `DiaZhInstallMenuTranslator()` 暴露为 C 函数供 `Chinese.m` 调用；内部 `class_replaceMethod` 逻辑保持不变。

注意：

- 必须保留“每个实际菜单项类单独挂钩”的做法（`DiaZhInstallTitleHooksForClass(item.class)`），因为 Dia 大量使用 `NSMenuItem` 子类覆写 `title`；
- 补丁关闭时（`DPChinese.on == NO`）翻译函数要直接透传原值；`.apply` 里只需切换一个全局 `BOOL`，避免反复装卸 hook；
- 与 DiaTweaks 自带菜单 hook（如 `TurnOffAI` 的 `setHidden`、`DPAddMenuItem`）不冲突：我们只改 `title/attributedTitle`，不改 `hidden`。

### 5.3 原生字符串：hook `NSBundle` 本地化查找（推荐）

```objc
static NSString *(*orig_lookup)(NSBundle *, SEL, NSString *, NSString *, NSString *);

static NSString *hook_lookup(NSBundle *bundle, SEL _cmd, NSString *key, NSString *value, NSString *table) {
    if (DPChinese.on && [self DPIsDiaBundle:bundle]) {
        NSString *t = DPCatalog()[key];
        if (t.length) return t;
    }
    return orig_lookup(bundle, _cmd, key, value, table);
}

void DPChineseInstallBundleHook(void) {
    Method m = class_getInstanceMethod(NSBundle.class,
        @selector(localizedStringForKey:value:table:));
    orig_lookup = (void *)method_getImplementation(m);
    class_replaceMethod(NSBundle.class, @selector(localizedStringForKey:value:table:),
                        (IMP)hook_lookup, method_getTypeEncoding(m));
}
```

要点：

- **仅对 Dia 自己的 bundle 生效**：`bundle.bundlePath` 以 `/Applications/Dia.app/`（或 `DPHostFolder` 下）开头，避免影响 Sparkle 等第三方；
- 只匹配词表里精确存在的 key，不会碰书签/网页标题等动态内容；
- 这是**运行时**方案，不需要往 64 个 `.bundle` 写 `Localizable.strings`，因此**不会破坏这些 bundle 的 `_CodeSignature`**，也不用给它们重签——这是比 dia-zh-patch 更省事的地方；
- 个别 SwiftUI 文案如果绕过 `NSBundle`（极少），P3 再用文件注入兜底。

> 备选（P3 兜底）：像 dia-zh-patch 一样往 `Contents/Resources/{en,zh-Hans}.lproj` 和每个 `*.bundle` 注入 `Localizable.strings`。可行，但每改一个 `.bundle` 都要 `codesign --force --sign <identity> <bundle>` 修复封条，且升级后要重做；优先级低于 NSBundle hook。

### 5.4 安装期预处理：`src/diapatch/ChineseLocalization.{h,m}`

仿照 `AppIcon` / `BriefLanguage`：

```objc
// ChineseLocalization.h
NSString *DPPrepareChinese(NSString *app, NSString *home);
```

在 `src/diapatch/main.m` 的 `build()` 第 501 行插入（`sign(work)` 之前）：

```objc
&& noteIcon(DPPrepareIcons(work, gApp, gHome))
&& noteIcon(DPPrepareBriefLanguage(work, gHome))
&& noteIcon(DPPrepareChinese(work, gHome))      // 新增
&& sign(work)
```

`DPPrepareChinese(app, home)`（读 `DPTweakOn(home, @"chineseLocalization")` 决定是否执行）做三件事：

1. **（P3）WebUI 文案替换**
   - 遍历 `Contents/Resources` 下的 WebUI 根（`web-chat-resources` + 含 `.js/.html` 的 `BoostBrowser_*Bundle.bundle` 等），按 §4.2 规则逐文件替换；
   - 写文件用「临时文件 + rename」的原子方式（参考 `dia-zh-patch/scripts/patch-webui.jxa` 的 `writeUtf8Atomic`）；
   - 对**被修改过的 `*.bundle`** 逐个 `codesign --force --sign <identity> <bundle>`（这些是纯资源 bundle，没有 Mach-O，不需要 `--deep`/entitlements）。
2. **（P4）Chromium locale**：`cp zh_CN.lproj/locale.pak → en.lproj/locale.pak`，但注意它在 `ArcCore.framework` 里，见 §6。
3. 返回 `nil` 表示成功；失败返回以 `kept ` 开头的英文说明（与 `BriefLanguage`/`noteIcon` 的 `hasPrefix:@"kept "` 约定一致，会被打印成警告而不是中断安装）。

### 5.5 Settings / 文档 / CI

- `.section = @"Localization"`（`DPFolders` 不需要改；`section` 是自由字符串）；
- `.detail` 控制在 280 字符内，避免直引号（`scripts/check-patches` 会拦）；
- 必须同步：
  - 在 `.github/ISSUE_TEMPLATE/bug.yml` 的 “Which patch?” 下拉里加 `Chinese Localization`，否则 `scripts/check-patches` 失败；
  - 按仓库规矩，每个 tweak 需要 wiki 页面 + 预览视频（由维护者录），合并前 CI 会检查 `scripts/check-tweak-docs`。
- 若要按 dia-zh-patch 那样提供“覆盖范围/版本”提示，可在 Settings 的 `verify` 里返回例如“已翻译菜单与原生界面；WebUI 未翻译”。

---

## 6. 签名：哪些改动安全，哪些必须升级签名

当前 `diapatch` 的 `sign(app)`（`main.m:453`）只对 **App 主包** 执行：

```
codesign --force --timestamp=none --sign <local cert> \
         --entitlements <只含 audio/camera/location> Dia.app
```

且它**不 deep 重签嵌套代码**。这意味着：

| 我们要改的位置 | 是否安全 | 说明 |
|---|---|---|
| `Contents/Resources/web-chat-resources/**`（普通目录） | ✅ 安全 | 改完由 `sign(app)` 重新封存 app 资源 |
| `Contents/Resources/*.bundle/Contents/Resources/**` | ⚠️ 需补签该 bundle | 纯资源 bundle，`codesign --force --sign <identity>` 即可，无 Mach-O |
| `Contents/Resources/{en,zh-Hans}.lproj/Localizable.strings`（新建） | ✅ 安全 | 新增文件，`sign(app)` 封存 |
| `Contents/Frameworks/ArcCore.framework/.../locale.pak` | ❌ 不安全 | framework 有独立签名，改资源会让 `ArcCore` 签名失效，可能加载失败/`--deep --strict` 失败 |
| 主可执行文件（DiaTweaks 已加 load command） | ✅ 已处理 | `sign(app)` 覆盖 |

**Chromium locale（P4）必须做的额外工作**：把 `sign-app.zsh` 的整套流程移植进 `diapatch`（或做成一个随包签署助手）：

1. 扫描全部 Mach-O（`Contents` 下）；
2. 对每个目标 `codesign -d --entitlements :-` 取原 entitlements，剥离 `com.apple.application-identifier / team-identifier / aps-environment / keychain-access-groups / associated-domains`，保留 Renderer/GPU 的 `com.apple.security.cs.allow-jit`，补 `disable-library-validation`；
3. 内部 Mach-O → 嵌套 Bundle → Framework → App 的顺序重签；
4. 最后 `codesign --verify --deep --strict`。

> **不能用 `codesign --deep` 偷懒**：`--deep` 会用主程序 entitlements 覆盖 helper，容易丢掉 Renderer/GPU 的 JIT，导致网页渲染崩溃。必须按上面的“逐目标保留/净化 entitlements”来做（dia-zh-patch 的 `sign-app.zsh` 已经写好并实测过）。

**entitlements 副作用**（和 DiaTweaks 现状一致）：本地签名后 APNs 推送、Apple Passwords/Passkey、keychain 组等能力会失效；DiaTweaks 本身已有 `Allow iCloud Passkeys` 之类补救 tweak。不要承诺“打补丁后一切如常”。

---

## 7. 更新生命周期

```
Dia 官方更新
   │  diapatch 发现新版本
   ▼
gPristine ← 新官方包（verifyOfficial 通过才收）
   │
   ▼
build(gPristine)  ← 每次都重跑 DPPrepareChinese
   │  · 词表不变、Dia 资源结构变 → 现场推导的 WebUI 规则自动适配
   │  · 若新版本删改了某些串 → 匹配不到就跳过，不报错
   ▼
重签 → 换入 Dia.app
```

- **不需要**为每个 Dia Build 生成并提交 manifest/哈希（比 dia-zh-patch 维护成本低）；
- 若某次 Dia 改动导致 hook 的类名/Swift 符号变化（菜单 hook 用的是 `NSMenuItem` 基类 + 实际子类，稳定；NSBundle 稳定），只有 P4 的 `ArcCore` 结构需要重新验证；
- DiaTweaks 自身更新：补丁在 `DiaPatches.dylib` 内，跟随 release；Local Tweak 会按 `DP_LOCAL_ABI` 重新编译；
- 给补丁加 `.relaunch = YES` 如果实现上必须重启才彻底生效（例如 P4 改了 `locale.pak`）。运行时菜单不需要。

---

## 8. 测试计划

1. **静态**：`make && make check`（`scripts/check-patches`、`check-tweak-docs`、单元测试）；
2. **副本安装**：

```sh
cp -R /Applications/Dia.app /tmp/DiaTest.app
DIAPATCH_APP=/tmp/DiaTest.app \
DIAPATCH_HOME=/tmp/dp-home DIAPATCH_CACHE=/tmp/dp-cache \
DIATWEAKS_DOMAIN=com.diapatches.test DIAPATCH_NO_RELAUNCH=1 \
./install.sh -y
```

3. **运行时**：打开副本，`diatweaks list` 里 `chineseLocalization` 为 on；验证 §2 的验收项；`DIAPATCH_TEST` 跑 `make test`（`DPRunTests` 会验证每个 patch 的 `verify`）；
4. **签名**：`codesign --verify --deep --strict`；`spctl --assess`；
5. **回归**：关开关 / `diatweaks pause` / Safe Mode 三态下 Dia 都能启动；
6. **版本矩阵**：至少 Dia `1.59.0 (91664)`；再做一次模拟更新（`diapatch update-dia` 或改 pristine）确认自动重新汉化。

---

## 9. 风险与替代方案

| 风险 | 说明 / 对策 |
|---|---|
| **与 dia-zh-patch 冲突** | 两者都改签名/注入。用 DiaTweaks 前先 `dia-zh-patch restore` 恢复官方 Dia。不要同时装。 |
| **本地证书信任** | DiaTweaks 用 `DiaPatches Local Signing`；首次会弹钥匙串/屏幕录制授权。这是既有行为。 |
| **SwiftUI 字符串覆盖不全** | NSBundle hook 覆盖绝大多数；个别 verbatim 文案（如 `Profiles`/`Advanced`）不查表，需单独 hook 视图或用文件注入，按实际截图补。 |
| **WebUI 匹配规则过宽** | 严格照 derive 的 4 种引号形态 + 文件白名单，绝不全局替换；逐文件计数校验；补丁后残留源串则失败。 |
| **Chromium pak 重签复杂** | 放 P4；先不做也不影响主要可见界面（Dia 主 UI 是原生）。 |
| **上游维护** | dia-zh-patch 是 MIT，可复用并署名；DiaTweaks 仓库未附 LICENSE（需向维护者确认再分发条款）。 |
| **DiaTweaks CI 严格** | 新 tweak 需要 wiki 页 + 预览 + bug.yml 选项，否则 `make check`/CI 失败；本地试做可先走 Local Tweak。 |

**替代路线（更轻）**：先做成 **Local Tweak**（`~/Library/Application Support/DiaPatches/local/Chinese/`，含 `Chinese.m` + `ChineseMenus.m` + `Chinese.h` + `zh_strings.h`），零核心改动即可验证菜单/原生字符串效果；稳定后再提 PR 升为内置补丁并加装 P3/P4。缺点：Local Tweak 不能做安装期文件替换，所以 P3/P4 最终仍需内置。

---

## 10. 工作量估算

| 阶段 | 工作 | 估时（熟悉代码后） |
|---|---|---|
| P1 Local Tweak | 移植菜单 hook + NSBundle hook + 词表嵌入 + 自测 | 1–2 天 |
| P2 内置补丁 | 移入 `Patches/Chinese/`、注册、bug.yml、wiki 页、`make check/test` | 0.5–1 天 |
| P3 WebUI | 安装期推导/替换 + resource bundle 补签 + 测试 | 2–3 天 |
| P4 Chromium | 移植深度签名 + ArcCore 验证 + 回归矩阵 | 3–5 天 |

---

## 11. 动手清单（Checklist）

- [ ] `dia-zh-patch restore` 恢复官方 Dia（当前机器已是 ad-hoc 补丁版，必须先恢复）
- [ ] 安装并确认 DiaTweaks 基线可跑（`diatweaks status`）
- [ ] 从 `dia-zh-patch` 复制 `translations/zh-Hans.strings`、`menu-keys.txt`，加生成脚本与 Makefile section
- [ ] 建 `src/dylib/Patches/Chinese/`：菜单 hook（移植 `DiaZhMenu.m`）+ NSBundle hook
- [ ] 在副本 Dia 上试 P1，逐项验收菜单/设置中文、用户内容不翻译
- [ ] 升为内置补丁：`bug.yml` 选项、wiki 页、`make check && make test`
- [ ] P3：实现 `DPPrepareChinese`，插入 `main.m build()`，补 bundle 重签与测试
- [ ] P4：移植 `sign-app.zsh` 深度签名，替换 `locale.pak`，跑签名/启动矩阵
- [ ] 更新 README/文档，向上游 DiaTweaks 提 PR（附 before/after 截图/录屏与测试记录）

---

## 附录 A：直接可复用的文件

| 来源（dia-zh-patch） | 用途 |
|---|---|
| `native/DiaZhMenu.m`（725 行） | 菜单标题翻译 hook，含重入/用户内容保护，直接移植 |
| `translations/zh-Hans.strings`（608 条） | 唯一词表 |
| `translations/menu-keys.txt`（195 条） | 菜单白名单 |
| `scripts/derive-webui-manifest.mjs` | WebUI 规则推导算法（P3 移植成 ObjC/JXA） |
| `scripts/patch-webui.jxa` | 精确替换/原子写/计数校验（P3） |
| `scripts/sign-app.zsh` | 全量重签 + entitlements 净化（P4 移植） |

## 附录 B：DiaTweaks 关键 API 速查

```objc
DP_PATCH(name) { .key, .defaultOn, .order, .title, .detail, .symbol, .tint,
                 .section, .group, .classes, .requires, .disabledBy, .coveredBy,
                 .relaunch, .installLate, .settings, .hides, .install, .apply,
                 .relayout, .verify, .animating, .ready, .choice, .choices,
                 .rows, .shortcut, .sharesShortcutWith, .defaultShortcut };

DPHook(const char *className, SEL, IMP replacement);
DPCallOriginal(hookName, self, ...);
DPFindView(NSView *root, BOOL (^)(NSView *));
DPFindViews(const char *className);
DPIsKind(id, const char *className);
DPGet/DPSet 关联对象;
DPOnLaunch(^{ ... });   // UI 起来后再操作菜单/视图
DPAppSupport(@"DiaPatches")  // ~/Library/Application Support/DiaPatches
```

> 注意：`DP_PATCH` 里 `.install` 在启动时**无论开关都执行**（用于装 hook），`.apply` 才在开关切换时跑；翻译的开关判断放在 hook 内部，别在 `.install` 里条件安装。
