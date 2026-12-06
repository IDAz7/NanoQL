# QL 胶囊栏液态流动 + 视图管理入口 SPEC

项目：`~/Downloads/NanoQL`，SwiftUI iOS App，deployment target **iOS 16.0**，用户设备 iOS 27.2。
编译：`bash scripts/build_ipa.sh`，产物 `build/NanoQL.ipa`。
当前分支 `feature/uikit-overlay`（干净基线 commit a0ea904）。

## 任务一：胶囊栏选中高亮「液态流动」

### 目标
顶部分类胶囊栏（定时任务页）的选中高亮，要做出 Telegram/Nagram 聊天文件夹栏那种「液态流动」效果。

### 已挖到的 Telegram 真实实现（关键，务必按这个思路）
文件：`submodules/TelegramUI/Components/ChatList/ChatListFilterTabContainerNode/Sources/ChatListFilterTabContainerNode.swift`

核心三要素：
1. **玻璃底**：`GlassBackgroundView` + `tintColor(.panel)`。`.panel` = 白 tint `UIColor(white: 1.0, alpha: isDark ? 0.025 : 0.1)`（深色极淡白 / 浅色淡白）。
2. **选中高亮**：`generateStretchableFilledCircleImage(diameter: 36.0, color: theme.chatList.itemHighlightedBackgroundColor)` —— 就是一个**可拉伸的圆角胶囊图像**（灰底/白底胶囊），不是 SwiftUI `glassEffect`。
3. **切换动画**：`interpolateFrame(from:to:t:)` —— 高亮胶囊的 frame（x、y、width、height）从当前 folder **线性插值**到目标 folder，transition 用 `easeInOut 0.25`。

结论：Telegram 的「液态流动」本质 = **灰底/白底胶囊的 frame 插值过渡**（宽度从 A 平滑变形到 B），不是玻璃形状 morph。

### QL 当前实现（要改的文件）
- `NanoQL/Core/UIKitCapsuleBar.swift`：胶囊栏 UIKit 化（UIScrollView + UIButton，解决触摸延迟，这是硬约束保留）。当前有 `highlight`（灰底 UIView）+ `moveHighlight`（easeInOut 0.25 移动 frame）。
- `NanoQL/Views/Crons/CronViews.swift` 的 `CronTelegramTopBar`：包 UIKitCapsuleBar + 右侧 ➕ Menu。
- `NanoQL/Core/Theme.swift` 的 `NanoAdaptiveBarGlassModifier`：玻璃底（iOS 26 glassEffect / 26 以下 regularMaterial）。

### 失败教训（之前反复试，务必避免）
1. ❌ 用 `UIGlassEffect` 做高亮 → 灰色一坨（无 tint）或光晕（白色 tint 0.4 太浓）。
2. ❌ 用 SwiftUI `GlassEffectContainer` + `glassEffectID` morph → 高亮玻璃和 UIKit 文字两层分离、胶囊和字不一起动、光晕。
3. ❌ 高亮用纯灰底 `secondarySystemFill` 无过渡 → 用户觉得「在底框内平移，不是液态流动」。
4. 用户明确说过：高亮要「透明玻璃感」「流动特效能超出底框一点」「跟 iOS 26 底部 tab bar 很像」。

### 正确方向（本次做）
高亮胶囊用「**半透明玻璃质感**」（iOS 26 用 `UIGlassEffect(style: .regular)` + 极淡白 tint `white 0.1/0.025`，26 以下用 `regularMaterial` 或白色半透明），**frame 插值过渡**（easeInOut 0.25，宽度随目标胶囊宽度平滑变形）。文字和胶囊保持在 UIKitCapsuleBar 同一层（一起动，不分离）。

具体改法建议：
- `UIKitCapsuleBar` 的 `highlight` 从纯灰底 UIView 改成 `UIVisualEffectView`（iOS 26 `UIGlassEffect(style:.regular)` + tintColor 白 0.1/0.025；26 以下 `UIBlurEffect(.regular)`）+ 圆角胶囊 + clipsToBounds。
- `moveHighlight` 保持 easeInOut 0.25 移动 frame（frame 插值 = 宽度平滑过渡，这就是「液态」）。
- 文字选中态跟随系统 label 色（浅色黑 / 深色白）。
- 玻璃底 `NanoAdaptiveBarGlassModifier` 保持或微调（白 tint 边缘高光）。

### 验收
- 浅色模式：高亮白/灰玻璃质感、黑字；深色模式：白字、玻璃通透。
- 切换时高亮胶囊宽度平滑变形（不是生硬平移），有「流动感」。
- 不溢出（或极轻微溢出像 tab bar）。

## 任务二：视图管理入口从胶囊栏移到「更多」面板

### 目标
1. **删除**胶囊栏右侧的 ➕ Menu（`CronTelegramTopBar` 里的 Menu，含「新建视图」「管理视图」两个按钮）。
2. 在「更多」tab（`NanoQL/Views/RootView.swift` 的 `MoreView`）的 Section("面板管理") 里，**订阅管理上面**加一个「视图管理」`NavigationLink` 入口。
3. 点进去是视图管理页（可 toggle 启用/禁用、排序、编辑、删除视图）。
4. 管理页右上角用**原生 toolbar** 加「新建」按钮（`ToolbarItem(placement: .topBarTrailing)`，`systemImage: "plus"`），点击弹出新建视图编辑器。

### 简单方案（不要提升到 AppState！之前 A 方案动了 40 多处被否）
新建一个独立的视图管理页 View（如 `CronViewsManageView`），放在 MoreView 的 NavigationLink 里。这个页面：
- `onAppear` 从 `appState.api.listCronViews()` 自己加载视图列表（`@State` 本地持有，不碰 CronsView 的状态）。
- 复用现有 `ManageCronViewsSheet`（`NanoQL/Views/Crons/CronViews.swift` 539 行起）的列表 UI 和 toggle/排序/编辑/删除逻辑，但改造成**普通页面**（不是 sheet，去掉 presentationDetents、onClose，改用 navigationTitle + toolbar）。
- 编辑/新建复用现有 `CronViewEditorSheet`（194 行起），新建按钮 `pageSheet = .editView(nil)`。
- 操作后重新 `listCronViews()` 刷新本地列表即可。

注意：`ManageCronViewsSheet` 和 `CronViewEditorSheet` 现在在 `CronViews.swift` 里，可以直接复用（它们已经是独立 struct）。改造时保留原 sheet 用法给 CronsView 的页面（如果 CronsView 还需要），新页面复制/复用这些 struct。

### 验收
- 胶囊栏右侧 ➕ 消失。
- 更多 tab 的面板管理里，订阅管理上面出现「视图管理」，点进去能管理（启停/排序/编辑/删除）。
- 右上角「新建」按钮能新建视图。
- 定时任务页的胶囊栏仍正常工作（视图增删后切回定时任务页能刷新）。

## 通用要求
- 别动底部导航栏、别动其他页面（环境变量/脚本/依赖/订阅）。
- 别改运行中服务的 API 调用。
- 编译必须 `bash scripts/build_ipa.sh` 真跑过，报告改了哪些文件、编译是否成功。
- 完成后列出修改的文件和具体改动。
