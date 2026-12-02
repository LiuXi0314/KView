<p align="center">
  <img src="Assets/AppIcon.png" alt="KView App Icon" width="96" height="96" />
</p>

<h1 align="center">KView</h1>

<p align="center">
  <strong>v1.0.0</strong> · 极简原生 macOS 预览与轻编辑器（SwiftUI + AppKit + WKWebView）<br/>
  支持 Markdown、JSON / XML 节点树、多语言代码、图片 / SVG 以及全量离线 Mermaid &amp; PlantUML 图表渲染
</p>

## 完整功能清单

### 1. 极简界面与浏览器级多标签管理
- **38px 统一极简顶栏**：融合红绿灯、目录开关、多标签条、新建按钮、标签管理下拉菜单与高频工具按钮，视觉清爽专注内容。
- **深色 / 浅色双主题**：内置柔和 One Dark 深色与清透浅色两套配色，支持顶部栏一键切换或 `⇧⌘L`，偏好自动持久化。
- **浏览器级标签页管理**：支持标签右键菜单、`⌄` 下拉列表与「文件」菜单操作——关闭当前（`⌘W`）、关闭其他、关闭左侧、关闭右侧、关闭全部（`⇧⌘W`）、在 Finder 中显示、复制路径；关闭或退出（`⌘Q`）时自动检测未保存更改并提示。

### 2. 原生编辑器与代码格式化
- **全文件行号栏与实时高亮**：基于纯 TextKit 1 编辑器与独立行号栏，支持空白文档点击即编辑，覆盖 Swift、Python、JS/TS、JSON、HTML/CSS/XML、Java/Kotlin、Go、Rust、C/C++、Shell、YAML、SQL 等主流语言。
- **保序代码格式化（`⇧⌥F`）**：JSON 格式化默认**保留原有键顺序**（同时支持右键菜单或「格式」菜单按字母序排列）；支持 XML/HTML/Plist 缩进、多行字符串保护及 Markdown 排版整理；支持编辑区右键格式化，且全程可 `⌘Z` 撤销。
- **草稿智能识别**：在空白草稿中直接粘贴 JSON 或 XML 并格式化时，自动切换为对应结构化树视图。
- **IDE 级查找与批量替换**：悬浮查找替换栏（`⌘F` / `⌥⌘F` / `Esc`），支持 `Aa` 区分大小写、`.*` 正则、`1/N` 计数、`↑` / `↓`（`⇧⌘G` / `⌘G` / `⇧↩` / `↩`）循环跳转、单个替换与可撤销批量替换；跳转时在原文编辑器中居中滚动并高亮闪烁，同时与右侧预览/节点树联动定位。

### 3. 交互式预览、节点树与缩放
- **JSON / XML / Plist 节点树**：支持逐层展开/收起、全部展开/收起、树内搜索与跳转、悬停一键复制 JSONPath / XPath 到系统剪贴板。
- **首尾配对高亮与快速回溯**：在 JSON、XML 节点树及代码预览中，点击任意闭合尾部（`]`、`}`、`</tag>`）或起始行时，自动高亮对应的头部行、尾部行与中间纵向虚线，并在尾部显示「`↑ 定位到头部`」快捷跳转标签。
- **Markdown 排版与行宽调节**：支持单栏编辑 / 双栏同步 / 仅预览（`⌘1` / `⌘2` / `⌘3`）、本地相对路径图片加载，以及 `600px–2000px` 自定义行宽与一键满宽（`⌘[` / `⌘]` / `⌘0`）。
- **预览区整体缩放 + 单图独立缩放**：
  - 整体预览缩放（`50%–300%`，自动记忆）：支持顶部栏与状态栏弹窗调节、`⌘+` / `⌘-` / `⌥⌘0` 快捷键、预览区内 `⌘ + 滚轮` 以及触控板双指捏合（图片标签页同样适用）。
  - 单图独立缩放：每张 Mermaid / PlantUML 图表右上角自带 `−` / `100%` / `+` / `适配` 悬浮缩放条，大图可单独放大滚动查看，不影响正文排版。
- **图片与 SVG 预览**：支持 PNG / JPG / GIF / WebP / HEIC / ICO / TIFF / SVG，支持适应窗口、100% 原始尺寸与 20%–400% 自由缩放。

