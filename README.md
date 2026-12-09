<p align="center">
  <img src="Assets/AppIcon.png" alt="KView App Icon" width="96" height="96" />
</p>

<h1 align="center">KView</h1>

<p align="center">
  <strong>v1.2.0</strong> · AI 时代的极简原生 macOS 文档预览工作台（SwiftUI + AppKit + WKWebView + PDFKit）<br/>
  支持 Markdown（含离线 MathML 公式 / GitHub 警告框 / 全量 Mermaid &amp; PlantUML 图表）、JSON / XML 节点树、多语言代码配对预览、图片 / SVG 与 PDF 浏览
</p>

## 产品定位：为什么 KView 是「预览软件」而非重型编辑器？

在 AI Agent 高度发达的今天，技术文章、架构方案与代码主要由 AI 生成或辅助改写。传统的“所见即所得（WYSIWYG）”富文本编辑器（如 Typora、MarkText）把编辑与复杂 DOM 渲染强耦合在一起，不仅在多图长文下极易内存暴涨甚至卡死，还容易陷入图床上传、插件兼容与排版跳动的泥潭。

因此，**KView 的核心定位是纯粹、极致的「原生预览、审阅与分发软件」**：
- **预览优先（Viewer-First）**：打开文档默认进入零干扰的纯预览态（`⌘3`）与符合阅读生理学的 `960px` 居中版心，秒开任意单文件或数万文件大目录，无需建立封闭的 Vault 知识库；
- **AI 伴侣协同**：后台实时监听 AI 改写落盘，稳态锚定当前阅读视口并对变更段落做柔和微光提示；阅读审阅时右键或按 `⇧⌘C` 即可一键复制 `@路径#L起-L止` 精准行号引用发回给 AI 修改；
- **编辑保持克制**：仅保留干净、可随时通过 `⌘1 / ⌘2` 呼出的原生纯文本/代码轻编辑与保序格式化能力用于顺手微调，**不堆砌重型富文本编辑、图床外挂或复杂写作工具栏**，把全部性能留给丝滑阅读与一键发布。

## 完整功能清单

### 1. 预览优先体验、三套护眼主题与多标签管理
- **打开即纯预览 & 黄金阅读版心**：打开已有 Markdown、JSON/XML 及**普通代码文件**均默认进入 **`⌘3` 纯预览模式**（仅新建空白草稿时自动切入分栏）；Markdown 默认采用 **`960px` 居中舒适阅读行宽**（有效缓解宽屏水平扫视疲劳，支持 `600px–2000px` 调节或 `⌘0` 一键满宽），而 JSON/XML 节点树与代码只读预览自动保持满宽展示。
- **三套护眼主题**：内置**柔灰深色（Soft Dark）**、**柔白浅色（Soft Light）**与**护眼暖纸（Warm Paper / Sepia）**三套低疲劳阅读配色，支持顶栏下拉菜单直选、「视图 → 外观主题」直选或 `⇧⌘L` 循环切换，偏好自动持久化，并全量适配编辑区、预览区、行号栏、27 种离线图表、SVG / PDF 背景及 HTML 导出。
- **内链无缝跳转与正文图片 Lightbox**：点击文档内的 `#章节锚点` 平滑滚动高亮，点击相对路径文档（如 `./spec.md#设计` 或 `./Models.swift:42`）直接在 KView 标签页内打开并定位；点击 Markdown 正文内任意图片即刻弹出毛玻璃 **Lightbox** 缩放浮层（支持滚轮缩放与 `Esc` 关闭）。
- **浏览器级标签页与极简顶栏**：42px 统一顶栏融合红绿灯、目录开关、多标签条、高频视图切换与分享导出菜单；支持标签右键批量关闭、在访达中显示、复制路径，以及可拖拽调节（`180px–480px`，双击复位 `240px`）的侧边栏。

