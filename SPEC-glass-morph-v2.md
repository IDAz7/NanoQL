# QL 胶囊栏液态 morph 修正 + 视图管理滑动 SPEC

项目：`~/Downloads/NanoQL`，SwiftUI iOS App，deployment target **iOS 16.0**，用户设备 iOS 27.2。
编译：`bash scripts/build_ipa.sh`。
当前工作区已有上一轮改动（UIKit 玻璃高亮 + 独立视图管理页），在此基础上改，不要回退。

## 任务一：液态流动改用正确的 morph API

### 关键修正（之前失败根因）
iOS 26 液态玻璃的「morph」正确 API 是三件套，之前漏了第三个：
1. `GlassEffectContainer(spacing:)` 包住玻璃元素
2. `.glassEffectID("id", in: Namespace)` 分配 ID
3. **`.glassEffectTransition(.matchedGeometry)`** ← 之前漏了，这是 morph 的关键，指定用 matchedGeometry 过渡（默认是 materialize，不是液态变形）

### 目标实现（SwiftUI 层，iOS 26+）
在 `CronTelegramTopBar`（`NanoQL/Views/Crons/CronViews.swift`）里，用 GlassEffectContainer 做玻璃底 + 高亮玻璃 morph：

```swift
@Namespace private var glassNamespace
@State private var highlightFrame: CGRect = .zero

GlassEffectContainer(spacing: 8) {
    Capsule()
        .glassEffect(.regular)                 // 玻璃底（无 tint，透明玻璃，避免光晕）
        .glassEffectID("base", in: glassNamespace)
    Capsule()
        .glassEffect(.regular)                 // 高亮玻璃（无 tint）
        .glassEffectID("highlight", in: glassNamespace)
        .glassEffectTransition(.matchedGeometry)   // 关键：matchedGeometry morph
        .frame(width: max(highlightFrame.width, 1), height: max(highlightFrame.height, 1))
        .position(x: highlightFrame.midX, y: highlightFrame.midY)
}
```

### 高亮 frame 同步（关键难点）
- 文字滚动层是 `UIKitCapsuleBar`（`NanoQL/Core/UIKitCapsuleBar.swift`，UIScrollView+UIButton，触摸流畅的硬约束，保留）。
- 需要 UIKitCapsuleBar 回写选中按钮的 frame 给 SwiftUI：加 `@Binding var highlightFrame: CGRect`，在 `relayout()` 里算完 frames 后回写选中按钮的 frame。
- iOS 26 时 UIKitCapsuleBar 隐藏自己的高亮（加 `hidesHighlight` 参数），让 SwiftUI 的玻璃高亮接管。
- 切换时 `withAnimation(.spring(response: 0.4, dampingFraction: 0.7))` 更新 highlightFrame → 玻璃 morph 液态流动。

### 降级（iOS 16-25）
保留当前 UIKit 玻璃高亮（UIVisualEffectView + UIGlassEffect/UIBlurEffect + 淡白 tint）+ easeInOut 0.25 frame 移动。

### 避免之前踩过的坑
- ❌ 高亮玻璃加白色 tint → 光晕。这次用无 tint（`.glassEffect(.regular)` 透明玻璃）。
- ❌ 高亮和文字两层分离不同步。这次高亮 frame 由 UIKitCapsuleBar 回写，文字和高亮用同一个 selectedViewID 驱动。
- ❌ GlassEffectContainer 里的 base 用 `.frame(maxWidth:.infinity, maxHeight:.infinity)` 导致尺寸不对。base 用明确 frame（GeometryReader 或固定高度 43）。

## 任务二：视图管理页加滑动操作

### 目标
视图管理页（`CronViewsManageView`，`NanoQL/Views/Crons/CronViews.swift`）的列表，每行要支持**滑动操作**（swipeActions），跟定时任务/环境变量页一样的滑动管理体验。

### 现状
`ManageCronViewsSheet` 现在每行是 HStack + Button（编辑/删除）+ Toggle，没有滑动操作。

### 改法
给 `ManageCronViewsSheet` 的 List 每行加 `.swipeActions`：
- 右滑（leading）：编辑（非系统视图才显示，`.tint(.blue)`）+ 启停切换（`.tint(.orange)` 或 `.green`）。
- 左滑（trailing）：删除（`.tint(.red)`，role .destructive，非系统视图才显示）。

保留现有的 Button/Toggle/contextMenu（不破坏已有功能），swipeActions 是补充。

参考定时任务页 `cronRow` 的 swipeActions 写法（`NanoQL/Views/CronsView.swift` 里的 cronRow，有左右滑操作）。

## 验证
- 编译 `bash scripts/build_ipa.sh` 真跑过。
- 报告改了哪些文件、编译是否成功。
- 别动底部导航栏、别动其他页面。
