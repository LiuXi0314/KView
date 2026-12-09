# KView 全量图表渲染测试集（Mermaid & PlantUML）

> 打开本文件后可同时测试：**整体预览缩放**（`⌘+` / `⌘-` / `⌥⌘0` / `⌘+滚轮` / 触控板双指捏合）、**单图独立缩放**（悬停图表右上角 `−` / `100%` / `+` / `适配`）以及**三套护眼主题切换**（柔灰深色 / 柔白浅色 / 护眼暖纸，`⇧⌘L`）。

---

## 一、Mermaid 图表

### 1. 流程图（Flowchart + Subgraph）

```mermaid
flowchart LR
    subgraph Client[客户端层]
        A([用户打开文档]) --> B[读取本地文件]
    end
    subgraph Engine[KView 引擎]
        B --> C{文件类型}
        C -->|Markdown| D[离线渲染与图表解析]
        C -->|JSON / XML| E[交互式节点树]
        D -.实时同步.-> F[WKWebView 预览]
        E --> F
    end
```

### 2. 时序图（Sequence + alt / else / note / autonumber）

```mermaid
sequenceDiagram
    autonumber
    participant U as 开发者
    participant App as KView
    participant FS as 本地磁盘

    U->>App: 打开目录 / 拖入文件
    App->>FS: 注册 FSEventStream 监听
    FS-->>App: 返回文件列表
    Note over App,FS: 外部变更后 200ms 防抖自动刷新
    alt 文件无未保存修改
        FS-->>App: 推送变更事件
        App-->>U: 自动重载最新内容
    else 正在编辑中
        App-->>U: 保留当前草稿，不覆盖编辑区
    end
```

### 3. 类图（Class Diagram）

```mermaid
classDiagram
    class DocumentTab {
        +UUID id
        +URL fileURL
        +FileKind fileKind
        +String text
        +Bool isDirty
    }
    class AppState {
        +Array~DocumentTab~ tabs
        +Double previewZoom
        +openFile(url) Void
        +zoomInPreview() Void
    }
    class DirectoryWatcher {
        +URL url
        +start() Void
        +stop() Void
    }
    AppState *-- DocumentTab : manages
    AppState --> DirectoryWatcher : observes
```

### 4. 状态图（State Diagram v2）

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Editing : 输入内容
    state Editing {
        Typing --> Highlighting : 实时高亮
        Highlighting --> Formatting : ⇧⌥F
    }
    Editing --> Saved : ⌘S
    Saved --> Idle : 关闭标签
    Saved --> [*]