### 2. 右侧悬浮缩略大纲（仿 Gemini）
- **默认极简缩略条**：浏览 Markdown 文档时，右侧边缘自动悬浮按 `H1` / `H2` / `H3+` 区分长度的缩略横杠，不占用左侧空间；
- **滚动实时跟随高亮**：无论滚动左侧原文编辑器还是右侧预览区，大纲均会精准高亮当前所处章节；
- **悬停弹出完整目录**：鼠标悬停至缩略条时平滑弹出毛玻璃目录卡片，点击任意标题即可同步跳转编辑区与预览区，也可点击右上角图钉或按 `⌥⌘O` 固定/收起面板。

### 3. AI 实时伴侣审阅与终端 `kview` 命令
- **稳态外部热重载 + 变更微光（Diff Flash）**：当 Claude Code、Codex、Antigravity 等外部 AI Agent 在后台改写当前打开的文档时，KView 自动热重载并**精准锚定当前阅读视口不乱跳**，对刚变更或新增的段落/代码行做 ~2.5 秒柔和微光提示；若变更发生在当前屏幕视口之外，底部状态栏自动浮现可点击的 **`↑/↓ 跳到最新修改 (第N行)`** 轻胶囊。
- **一键复制 AI 行号引用（右键 / `⇧⌘C`）**：在 Markdown 或代码只读预览区划词选中内容（或直接右键任意段落），支持复制极简定位符 `@相对路径#L起-L止`（`⇧⌘C`）或附带 `> 选中原文` 的完整引用块（`⌥⇧⌘C`），直接粘贴回 AI 对话框即可精准指派修改。
- **`kview` 终端命令行唤起**：内置轻量 CLI 工具（安装到 `/Applications` 时自动配置，也可通过菜单「`KView → 安装 'kview' 命令行工具…`」一键安装），支持在终端直接执行 `kview .`、`kview README.md`、`kview Sources/Models.swift:42` 或 `kview doc.md#架构设计` 秒开预览并定位到行。

### 4. 全栈富格式预览、AI 语法补齐与公众号/飞书一键分发
- **AI 高频 Markdown 语法全覆盖**：完整支持 **YAML Frontmatter 可折叠元数据卡片**、**多级嵌套无序/有序/任务列表**、**5 类 GitHub 风格警告框**（`[!NOTE]` / `[!TIP]` / `[!IMPORTANT]` / `[!WARNING]` / `[!CAUTION]`）、**零体积膨胀的离线 TeX → 原生 MathML 数学公式**（行内 `$...$` 与块级 `$$...$$`）、`==文本高亮==` 以及**双向锚点跳转脚注 `[^1]`**。
- **JSON / XML / Plist 节点树与全语言代码配对预览**：
  - 节点树支持逐层/全部展开收起、树内搜索跳转、悬停一键复制 JSONPath / XPath；
  - 所有代码文件（Swift、Python、JS/TS、Go、Rust、Java/Kotlin、C/C++、Shell、YAML、SQL 等）在默认 `⌘3` 只读预览下均支持行号展示与**括号/标签首尾配对虚线高亮 + `↑ 第 N 行` 快捷回溯胶囊**。
- **整体预览缩放 + 单图独立缩放 + 媒体查看**：
  - 整体预览缩放（`50%–300%`，记忆偏好）支持 `⌘+` / `⌘-` / `⌥⌘0`、`⌘+滚轮` 与触控板双指捏合；每张 Mermaid / PlantUML 图表右上角自带悬浮缩放条、一键复制高清 PNG 与导出独立 SVG；
  - 原生异步图片/SVG 查看器支持透明棋盘格底纹切换；原生 PDFKit 支持 PDF 搜索、大纲导航与基础标注保存。
- **一键复制富文本（公众号 / 飞书 / 邮件即粘即发）与导出**：
  - 支持将当前 Markdown 预览一键转换为**智能白底高兼容内联样式富文本**（无论当前处于深色还是暖纸主题均自动适配白底编辑器，并将所有 Mermaid / PlantUML 矢量图自动超采样光栅化为 **2x 高清 PNG** 内嵌），直接粘贴到微信公众号、飞书文档或邮件即可完整保留排版（菜单同时提供「按当前主题配色复制富文本」备选）；
  - 支持导出 PDF（`⇧⌘E`）或保留当前主题样式的独立单文件 HTML。

