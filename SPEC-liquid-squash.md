# QL 胶囊栏液态流动「squash & stretch」SPEC

项目：`~/Downloads/NanoQL`，SwiftUI iOS App，deployment target **iOS 16.0**，用户设备 iOS 27.2。
编译：`bash scripts/build_ipa.sh`。
当前工作区已有改动（UIKit 玻璃高亮 + 视图管理页 + 高亮浮起），在此基础上改。

## 目标
胶囊栏（`NanoQL/Core/UIKitCapsuleBar.swift`）的选中高亮切换，要做出 Telegram 那种「切换过程中的液态动感」——不是"平移 + 到达后弹一下"，而是 **lens 在移动过程中速度驱动的 squash & stretch（挤压拉伸）形变**，像液体一样流动。

## 参考源码（关键）
Telegram 官方 Liquid Glass contest：`wonghanz/Telegram-iOS-Contest-2025`，两个文件：
- `Telegram ios 24/Glass/Components/LiquidGlassTabBar.swift`
- `Telegram ios 24/Glass/Core/LiquidLayoutEngine.swift`

核心机制：

### 1. CADisplayLink + spring 物理驱动（LiquidGlassTabBar.swift tick）
```swift
// Spring Physics: F = -k*x - c*v
let displacement = currentLensCenter.x - targetLensCenter.x
let stiffness: CGFloat = 150.0
let damping: CGFloat = 12.0
let force = -stiffness * displacement - damping * velocity
let acceleration = force  // mass = 1
velocity += acceleration * dt
currentLensCenter.x += velocity * dt
// 停止条件：位移 < 0.5 且速度 < 1.0 时 snap 到目标
```

### 2. 速度驱动的 squash & stretch（LiquidLayoutEngine.swift calculateLayout）
```swift
let speed = abs(velocity)
let stretch: CGFloat = 1.0 + min((speed * config.velocitySensitivity), config.maxStretchFactor - 1.0)
let naturalSquash = 1.0 / stretch   // 体积守恒
let width = baseSize.width * stretch
let height = baseSize.height * totalSquashY
```
参数建议：`velocitySensitivity = 0.005`，`maxStretchFactor = 1.25`（最多拉伸 25%）。

### 3. 到达后恢复原形
位移和速度都归零时，snap 到精确目标 frame（宽度、高度恢复 base，transform .identity）。

## QL 实现要求

在 `CapsuleBarUIView`（`NanoQL/Core/UIKitCapsuleBar.swift`）里，把 `moveHighlight(animated:)` 从 `UIView.animate` 改成 **CADisplayLink + spring 物理 + squash&stretch**：

1. 维护 `highlight`（UIVisualEffectView + UIGlassEffect 玻璃高亮，保留现状）的当前中心点 x、速度 velocity。
2. 切换时记录 `targetCenterX`（目标胶囊中心 x），启动 CADisplayLink。
3. 每帧：
   - spring 物理更新 `currentCenterX` + `velocity`（stiffness 150, damping 12）。
   - 根据 `abs(velocity)` 计算 `stretch`（1 + min(speed*0.005, 0.25)）和 `squash`（1/stretch）。
   - 高亮 frame：`width = targetWidth * stretch`，`height = targetHeight * squash`（targetWidth/targetHeight 是目标胶囊的尺寸，含浮起 padding）。中心 x = currentCenterX，中心 y 固定（垂直居中）。
   - 更新 `highlight.frame` 和圆角（`cornerRadius = min(width, height) / 2`）。
4. 停止条件：位移 < 0.5 且速度 < 1.0，snap 到精确目标 frame，停止 displaylink，恢复 transform .identity。

### 注意事项
- 高亮切换的目标 frame 计算保留现状（`highlightHeight = 36`、`highlightPadding = 6`、垂直居中，浮起超出）。
- 高亮是 UIVisualEffectView（UIGlassEffect），frame 改变会实时刷新玻璃，没问题。
- 去掉之前"到达后 scale 1.08 pop"（那个不是 Telegram 的动感，是到达后弹一下，用户否了）。
- 首次布局（animated=false）直接设 frame，不走动画。
- CADisplayLink 用 `.common` runloop mode，防止滚动时卡动画；动画结束记得 invalidate。

### 验收
- 切换胶囊时，高亮像液体一样「拉伸变扁」地流动过去（速度越快拉伸越明显），到目标恢复原形。
- 没有"平移 + 到达弹一下"的生硬感。
- 切换过程流畅，不影响横向滚动。

## 通用
- 别动底部导航栏、别动其他页面、别动视图管理页（已改好）。
- 编译 `bash scripts/build_ipa.sh` 真跑过，报告改了哪些文件、编译是否成功。