```

### 5. 实体关系图（ER Diagram）

```mermaid
erDiagram
    WORKSPACE ||--o{ DOCUMENT : contains
    DOCUMENT ||--o{ TAB : opens_in
    DOCUMENT {
        string path PK
        string fileKind
        datetime updatedAt
    }
    WORKSPACE {
        string rootPath PK
        boolean autoRefresh
    }
    TAB {
        uuid id PK
        boolean isDirty
    }
```

### 6. 思维导图（Mindmap）

```mermaid
mindmap
  root((KView))
    编辑器
      行号栏
      语法高亮
      IDE 查找替换
    预览视图
      Markdown 排版
      JSON/XML 树视图
      整体与单图缩放
    图表引擎
      Mermaid 全系
      PlantUML 全系
```

### 7. 甘特图（Gantt）

```mermaid
gantt
    title KView 迭代排期
    dateFormat YYYY-MM-DD
    section 核心能力
    编辑器与多标签页 :done, a1, 2026-11-27, 2d
    查找替换与自动刷新 :done, a2, after a1, 2d
    section 图表与体验
    全量图表引擎 :active, b1, after a2, 2d
    预览缩放与打磨 :crit, b2, after b1, 1d
```

### 8. 时间线（Timeline）

```mermaid
timeline
    title KView 演进脉络
    v0.1 : 原生双栏 Markdown : 深浅双主题
    v0.2 : JSON/XML 节点树 : 保序格式化
    v0.3 : IDE 查找替换 : 目录自动刷新
    v1.0 : 全量 Mermaid/PlantUML : 整体与单图缩放
```

### 9. 饼图（Pie）

```mermaid
pie title 代码模块占比
    "SwiftUI & AppKit" : 48
    "离线图表渲染器" : 32
    "语法高亮与格式化" : 20
```

### 10. Git 分支图（GitGraph）

```mermaid
gitGraph
    commit id: "init"
    branch feat/tabs
    commit id: "browser-tabs"
    checkout main
    merge feat/tabs
    branch feat/diagrams
    commit id: "puml-activity"
    commit id: "all-diagrams"
    checkout main
    merge feat/diagrams tag: "v1.0"
```

### 11. 象限图（Quadrant Chart）

```mermaid
quadrantChart
    title 功能优先级评估
    x-axis 实现成本低 --> 实现成本高
    y-axis 用户价值低 --> 用户价值高
    quadrant-1 战略投入
    quadrant-2 优先落地
    quadrant-3 暂缓观察
    quadrant-4 谨慎评估
    目录自动刷新: [0.25, 0.88]
    预览缩放: [0.22, 0.82]
    全量离线图表: [0.68, 0.92]
    插件系统: [0.85, 0.45]
```

### 12. XY 柱状/折线图（XY Chart）

```mermaid
xychart-beta
    title 渲染耗时与支持图表数趋势
    x-axis [v0.1, v0.2, v0.3, v1.0]
    bar [2, 4, 6, 23]
    line [5, 7, 9, 25]
```

### 13. 用户旅程（User Journey）

```mermaid
journey
    title 文档审阅体验
    section 打开与浏览
      拖入文件夹: 5: 开发者
      侧边栏右键复制路径: 5: 开发者
    section 深度阅读
      放大复杂 UML 图表: 5: 开发者
      查找并跳转关键字: 4: 开发者
```

### 14. 看板（Kanban）

```mermaid
kanban
  待规划
    导出 PDF
    自定义快捷键
  进行中
    图表渲染测试
  已完成
    自动刷新目录
    预览放大缩小
```

### 15. 桑基图（Sankey）

```mermaid
sankey-beta
    Markdown 文档,代码块解析,40
    Markdown 文档,图表渲染,60
    图表渲染,Mermaid SVG,35
    图表渲染,PlantUML SVG,25
```

---

## 二、PlantUML 图表

### 16. 泳道活动图（Activity + 泳道 + 分支 + 并行 Fork）

```plantuml
@startuml
skinparam defaultFontName "PingFang SC"
skinparam shadowing false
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
  :回到第一步
  新发一个 Task 重新采 (Loop);
  end
endif
@enduml
```

### 17. PlantUML 时序图（Sequence + 分隔线 + group / alt / note）

```plantuml
@startuml
autonumber
actor "开发者" as dev
participant "KView" as app
database "本地文件" as fs

== 启动与加载 ==
dev -> app : 打开 Markdown
app -> fs : 读取 UTF-8 内容
fs --> app : 返回文本
note right of app : 离线生成 SVG，无需联网
alt 包含图表块
  app -> app : 路由到对应 SVG 渲染器
else 普通代码块
  app -> app : 语法高亮并支持括号配对
end
@enduml
```

### 18. PlantUML 类图（Class Diagram）

```plantuml
@startuml
interface Renderer {
  +render(code: String): SVG
}
abstract class BaseDiagram {
  #String badge
  +wrapZoomToolbar(): HTML
}
class ActivityRenderer {
  +parseSwimlanes()
}
class ComponentRenderer {
  +layoutContainers()
}
Renderer <|.. BaseDiagram
BaseDiagram <|-- ActivityRenderer
BaseDiagram <|-- ComponentRenderer
@enduml
```

### 19. PlantUML 状态图（State Diagram）

```plantuml
@startuml
[*] --> Draft
state "编辑中" as Draft
state "已校验" as Validated
Draft --> Validated : 语法检查通过
Validated --> Published : 推送 Git
Published --> [*]
@enduml
```

### 20. PlantUML 组件与部署图（Component / Deployment）

```plantuml
@startuml
package "KView.app" {
  [SwiftUI Shell] --> [DarkTextEditor]
  [SwiftUI Shell] --> [MarkdownPreviewView]
  [MarkdownPreviewView] --> [DiagramRenderers]
}
database "UserDefaults" as prefs
[SwiftUI Shell] --> prefs : 持久化主题与缩放
@enduml
```

### 21. PlantUML 用例图（Use Case）

```plantuml
@startuml
actor "开发者" as Dev
rectangle "KView 编辑器" {
  usecase (预览 Markdown & UML) as UC1
  usecase (展开/收起 JSON 节点树) as UC2
  usecase (查找与批量替换) as UC3
}
Dev --> UC1
Dev --> UC2
Dev --> UC3
@enduml
```

### 22. PlantUML C4 架构图

```plantuml
@startuml
Person(dev, "macOS 开发者")
System_Boundary(kview, "KView 本地桌面应用") {
  Container(ui, "SwiftUI 界面层")
  Container(preview, "WKWebView 预览引擎")
}
System_Ext(fs, "macOS 文件系统")
Rel(dev, ui, "编辑与缩放查看")
Rel(ui, preview, "实时渲染同步")
Rel(ui, fs, "FSEventStream 监听")
@enduml
```

### 23. PlantUML 思维导图（@startmindmap）与 WBS（@startwbs）

```plantuml
@startmindmap
* K 系列工具
** KView
*** Markdown 预览
*** JSON / XML 节点树
*** 离线图表引擎
** 未来规划
*** 更多原生轻量工具
@endmindmap
```

### 24. PlantUML 甘特图（@startgantt）

```plantuml
@startgantt
[需求分析与架构] lasts 2 days
then [核心编码实现] lasts 4 days
then [回归测试与打包] lasts 1 days
@endgantt
```

### 25. PlantUML 定时图（Timing Diagram）

```plantuml
@startuml
robust "编辑器状态" as Editor
concise "监听服务" as Watcher
@0
Editor is Idle
Watcher is Watching
@20
Editor is Typing
@50
Editor is Saved
Watcher is Debouncing
@70
Watcher is Watching
@enduml
```

### 26. PlantUML 网络拓扑图（@startnwdiag）

```plantuml
@startnwdiag
network frontend {
  cdn01;
  gateway01;
}
network backend {
  api01;
  api02;
  worker01;
}
@endnwdiag
```

### 27. PlantUML JSON 可视化（@startjson）

```plantuml
@startjson
{
  "app": "KView",
  "bundleId": "com.kzy.kview",
  "features": {
    "autoRefresh": true,
    "previewZoom": "50% - 300%",
    "diagrams": ["Mermaid", "PlantUML"]
  }
}
@endjson
```
