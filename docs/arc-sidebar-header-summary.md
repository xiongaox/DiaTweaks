# Dia 仿 Arc 侧栏头部 —— 需求与实现难点总结

> 项目：DiaTweaks（对 Dia 浏览器做运行时 dylib 注入 / Objective‑C 钩子的补丁集）
> 目标版本：Dia 1.59.0 (91664)
> 备份目录：`~/Downloads/00code/DiaTweaks-backup-20261203T123112/`
> 状态：**已改造为采用上游 PR #485 `SidebarAddress`**（见文末「第二次实现」）；先前手搓的 `ArcSidebarHeader` 已删除

---

## 1. 需求

### 1.1 原始诉求
> “dia 能否像 arc 这样的侧栏头部？在侧栏菜单新增选项开关，先评估。”

即：
1. 让 Dia 的**竖排侧栏头部**长得像 Arc 的侧栏头部；
2. 在设置/侧栏菜单里**新增一个开关**来控制它；
3. 先做**可行性评估**。

### 1.2 需求演进
- 评估后列出多个方案，用户选择 **方案 D：连地址栏也一起搬进侧栏头部**。
- 对地址栏实现方式，用户选择 **“镜像地址栏”（稳定方案）**，而非物理重父原生视图。
- 实测后又提了两条硬性修正：
  - **高度不对**：地址栏那一行太挤/太薄，需要像 Arc 那样有正常的高度与留白；
  - **网址不对**：应显示干净的域名（如 `bilibili.com`），而不是完整的 `https://www.bilibili.co..._id_from=333.337.0.0`。

### 1.3 功能验收（目标形态）
参考 Arc（用户提供的截图）：
- 侧栏头部第一行：窗口红绿灯 + 空间名 + **返回 / 前进 / 刷新**；
- 第二行：一个**圆角地址栏**，显示当前域名；
- 下面才是固定标签页网格；
- 设置 → “Sidebar & Tab Bar” 分区有对应开关，**默认关闭**；
- 代码可编译、可卸载/还原。

---

## 2. Dia 现状与设计差异（为什么难）

| 位置 | Arc | Dia 1.59 |
|---|---|---|
| 导航（返回/前进/刷新） | 在**侧栏头部** | 在内容区顶部工具栏 `NavigationBarView` |
| 地址栏 | 在侧栏（圆角框） | 内容区工具栏里的 `NavigationBar.AssistantBarView`（**每个标签页一份**） |
| 侧栏头部 | 红绿灯 + 侧栏开关 + 导航 | `TabSidebar.SidebarHeaderView`：一行 `NSStackView`，装 **窗口红绿灯 + 侧栏开关 + 资料名** |
| 侧栏布局 | —— | 竖排侧栏（`SidebarContainerViewController`），头部高度基本只容纳一行 |

关键结论：**Dia 的侧栏头部只差“返回/前进/刷新”这一排**就能很像 Arc；但“地址栏也搬进侧栏”是跨层级的大改——地址栏是每个标签页各自持有、被 SwiftUI/约束管理的视图，不是简单的顶部栏。

---

## 3. 实现方案（已实现，后被还原）

新增补丁文件：`src/dylib/Patches/ArcSidebarHeader/ArcSidebarHeader.m`（约 300 行），一个开关同时管两部分：

### 3.1 侧栏头部导航按钮
- 在 `SidebarHeaderView` 尾部加自绘 `NSStackView`，放**返回 / 前进 / 刷新**（复用 LittleDia 的 `DPMakeBarButton`）。
- 导航走当前活动页的 `navigationController`：`goBack / goForward / reload`（与 Little Dia 同一条路径）。
- 按钮可用态跟随 `canGoBack / canGoForward` 每秒刷新。

### 3.2 镜像地址栏
- 头部里自绘一个 `NSTextField`（圆角、可编辑）：
  - 非编辑态显示**域名**（`bilibili.com`，去掉 `www.`）；
  - 聚焦时显示完整 URL，回车用 `DPAddressURL ?: DPLittleDiaSearchURL` 解析后 `load:initiatorOrigin:` 跳转；
  - 每秒随活动页 URL 刷新。
- 开启时隐藏 Dia 原生工具栏地址栏（`AssistantBarView`），关闭时还原。

