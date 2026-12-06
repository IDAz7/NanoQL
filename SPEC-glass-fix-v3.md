# QL 胶囊栏黑乎乎修复 + 视图管理去重/Edit 排序 SPEC

项目：`~/Downloads/NanoQL`，SwiftUI iOS App，deployment target **iOS 16.0**，用户设备 iOS 27.2。
编译：`bash scripts/build_ipa.sh`。
当前工作区已有改动（GlassEffectContainer morph + 视图管理页 + swipeActions），在此基础上改。

## 任务一：修复胶囊栏「黑乎乎一片」

### 现状与根因
`NanoQL/Views/Crons/CronViews.swift` 的 `CronTelegramTopBar`（iOS 26 分支，16-43 行）用了 `GlassEffectContainer`，里面放了两个玻璃 Capsule 叠加：
- base（玻璃底，`.frame(width: geometry.size.width, height: 43)`）
- highlight（玻璃高亮，`.position(x: highlightFrame.midX, y: highlightFrame.midY)`）

两个玻璃叠加，玻璃互相采样糊成**黑色一片**。这是玻璃叠层糊，且 base 满宽 + highlight position 定位的几何关系没对齐。

### 修复方案：回退到单一 UIKit 玻璃高亮 + spring 弹性
放弃 GlassEffectContainer morph（在 SwiftUI+UIKit 混合架构下反复失败：黑乎乎/光晕/分离）。

改成：
1. `CronTelegramTopBar` 的 iOS 26 分支**删掉整个 GlassEffectContainer + GeometryReader**，回到跟 iOS 16-25 分支一样的 `UIKitCapsuleBar` + `NanoAdaptiveBarGlassModifier()`（玻璃底）。
2. `UIKitCapsuleBar`（`NanoQL/Core/UIKitCapsuleBar.swift`）里的高亮已经是 UIKit 玻璃（`UIVisualEffectView` + `UIGlassEffect(style:.regular)` + 淡白 tint 0.1/0.025），**单一玻璃层，不会糊**。保留它。
3. 把高亮切换动画从 `easeInOut 0.25` 改成 **spring 弹性**：`UIView.animate(withDuration: 0.4, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8, options: [.curveEaseOut])`。这样切换有弹性「液态感」，又不会黑乎乎。
4. 删掉 `UIKitCapsuleBar` 里为了 morph 加的 `highlightFrame` Binding、`hidesHighlight`、`onHighlightFrameChange`（不再需要，高亮回到 UIKit 自己管）。

注意：`UIKitCapsuleBar` 现在有 `highlightFrame` 参数，删掉它后 `CronTelegramTopBar` 的调用也要同步删掉。iOS 26 和 16-25 两个分支统一成一个（都走 UIKitCapsuleBar + 玻璃 modifier）。

### 验收
- 胶囊栏不再黑乎乎，玻璃底 + 玻璃高亮通透。
- 切换有 spring 弹性（液态感），不是生硬平移。

## 任务二：视图管理页去重 + 原生 Edit 排序

### 现状（`ManageCronViewsSheet`，`NanoQL/Views/Crons/CronViews.swift` 540 行起）
编辑/删除有 4 处重复：
1. 行内 Button（铅笔 pencil + 垃圾桶 trash，567-582 行）
2. swipeActions（613 行起，leading 编辑/启停，trailing 删除）
3. 长按 contextMenu（601-612 行）
4. 点击行 onTapGesture（598-600 行，点行编辑）

底部有「重新排序」按钮（切换 editMode 的 Button）。

### 改法
1. **去掉行内 Button（铅笔/垃圾桶）**：删 567-582 行的两个 Button。只保留 Toggle（启停开关）。
2. **去掉 contextMenu**（601-612 行）。
3. **去掉 onTapGesture**（598-600 行，点行编辑这个行为删掉，避免和滑动冲突）。
4. **保留 swipeActions**（613 行起的滑动操作，这是主要操作方式）。
5. **去掉底部「重新排序」按钮**（Divider + Button 那个）。
6. **加原生 Edit 模式**：给 `CronViewsManageView`（外层 NavigationStack，649 行起）加 `ToolbarItem` 的 `EditButton`（或 `.toolbar { EditButton() }`），配合 List 的 `.environment(\.editMode, $editMode)` + `.onMove` + `.onDelete`。进入编辑态后：
   - 行左侧出现拖动把手（拖动排序，onMove）
   - 行左侧出现红色删除圆圈（onDelete）
   - 系统视图（isSystem）在编辑态不允许删除/拖动

### 关键：EditButton 放哪
`EditButton` 要放在 `CronViewsManageView` 的 toolbar（不是 ManageCronViewsSheet 里）。把 editMode 状态提升到 `CronViewsManageView`，传给 `ManageCronViewsSheet`（或用 `.environment(\.editMode)` 让 List 共享）。

参考：定时任务页/环境变量页的 Edit 模式实现（`NanoQL/Views/CronsView.swift` 的 `editMode` + `@Environment(\.editMode)`）。

### 验收
- 视图管理页：每行滑动左滑编辑/启停、右滑删除，没有重复的行内按钮/长按菜单/点行。
- 左上角（或右上角）有 Edit 按钮，进入编辑态拖动排序 + 删除圆圈。
- 没有底部「重新排序」按钮。
- 系统视图（isSystem）不能删除/拖动，不能编辑。

## 通用要求
- 别动底部导航栏、别动其他页面。
- 编译 `bash scripts/build_ipa.sh` 真跑过，报告改了哪些文件、编译是否成功。