### 5. 全量离线图表引擎（零网络依赖）
- **Mermaid**：流程图（`graph` / `flowchart` 含 `subgraph`）、时序图（含 `alt/else/opt/loop/par/note/autonumber`）、类图（`classDiagram`）、状态图（`stateDiagram` / `stateDiagram-v2`）、ER 图（`erDiagram`）、思维导图（`mindmap`）、甘特图（`gantt`）、时间线（`timeline`）、饼图（`pie`）、Git 分支图（`gitGraph`）、象限图（`quadrantChart`）、XY 折线/柱状图（`xychart-beta`）、用户旅程（`journey`）、看板（`kanban`）、桑基图（`sankey-beta`）、C4 与架构/块图等。
- **PlantUML**：泳道活动图（支持 `|泳道|`、`if/elseif/else/endif`、`while`、`repeat`、`fork/fork again/end fork`、`partition` 及中文标点兼容）、时序图（含分组框、注释与分隔线）、类图、状态图、组件/部署/包/对象图、用例图、C4-PlantUML、ER 鸦脚图、思维导图（`@startmindmap`）、WBS（`@startwbs`）、甘特图（`@startgantt`）、定时图、网络拓扑（`@startnwdiag`）以及 `@startjson` / `@startyaml`。

### 6. 高性能目录树、跨文档全文检索（`⇧⌘F`）与轻量源码微调
- **按需懒加载 + 扁平化虚拟列表**：独立 `SidebarStore` 驱动，打开大目录时仅加载顶层子项（毫秒级展示且无文件数截断），子目录按需展开，`LazyVStack` 虚拟行快速连点零卡顿。
- **文件名索引 + `⇧⌘F` 跨文档并发全文搜索**：后台自动建立最高 50,000 文件索引（自动忽略 `.git`、`node_modules`、`DerivedData` 等目录）；左侧搜索栏内置 **`文件名 | 全文`** 双模切换——按 `⌘P` 模糊秒开文件名，按 **`⇧⌘F`** 并发检索目录内所有文档的正文内容，结果按文件分组常驻左侧并展示行号与高亮摘要，方便连续点击多篇文档对比阅读。
- **轻量源码微调与保序格式化**：需要顺手改两句或整理格式时，按 `⌘1` / `⌘2` 即可切出原生 TextKit 1 编辑器（支持 `O(log N)` 行号栏 `⌥⌘L`、默认保持原键序的 JSON/XML/代码格式化 `⇧⌥F`、草稿粘贴 JSON/XML 自动识别树视图以及支持正则的 `⌘F` / `⌥⌘F` 查找替换）。
- **侧边栏文件操作与拖拽即开**：右键支持新建子文件夹、重命名、复制、复制路径/相对路径、在访达中显示及移到废纸篓；支持将任意文件或文件夹直接拖入窗口打开。

---

## 快速演示

仓库内置了一份包含 27 种 Mermaid 与 PlantUML 图表的全量演示文档，启动 `KView.app` 后直接拖入即可一次性体验所有渲染与缩放能力：

- 演示文档：[KView_Diagram_Showcase.md](KView_Diagram_Showcase.md)

### 演示片段 1：PlantUML 泳道活动图 + 并行分叉

````markdown
```plantuml
@startuml
|iDOMO|
start
:发一个 Task
采哪些模板 / 采多少 / 采到什么时候;
|终端 SDK|
:模板上线后，按 Task 抽样
拍下广告现在长什么样;
:按协议上报;
|iDOMO|
fork
  :视图树静态分析;
fork again
  :图像识别（二期）;
end fork
if (校验通过?) then (通过)
  :结束;
  stop
else (不通过)
  :告警推送;
  :修复，上线;
  end
endif
@enduml
```
````

### 演示片段 2：Mermaid 时序图（分组框 + 注释）

````markdown
```mermaid
sequenceDiagram
    autonumber
    participant U as 开发者
    participant App as KView
    participant FS as 本地磁盘
    U->>App: 打开目录
    App->>FS: 注册 FSEventStream 监听
    alt 文件无未保存修改
        FS-->>App: 推送变更事件
        App-->>U: 自动重载最新内容
    else 正在编辑中
        App-->>U: 保留当前草稿
    end
```
````