### 3.3 头部“长高”
- 仿 `CompactSidebarHeader` 的思路，钩 `SidebarHeaderView setFrame:` 把头部高度 `+14pt`，并钩侧栏子视图 `setFrame:` 把下方标签列表整体下移、高度相应减少，给地址栏留出第二行空间。

### 3.4 开关
- 一个 `DPPatch`：`.key = arcSidebarHeader`、`.section = "Sidebar & Tab Bar"`、`.defaultOn = false`，自动出现在设置里并生成中英文标题。

---

## 4. 实现难点（核心）

### 4.1 架构类
1. **地址栏是每标签页一份**：`AssistantBarView` 位于每个 `ContentPane` 的 `NavigationBarView` 内，跨 pane 物理重父到共享的侧栏头部，极易触发 Auto Layout 约束冲突 / 切标签页时崩溃 → 最终改用**镜像自绘**方案（稳定得多）。
2. **活动页对象拿不到**：`ArcWebContents` 是模型对象、不在视图树里，只能通过钩 `setVisibility:` 维护弱引用表，再从“当前窗口 / 可见 / 有焦点”里挑活动页。

### 4.2 状态/时序类（实测踩到的真 bug）
3. **开启后找不到已打开的页面**：最初只在补丁 `.on` 时才把页面记进表里，导致“运行中才打开补丁”时表是空的 → 改成**从启动起一直记录**。
4. **定时器没启动**：`.apply` 在“启动时已开启”的情况下不一定被调用，导致刷新定时器没起 → 按钮一直灰、URL 一直空 → 改成在 **`SidebarHeaderView.layout` 钩子里启动定时器**。
5. **原生地址栏隐藏了，但工具栏三个箭头还在**：`AssistantBarView` 隐藏成功，但返回/前进/刷新的图标是 `NavigationBar` 里另外的类（`ChevronIconView` / `ReloadIconView`），未处理 → 出现“工具栏里还重复一套导航”（此点未完成即被叫停）。

### 4.3 布局/视觉类
6. **头部高度**：Dia 头部高度基本只够一行，硬塞第二行地址栏就会和标签页图标挤在一起 / 重叠 → 必须“长高 + 下移下方内容”。这是用户说“高度不对”的根源。
7. **地址栏样式**：`NSTextField` 的背景 alpha 太淡，看起来像裸文字、没有胶囊感；需要更强背景、内边距和圆角才行。
8. **网址展示**：应显示 host（`bilibili.com`）而非完整 URL；编辑时才给完整 URL。
9. **多补丁共用钩子**：`SidebarHeaderView.layout` / `setFrame:` 已被多个补丁（CompactSidebarHeader、HideTrafficLights、EdgeToEdge、HideToolbar）钩过，顺序和相互影响需小心；还要处理 1.59 / 1.60 头部结构差异。

### 4.4 环境/验证类（最耗时，且非代码问题）
10. **Dia 登录门 + 离线**：本机把 `*.diabrowser.engineering` 等域名映射为 `NOTFOUND`（离线），Dia 卡在 “What's your email?” 登录页。
11. **Skip Account 无法绕过**：日志明确 `This Dia has signed in to an account before`，换全新 `--user-data-dir` 也不行（账号状态记在账号体系/keychain，不在 profile）。
12. **重启 Dia 很慢/偶发无窗口**：每次 `install.sh` 会重启 Dia，需 **约 55–125 秒**恢复会话；多次重启后偶发“进程在、但无窗口”，`sample` 显示主线程卡在 Chromium 启动的 `condition_variable` 等待（与补丁无关，是网络/会话校验）。
13. **截图抓错窗口**：Arc 与 Dia 窗口叠在同一屏幕位置，按屏幕区域截图会抓到 Arc；必须按 `CGWindowID`（`screencapture -l<id>`）截 Dia 窗口才准。

---

## 5. 验证记录（客观事实）

- `make` 编译通过、本文件零警告；补丁加载后在 `patches.json` 中注册（当时为 114 个，含 `arcSidebarHeader`，`defaultOn=false`）。
- `install.sh` 安装到 Dia 1.59.0 成功；安装版 dylib 与构建产物哈希一致。
- 用户翻墙登录后，真机其实**已经跑起来一版**：
  - 侧栏头部出现了**返回/前进/刷新 + 地址栏**，地址栏能显示当前页 URL；
  - 调试日志显示活动页解析成功（`pages=2 nil=0`）。