### 4. 全量离线图表引擎（零网络依赖）
- **Mermaid**：流程图（`graph` / `flowchart` 含 `subgraph`）、时序图（含 `alt/else/opt/loop/par/note/autonumber`）、类图（`classDiagram`）、状态图（`stateDiagram` / `stateDiagram-v2`）、ER 图（`erDiagram`）、思维导图（`mindmap`）、甘特图（`gantt`）、时间线（`timeline`）、饼图（`pie`）、Git 分支图（`gitGraph`）、象限图（`quadrantChart`）、XY 折线/柱状图（`xychart-beta`）、用户旅程（`journey`）、看板（`kanban`）、桑基图（`sankey-beta`）、C4 与架构/块图等。
- **PlantUML**：泳道活动图（支持 `|泳道|`、`if/elseif/else/endif`、`while`、`repeat`、`fork/fork again/end fork`、`partition` 及中文标点兼容）、时序图（含分组框、注释与分隔线）、类图、状态图、组件/部署/包/对象图、用例图、C4-PlantUML、ER 鸦脚图、思维导图（`@startmindmap`）、WBS（`@startwbs`）、甘特图（`@startgantt`）、定时图、网络拓扑（`@startnwdiag`）以及 `@startjson` / `@startyaml`。

### 5. 目录自动刷新与侧边栏文件操作
- **实时目录自动监听**：基于 macOS `FSEventStream` + `kqueue` + 窗口激活兜底监听，外部新建、删除、重命名文件时侧边栏自动同步，无需手动刷新；已打开且无未保存修改的文本、图片、SVG 标签页也会自动重载，不会覆盖正在编辑的草稿。
- **侧边栏右键菜单**：支持对文件和文件夹直接**复制**（写入系统文件剪贴板）、**复制路径**、**复制相对路径**、**复制文件名/文件夹名**以及**在 Finder 中显示**。
- **拖拽即开**：支持将任意文件或文件夹直接拖入窗口打开。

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
| 保存 / 另存为 | `⌘S` / `⇧⌘S` | 仅对有更改的文本文档生效 |
| 切换标签页 | `⇧⌘[` / `⇧⌘]` | 上一个 / 下一个标签页 |
| 关闭当前 / 关闭全部标签页 | `⌘W` / `⇧⌘W` | 未保存标签页自动弹出确认 |
| 查找 / 查找与替换 | `⌘F` / `⌥⌘F` | `⌘G` / `⇧⌘G` 上下跳转，`Esc` 关闭 |
| 代码 / 文档格式化 | `⇧⌥F` | 默认保持 JSON 原键序，支持 `⌘Z` 撤销 |
| 布局切换 | `⌘1` / `⌘2` / `⌘3` | 仅编辑 / 双栏同步 / 仅预览 |
| 预览行宽调节 | `⌘[` / `⌘]` / `⌘0` | 收窄 / 加宽 / 切换满宽 |
| 预览缩放 | `⌘+` / `⌘-` / `⌥⌘0` | 放大 / 缩小 / 重置 100%（亦支持 `⌘+滚轮` 与双指捏合） |
| 显示/隐藏侧边栏 | `⌘\` | 切换左侧目录树 |
| 切换深色 / 浅色模式 | `⇧⌘L` | 实时切换并持久化 |

---

## 本地编译与安装

环境要求：macOS 13.0+，已安装 Xcode Command Line Tools（Swift 5+）。

```bash
./build_app.sh
```

执行后会在项目根目录生成可直接运行的 `KView.app`。如需安装到 `/Applications`，直接双击根目录下的 `安装KView.command` 即可自动覆盖安装并启动。

## 项目结构

```text
KView/
├── Sources/
│   ├── KViewApp.swift            # 应用入口、窗口配置与全局菜单快捷键
│   ├── Models.swift              # AppState、标签页管理、查找替换与缩放状态
│   ├── ContentView.swift         # 统一极简顶栏、分栏工作区与状态栏
│   ├── SidebarView.swift         # 左侧目录树与右键文件操作菜单
│   ├── DirectoryWatcher.swift    # FSEventStream + kqueue 实时目录监听
│   ├── DarkTextEditor.swift      # TextKit 1 编辑器、独立行号栏与查找高亮
│   ├── SyntaxHighlighter.swift   # 原生多语言语法高亮
│   ├── CodeFormatter.swift       # 保序 JSON/XML/代码/Markdown 格式化器
│   ├── MarkdownPreviewView.swift # WKWebView 预览、节点树、配对高亮与手势缩放
│   ├── DiagramRenderers.swift    # 全量离线 Mermaid & PlantUML SVG 渲染引擎
│   ├── ImagePreviewView.swift    # 图片与 SVG 缓存预览器
│   ├── FindReplaceBarView.swift  # 悬浮 IDE 查找替换栏
│   └── Theme.swift               # 深色 / 浅色双主题色板
├── Assets/                       # 矢量应用图标与 icns 渲染脚本
├── KView_Diagram_Showcase.md     # 27 种图表全量测试演示文档
├── build_app.sh                  # 一键编译打包脚本
└── 安装KView.command             # 双击安装到「应用程序」
```
