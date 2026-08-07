# Mosaic · Telegram Component Reference

参考仓库：[TelegramSwift](https://github.com/overtake/TelegramSwift)

## 组件库位置

TelegramSwift 的核心原生 macOS 组件库是 [`packages/TGUIKit`](https://github.com/overtake/TelegramSwift/tree/master/packages/TGUIKit)，配套的主题和颜色模块是 [`packages/ColorPalette`](https://github.com/overtake/TelegramSwift/tree/master/packages/ColorPalette) 与 [`packages/Colors`](https://github.com/overtake/TelegramSwift/tree/master/packages/Colors)。TGUIKit 不是一个纯视觉 token 包，而是一个以 AppKit/CALayer 为基础的完整 UI toolkit。

## 关键设计

### 1. 组件状态是显式模型

`Control.swift` 定义了 `Normal`、`Hover`、`Highlight`、`Other` 等状态，以及点击、双击、右键、拖动、长按等事件。状态变化集中处理，再由组件应用颜色、图片、光标和动画。

### 2. 视觉样式集中在 ControlStyle

`Style.swift` 的 `ControlStyle` 统一管理字体、前景色、背景色、边框色、灰色文字、正文颜色和高亮色。组件不应散落硬编码颜色。

### 3. 主题使用语义颜色

`PresentationTheme` 和 `ColorPalette` 以 `background`、`text`、`grayText`、`accent`、`border` 等角色描述主题，同时支持日间、夜间和系统主题。主题切换后组件可以统一更新。

### 4. AppKit/CALayer 优先

基础 `View` 是 layer-backed 的 `NSView`，负责绘制、边框、透明度、位移、缩放和动画；`Button`、`ImageButton`、`TableRowView`、`NavigationBarView`、`ContextMenu` 等都建立在这个基础上。

### 5. 交互反馈细腻但克制

- hover 与 selected 状态有明确区别；
- 点击可以使用轻微的 spring scale；
- 图标按钮支持状态图片和背景层；
- 分隔线、灰色文字和 accent 色承担层次，而不是依赖大量阴影；
- 长按、右键和键盘焦点都是组件本身的能力。

### 6. 字体和绘制有缓存意识

`TGFont.swift` 对常用系统字体进行缓存，TGUIKit 通过 layer-backed view 和 Core Animation 减少重复绘制。这种思路适合 Mosaic 的大量 tile 和 Inspector 行。

## Mosaic 的沿袭方式

不直接复制 TGUIKit 的代码，而是提炼设计语言，建立自己的 `MosaicComponents` 模块：

- `MosaicTheme` / `MosaicColorTokens`
- `MosaicControlState` / `MosaicControlStyle`
- `MosaicButton` / `MosaicIconButton`
- `MosaicPanel` / `MosaicToolbar`
- `MosaicNavigationBar`
- `MosaicInspectorRow` / `MosaicTableRow`
- `MosaicStatusBadge` / `MosaicProgressIndicator`
- `MosaicContextMenu`

AppKit 负责键盘、焦点、右键菜单、拖放和高性能状态反馈；SwiftUI 负责声明式布局、Inspector、预览和简单内容卡片。对于画布中的 live tile，组件仍应服从 thumbnail/preview/live 的渲染分级。

## 适合 Mosaic 的视觉基线

- 信息密度高，但保留 8/12/16/24 的间距节奏；
- 背景使用低对比度层级，选中和焦点只使用一个明确 accent；
- 边框和分隔线优先于厚重阴影；
- 默认使用系统字体，代码/终端区域使用等宽字体；
- 所有状态都要有键盘焦点和 VoiceOver 表达；
- 主题 token 不依赖具体组件，便于日间/夜间和高对比度模式扩展。

## 许可证与复用边界

TelegramSwift 仓库是 GPL-2.0。TGUIKit、ColorPalette 和 Colors 位于该仓库内，因此 Mosaic 可以研究结构和视觉语言，但不应默认复制代码或直接作为闭源组件依赖；如需复用代码，先单独评估 GPL 义务。

## 最终结论

Mosaic 沿袭 TelegramSwift 的“原生 macOS、高信息密度、显式交互状态、语义主题 token、细腻但克制的动画”风格，但不直接依赖或复制 TGUIKit。

具体实现采用：

```text
MosaicComponents
  ├─ MosaicTheme / MosaicColorTokens
  ├─ MosaicControlState / MosaicControlStyle
  ├─ Button / IconButton / Panel / Toolbar
  ├─ InspectorRow / TableRow / StatusBadge
  └─ ContextMenu / Progress / EmptyState

AppKit：事件、焦点、键盘、拖放、动画和高性能基础控件
SwiftUI：声明式布局、Inspector、预览和节点内容
```

该组件层与画布渲染层、TCA 业务层、SQLiteData 持久化层保持独立。