- 但用户指出：**高度**（地址栏行太挤）与**网址**（应显示 `bilibili.com` 而非完整 URL）不对；我据此改了“头部+14pt 长高、host-only、圆角胶囊”，**尚未完成最终验证**即按用户要求整体还原。

---

## 6. 结论与“如果重做”的建议

- **可行性**：把“返回/前进/刷新”放进 Dia 侧栏头部——**容易且稳**（就差这一排就非常像 Arc）。
- **地址栏进侧栏**——**可行但代价高**：物理搬原生视图不稳，镜像自绘更靠谱，但要自己处理 URL、焦点、回车跳转、随页刷新、隐藏原生栏。
- **头部高度**是视觉还原的关键：需要把 `SidebarHeaderView` 长高并对下方标签列表做相应的 frame 位移。

建议的重做顺序（少走弯路）：
1. 先只做“导航按钮进侧栏头部”，验证稳定；
2. 再做“头部 +N pt 长高 + 下方列表下移”，把第二行空间腾出来；
3. 再加镜像地址栏（host-only、聚焦显示完整 URL、回车跳转、每秒刷新）；
4. 最后处理“隐藏原生工具栏的地址栏 + 三个导航箭头”，并做 1.59/1.60 兼容与多补丁叠加测试；
5. 每步都在**能正常登录的 Dia** 上真机截图校准高度/间距，再继续下一步。

---

## 7. 当前状态

所有改动已还原：
- 删除了 `src/dylib/Patches/ArcSidebarHeader/`；
- `tweaks-zh.strings` 中新增的中文两条已删除；
- `build/patches.json` 与安装版 `patches.json` 均回到 **113 个补丁、无 arcSidebarHeader**；
- 安装版 `DiaPatches.dylib` 已从备份恢复（哈希与备份一致）；
- `com.diapatches` 设置已用备份还原；
- 备份完整保留在 `~/Downloads/00code/DiaTweaks-backup-20261203T123112/`。

> 备注：为露出侧栏，曾关闭 Dia 的“显示 → 自动隐藏标签页”，该开关属 Dia 自身偏好，可在菜单里一键恢复。

---

## 8. 第二次实现（采用上游 PR #485 `SidebarAddress`）

第一次手搓的 `ArcSidebarHeader` 观感"差点意思"：它只是一个纯文字胶囊，缺 favicon、原生搜索/历史建议、页面操作与扩展图标。核对上游后发现该需求已有多份现成实现，但 owner 明确这类功能**不并入主仓库**（Issue #309 标为 NOT_PLANNED；PR #485 被关闭并要求改走 Local Tweaks）。

**最终选择：并入 PR #485 `SidebarAddress`（作者 Mihai Bold / mikebld，约 462 行）。**

- 一个补丁同时提供：窗口红绿灯旁的**返回/前进/刷新** + 头部下方一个**地址胶囊**；点胶囊或 ⌘L 打开的是 **Dia 自己的命令栏**（历史、搜索建议、favicon 全是原生的）——这正是手搓版缺的"原生感"。
- 它要求先开 **Hide Toolbar**（Arc 本来就没有顶栏），地址随工具栏收起动画滑入侧栏。
- 位置：`src/dylib/Patches/SidebarAddress/`（`SidebarAddress.m` / `Pill.m` / `Navigation.m` / `Toolbar.m` / `CommandBar.m` / `Go.m` / `.h`）。
- 开关：设置 →「Showing the Toolbar」→ **Show Address in Sidebar**（`key = sidebarAddress`，`requires = hideToolbar`，`defaultOn = false`）。
- 中文标题/说明已加入 `tweaks-zh.strings`。

**已删除**：`src/dylib/Patches/ArcSidebarHeader/`、`tests/arc-sidebar-header.m`，以及仅供它使用的 `DPDiaChevronIcon` 宏。