---

## 常用快捷键

| 功能 | 快捷键 | 说明 |
| :--- | :--- | :--- |
| 新建空标签 / 目录中新建文件 | `⌘T` / `⇧⌘N` | 新建草稿或在当前目录创建文件 |
| 打开文件 / 打开文件夹 | `⌘O` / `⇧⌘O` | 也支持直接拖拽到窗口 |
| 快速打开文件（按文件名） | `⌘P` | 全目录 50,000 文件模糊检索并秒切 |
| 跨文档全文搜索（按正文） | `⇧⌘F` | 左侧边栏并发检索目录内所有文档正文并定位到行 |
| 当前文档查找 / 替换 | `⌘F` / `⌥⌘F` | `⌘G` / `⇧⌘G` 上下跳转，支持大小写与正则 |
| 复制 AI 路径行号 / 含原文 | `⇧⌘C` / `⌥⇧⌘C` | 复制 `@相对路径#L起-L止`（或附带选中原文引用）发给 AI |
| 保存 / 另存为 | `⌘S` / `⇧⌘S` | 仅对有更改的文档生效 |
| 导出为 PDF | `⇧⌘E` | 导出当前预览（顶栏分享菜单另支持复制公众号/飞书富文本与导出 HTML） |
| 切换标签页 | `⇧⌘[` / `⇧⌘]` | 上一个 / 下一个标签页 |
| 关闭当前 / 关闭全部标签页 | `⌘W` / `⇧⌘W` | 未保存标签页自动弹出确认 |
| 代码 / 文档保序格式化 | `⇧⌥F` | 默认保持 JSON 原键序，支持 `⌘Z` 撤销 |
| 视图模式切换 | `⌘1` / `⌘2` / `⌘3` | 仅源码 / 双栏同步 / 纯预览（打开已有文件默认进 `⌘3`） |
| 预览行宽调节 | `⌘[` / `⌘]` / `⌘0` | 收窄 / 加宽 / 切换满宽（Markdown 默认 `960px` 居中） |
| 预览缩放 | `⌘+` / `⌘-` / `⌥⌘0` | 放大 / 缩小 / 重置 100%（支持 `⌘+滚轮` 与双指捏合） |
| 显示/隐藏侧边栏 | `⌘\` | 切换左侧目录树（支持拖拽设宽、双击复位） |
| 固定/收起右侧大纲 | `⌥⌘O` | 切换右侧悬浮大纲固定状态 |
| 显示/隐藏编辑器行号 | `⌥⌘L` | 切换 TextKit 独立行号栏 |
| 循环切换护眼主题 | `⇧⌘L` | 柔灰深色 / 柔白浅色 / 护眼暖纸循环切换并持久化 |

---

## 本地编译与安装

环境要求：macOS 13.0+，已安装 Xcode Command Line Tools（Swift 5+）。

```bash
./build_app.sh
```

执行后会在项目根目录生成可直接运行的 `KView.app`（内置 `kview` CLI 脚本）。如需安装到 `/Applications` 并自动配置终端 `kview` 命令，直接双击根目录下的 `安装KView.command`（或在应用菜单点击「`KView → 安装 'kview' 命令行工具…`」）：

```bash
kview .                        # 在 KView 中打开当前目录
kview README.md                # 直接以纯预览模式打开文档
kview Sources/Models.swift:42  # 打开代码只读配对预览并精准跳转到第 42 行
```

## 项目结构

```text
KView/
├── Sources/
│   ├── KViewApp.swift            # 应用入口、kview:// URL Scheme、CLI 安装器与全局菜单快捷键
│   ├── Models.swift              # AppState、预览优先默认态、标签页管理、行号/锚点跳转与 AI 引用组装
│   ├── ContentView.swift         # 统一极简顶栏、三态预览分栏工作区与外部变更跳转状态栏
│   ├── SidebarStore.swift        # 独立侧边栏状态仓库（按需懒加载、50,000 文件名索引与 ⇧⌘F 并发全文检索）
│   ├── SidebarView.swift         # 左侧目录树、「文件名 | 全文」双模检索列表与右键文件操作菜单
│   ├── FloatingOutlineView.swift # 右侧仿 Gemini 悬浮缩略大纲与悬停毛玻璃目录卡片
│   ├── QuickOpenView.swift       # ⌘P 全目录模糊快速打开面板
│   ├── DirectoryWatcher.swift    # FSEventStream + kqueue 实时目录监听
│   ├── DarkTextEditor.swift      # TextKit 1 轻编辑器、O(log N) 行号栏与查找高亮
│   ├── SyntaxHighlighter.swift   # 原生多语言语法高亮
│   ├── CodeFormatter.swift       # 保序 JSON/XML/代码/Markdown 格式化器
│   ├── MarkdownPreviewView.swift # WKWebView 渲染内核（离线 MathML、GitHub 警告框、Lightbox、AI Diff 微光、富文本复制）
│   ├── DiagramRenderers.swift    # 全量离线 27 种 Mermaid & PlantUML SVG 渲染引擎
│   ├── ImagePreviewView.swift    # 图片与 SVG 异步解码预览器（棋盘格底纹与手势缩放）
│   ├── PDFPreviewView.swift      # 原生 PDFKit 预览、搜索与标注视图
│   ├── FindReplaceBarView.swift  # 悬浮 IDE 查找替换栏
│   └── Theme.swift               # 柔灰深色 / 柔白浅色 / 护眼暖纸三套主题色板
├── Assets/                       # 矢量应用图标（AppIcon.svg / png）与 icns 渲染脚本
├── KView_Diagram_Showcase.md     # 27 种图表全量测试演示文档
├── build_app.sh                  # 一键编译打包脚本（生成 KView.app 与内置 kview CLI）
└── 安装KView.command             # 双击安装到「应用程序」并自动配置 kview 终端命令
```

---

## 版本更新记录

### v1.2.0
- **预览优先默认态**：打开已有 Markdown、JSON/XML 及普通代码文件默认进入 `⌘3` 纯预览（普通代码支持首尾括号/标签配对虚线视图）；Markdown 默认采用 `960px` 居中阅读行宽，节点树与代码自动满宽。
- **AI 高频 Markdown 语法补齐**：新增 YAML Frontmatter 可折叠元数据卡、多级嵌套列表、5 类 GitHub 警告框（`[!NOTE]` 等）、内置离线 TeX → 原生 MathML 数学公式、`==高亮==` 与双向跳转脚注 `[^1]`。
- **内链闭环与图片 Lightbox**：相对路径文档与 `#锚点` 直接在 KView 内打开/跳转；点击正文图片弹出毛玻璃 Lightbox 缩放浮层。
- **AI 实时伴侣能力**：外部改写热重载稳态锚定阅读视口并展示 ~2.5s Diff 微光（视口外变更在状态栏提供 `↑/↓ 跳到最新修改` 胶囊）；预览区右键与 `⇧⌘C` 一键复制 `@路径#L起-L止` AI 引用；新增 `kview` 终端 CLI（支持 `kview file:line`）。
- **跨文档全文检索（`⇧⌘F`）**：左侧边栏新增「`文件名 | 全文`」切换，并发检索目录内所有文档正文并按文件分组常驻对比。
- **公众号 / 飞书一键富文本复制**：支持一键复制智能白底高兼容内联样式富文本（含 Mermaid / PlantUML 自动 2x 高清 PNG 光栅化内嵌）。
- **护眼主题与稳定性修复**：内置柔灰深色 / 柔白浅色 / 护眼暖纸三套主题与右侧仿 Gemini 悬浮缩略大纲，修复护眼暖纸（Sepia）主题下图表对比度问题。

### v1.1.0
- 新增文档大纲、`⌘P` 全目录模糊快速打开、PDF / HTML / 高清 PNG / SVG 导出、原生 PDFKit 预览标注及 macOS 13+ 兼容编译。

### v1.0.0
- 初始版本发布：原生 macOS Markdown、JSON/XML 节点树、代码高亮格式化、图片预览与全量离线 Mermaid / PlantUML 渲染引擎。
