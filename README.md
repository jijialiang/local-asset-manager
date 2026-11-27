# 本地素材管理器（Local Asset Manager for macOS）

专为 macOS（macOS 14+ / Apple Silicon）打造的原生本地设计、影音与办公素材管理器，基于 **SwiftUI + AppKit + QuickLook + AVKit + CoreText + FSEvents + Spotlight** 开发。完全本地离线运行，**原地索引绝不复制或移动用户的原始文件**。

---

## 核心特性

### 1. 自动识别 16 大常用格式（支持拖动自定义排序与隐藏/恢复）
| 分类 | 支持扩展名 |
| --- | --- |
| **图片** | `jpg`, `jpeg`, `png`, `gif`, `webp`, `svg`, `heic`, `heif`, `tif`, `tiff`, `bmp`, `ico`, `raw`, `cr2`, `nef`, `arw` |
| **视频** | `mp4`, `mov`, `m4v`, `avi`, `mkv`, `webm`, `wmv`, `flv`, `ts`, `mts` |
| **音频** | `mp3`, `wav`, `aac`, `m4a`, `flac`, `ogg`, `aif`, `aiff`, `wma`, `opus`, `caf` |
| **字体** | `ttf`, `otf`, `ttc`, `woff`, `woff2`, `dfont` |
| **PSD** | `psd`, `psb` |
| **AI** | `ai`, `eps` |
| **C4D** | `c4d`, `lib4d` |
| **3D 模型** | `obj`, `fbx`, `glb`, `gltf`, `usdz`, `skp`, `blend`, `stl`, `3ds`, `dae`, `abc`, `hdr`, `exr` |
| **CAD** | `dwg`, `dxf` |
| **PDF** | `pdf` |
| **PPT** | `ppt`, `pptx`, `pps`, `ppsx`, `key` |
| **Excel** | `xls`, `xlsx`, `xlsm`, `xlsb`, `csv`, `numbers` |
| **Word** | `doc`, `docx`, `docm`, `dot`, `dotx`, `rtf`, `pages` |
| **文本** | `txt`, `md`, `markdown` |
| **思维导图** | `xmind`, `mm`, `opml` |
| **压缩包** | `zip`, `rar`, `7z`, `tar`, `gz`, `tgz`, `bz2`, `xz` |

- 左侧栏分类支持 **按住上下拖动自定义顺序**（持久化保存），也支持右键 **隐藏 / 一键恢复显示** 不常用分类。

### 2. 独立多素材库 + 严格原地索引
- 默认提供 **素材库 1**（`~/Documents/工作素材库`）与 **素材库 2**（`~/Documents/工作素材库2`），支持随时新建更多素材库，使用 `⌘1`～`⌘9` 秒切。
- **绝不复制或移动原文件**：点击「导入」或直接拖拽本地文件/文件夹进入窗口时，软件仅记录原始磁盘路径；支持跨素材库原地关联与一键清理失效链接。
- 基于 macOS 原生 **FSEvents** 实时监控关联目录，放入、修改、重命名或删除文件会自动同步刷新。

### 3. 文件名 + Spotlight 全文内容检索 & 时间排序
- 快捷键 `⌘F` 聚焦搜索框，支持空格多关键词即时过滤。
- 一键切换 **「文件名」** 与 **「含内容」** 模式：「含内容」复用 macOS 原生聚焦（Spotlight / `NSMetadataQuery`）检索 PPT、PDF、Word、Excel、AI、图片等文件内容，零额外磁盘扫描，并标记 `内容匹配` 徽章。
- 支持按 **修改时间 / 创建时间 / 添加时间 / 文件名 / 文件大小** 升降序排列，以及 **全部时间 / 今天 / 最近 7 天 / 最近 30 天** 快捷筛选。

### 4. 多格式原生交互预览 & 批量工作流
- **原生空格预览（QuickLook）**：选中任意文件按 `Space` 即刻调起系统 QuickLook（支持 PPT 翻页、PDF、PSD、AI、Excel 表格、3D USDZ 等），`↑`/`↓`/`←`/`→` 流畅切换。
- **右侧专业预览面板**：
  - 视频：原生 `AVPlayerView` 播放器（进度条、音量、全屏）
  - 音频：内置音频播放器（播放/暂停、进度拖动、时长）
  - 字体：CoreText 免安装实时试写，自由输入中英文并平滑调节字号
  - 文本：支持 UTF-8 / UTF-16 / GB18030 安全解码预览与一键复制完整正文
- **多选与高效操作**：支持 `⌘` 多选、`⇧` 连选、`⌘A` 全选、`⌘C` 复制文件对象（直接 `⌘V` 粘贴到微信/访达/PPT/设计软件）、`⌘E` 原地重命名，以及直接把素材卡片拖进 PS / AI / PPT / 访达等外部软件。

---

## 安装与使用

### 方式一：直接下载预编译版本（推荐）
1. 前往本仓库右侧的 **[Releases](../../releases)** 页面，下载最新的 `素材管理器-macOS-arm64-v1.0.0.zip`。
2. 解压后将 `素材管理器.app` 拖入 `/Applications`（应用程序）文件夹即可打开。
   > 注：预编译包使用本地 Ad-hoc 签名，首次打开如遇 macOS 提示“无法验证开发者”，在「系统设置 → 隐私与安全性」中点击「仍要打开」，或在终端执行 `xattr -dr com.apple.quarantine "/Applications/素材管理器.app"` 即可。

### 方式二：从源码一键编译安装
系统要求：macOS 14.0+、Xcode Command Line Tools（Swift 5.9+）。

```bash
git clone <本仓库地址>
cd local-asset-manager
chmod +x build_and_install.sh
./build_and_install.sh
```

脚本会自动完成 Release 编译、生成应用图标、Ad-hoc 本地签名并安装到 `/Applications/素材管理器.app`。

### 运行自动化校验测试
```bash
swift run AssetManagerVerify
```

---

## 项目结构

```text
local-asset-manager/
├── Package.swift
├── build_and_install.sh                # 一键 Release 编译、图标生成、签名与安装脚本
├── scripts/
│   └── generate_icon.swift             # 自动生成多分辨率 macOS AppIcon
└── Sources/
    ├── AssetManagerCore/               # 核心模型、扫描分类、原地重命名、FSEvents 与 Spotlight 检索
    ├── AssetManagerApp/                # SwiftUI + AppKit 原生桌面界面与多格式预览组件
    └── AssetManagerVerify/             # 101 项核心逻辑自动化校验套件
```

## License

[MIT](./LICENSE)