**验证进度**：
- 6 个 `.m` 文件对当前源码（0edb086）单独编译 0 报错；整套 `make build/DiaPatches.dylib build/patches.json` 通过，`patches.json` 共 114 个补丁、含 `sidebarAddress`、无 `arcSidebarHeader`。
- **真机已验（Dia 1.59.0 / 91664）**：`./install.sh` 安装后开 Hide Toolbar + Show Address in Sidebar，侧栏头部正确出现「红绿灯 + 返回/前进/刷新 + 地址胶囊（host / 页面标题）」；点胶囊会在胶囊上方弹出 Dia 自己的命令栏。截图见 `real-dia-1.59-sidebar.png`、`real-dia-header-crop.png`、`real-dia-commandbar.png`。
- 未验证：Dia 1.60。另注：验证时把 Dia 的「显示 → 自动隐藏标签页」临时关掉了（否则侧栏自动隐藏、看不到胶囊），可在菜单里一键恢复。

证据截图见 `docs/arc-sidebar-header-evidence/`（`pr485-1.png` 折叠态、`pr485-2.png` 展开输入、`pr201-*` 对比的上游最还原版本）。

## 9. 后续增补（用户逐个提的改进）

### 9.1 导航按钮从"死"到可用
PR #485 原本靠工具栏按钮的**无障碍 label**（`"Go back"` 等）找控件再转发点击；Dia 1.59 已没有这些 label，于是按钮一直是禁用态、点了没反应。改为直接用**当前活动标签页的 `navigationController`**（`goBack` / `goForward` / `reload`），启用态取 `canGoBack` / `canGoForward`。见 `Navigation.m`，并新增 `DPSidebarActivePage()` / `DPSidebarFullURL()`。

### 9.2 胶囊右侧「复制链接」
`Pill.m` 增加一个 `link` 图标按钮：复制**完整 URL**（不是胶囊上显示的域名），来源是页面模型的 `url`，不是工具栏那串 `host / title`。点击后图标短暂变 ✓。悬停有圆角高亮 + 手型光标；胶囊本体不再给 I-beam（它本来就是"点了弹窗"，不是原地编辑）。

### 9.3 左右留白做成设置
`sidebarInset`（6–20，默认 10）：胶囊的左右边距，同时把下方标签列表内缩到同一基准。6pt 是 Dia 原生，10pt 对齐 Arc。同理 `EdgeToEdge` 新增 `windowGutter`（0–20，默认 10）。

### 9.4 命令栏：不再压成胶囊宽度
原先 `CommandBar.m` 会把 Dia 命令栏强行缩到胶囊宽、挪到胶囊上方，观感与原生差异大。现改为**保持 Dia 自己的尺寸与位置**，只保留 `DPAnchoredPopover()` 供 `Go.m` 定位小 Go 图标。

### 9.5 下载中导航按钮重叠
下载进行中 Dia 会在头部右侧临时放 `TabSurface.DownloadsButtonView`。`DPPlaceNavigation()` 现在会先找可见的下载按钮，把导航让到它左边；0.25s 的刷新循环也改为重新走一遍定位，而不是只刷新启用态。

### 9.6 个人资料按钮移到左下角（`sidebarProfileBottom`）
用户反馈：加了导航按钮后头部太挤。新增开关**「个人资料移到左下角」**（设置 →「显示工具栏」→「在侧边栏显示地址栏」内），默认关。

- 目标控件是 **`TabSidebar.SidebarProfileIndicatorButton`**（头部那个 `new ▾`），**不是** `SpaceSwitcherView`（后者是底部那排圆点）——第一版找错类名导致完全没反应。宏已加入 `Dia.h`：`DPDiaProfileIndicator`。
- 移走时记录"老家"（原父视图、原 frame、原 `translatesAutoresizingMaskIntoConstraints`），关闭开关时原样还回，所以双向可逆。
- 重父后必须把 `translatesAutoresizingMaskIntoConstraints` 设为 `YES`，否则 Dia 的 stack view 约束会把它按住不动。
- 位置：与 footer 自己那一行（空间圆点 + 最近标签页箭头）**垂直居中对齐**，按 `sidebarInset` 左对齐。定位时先量那一行（`DPFooterRow()` 取 `SpaceSwitcherView`，取不到就退回 footer 本身）的 `NSMidY`，而不是"footer 上方多少点"——否则会明显偏高。见 `profile-aligned-with-footer-row.png`。
- 踩到的回归：按钮移走后，头部 stack view 里留下一个**空的、仍撑满整行的 wrapper**，`DPPlaceNavigation()` 把它当成左侧元素，算出 `right - left < 按钮宽度`，导致**导航按钮整排消失**。已修：跳过"无子视图且宽度超过半行"的容器。

**真机验证（Dia 1.59.0 / 91664）**：
- 开 → `new ▾` 在左下角，头部 = 红绿灯 + 返回/前进/刷新 + 下载图标；见 `profile-moved-bottom-left.png`。
- 关 → `new ▾` 回到头部，导航按钮自动让到它右边；见 `profile-back-in-header.png`。
- 备份：`~/Downloads/00code/DiaTweaks-backup-20261203T191504`（含源码、build、已安装 dylib、`working-tree.diff`）。

### 9.7 设置行对齐与按钮宽度
两个用户反馈的收尾问题：

1. **设置里这个开关比别的开关偏左**：原来是手搓的 `NSStackView`。Settings 里所有开关都走 `DPRow(leading, trailing)`——它把控件 `setContentHuggingPriority:Required` 并约束到行的右边缘 `-12`。改为 `DPRow(DPLabel(...), toggle)` 后与其他开关在同一条线上。（`DPDisclosure` 是带 chevron 的那一档，普通开关不需要。）
2. **个人资料名字短时，悬停右侧出现空白**：按钮宽度原来沿用 Dia 给的 frame 宽度。改为按自身内容宽度 `MIN(MAX(60, ceil(fittingSize.width)), 侧栏可用宽)`，并且**必须用 `widthAnchor` 约束**——只改 frame 会被 Dia 自己的宽度约束盖回去（实测无效）。关闭开关时移除该约束。

见 `profile-button-fits-content.png`（悬停态，圆角背景紧贴文字）。

> 注意：Dia 给按钮的宽度是独立于标题的（日志实测按钮 60pt、标题 `ProfileIndicatorTitleView` 只占 `{9,6,26,17}`，右边空了 25pt）。所以不能直接用 `fittingSize`，要按**标题子视图的真实 frame** 算：`标题右边缘 + 标题左边距`。另外 macOS 的 tooltip 总是相对光标偏移显示、不会居中在控件上，看到 tooltip 偏右是系统行为，不是布局问题。

**上游调研**：issue 与 PR 全量检索后**没有**"个人资料/空间切换器移到底部"的现成实现；相近的只有 PR #233（侧栏底部媒体控件）、#159（footer 圆点居中）、#7/#200/#307（侧栏工具栏与导航）。

## 10. 强制外观补丁（`forceAppearance`）

用户要"不跟随系统暗黑模式"。114 个补丁里原本没有这个能力，新增 `src/dylib/Patches/ForceAppearance/`。

- key `forceAppearance`，分区 App，默认关；`choice = forceAppearanceChoice`，值 `system` / `light` / `dark`。
- 实现：`NSApp.appearance` + 每个 `PlatformWindow` 的 `appearance`。

### 踩过的三个坑

1. **`.relaunch = YES` 会让启动时跳过 `apply`**（`Config.m` 的 `!patch->relaunch` 条件）。外观补丁不需要重启，去掉即可。
2. **`.apply` 在启动时不跑**：`DPSetPatch` 开头有 `if (patch->on == on) return;`，而 `DPInitPatches` 已把 `on` 设成 `DPSavedOn`，所以已启用的补丁在启动时提前返回。改用 **`.install`**（无条件运行）来装守护定时器。
3. **hook `-[NSApplication setAppearance:]` 拦不住**：Dia 在 ArcCore 的 Swift 层重新配色，根本不经过这个 setter。改成 **0.4s 守护定时器**，发现被改回去就重设。

### 范围限制（重要）

**只能强制 Dia 自己的 UI**（窗口、侧边栏、菜单、设置面板），**不能强制网页内容**。网页的 `prefers-color-scheme` 由 Chromium 决定；Issue #456 的维护者也确认"Peek 里的页面从一开始就看到 `prefers-color-scheme: dark`"。Chromium 只有 `--force-dark-mode`（单向变深），没有"强制浅色"。所以：
- `light`：Dia UI 浅色，网页仍按站点/系统；
- `dark`：Dia UI 深色（网页同样按站点）。

真机验证（Dia 1.59.0）：`defaults` 里 `forceAppearance=1`、`choice=light` 时，日志确认 `NSApp.appearance = NSAppearanceNameAqua`、`PlatformWindow.appearance = NSAppearanceNameAqua`；打开 Google、飞书等深色站点后侧边栏仍是浅色，不再被拉回深色。
