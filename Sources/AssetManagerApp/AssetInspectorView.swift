import AppKit
import AVKit
import AssetManagerCore
import SwiftUI

/// 日期格式化工具（统一展示到分钟，便于核对时间排序）
enum DateDisplayFormatter {
    static let full: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return df
    }()

    static let compact: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "zh_CN")
        df.dateFormat = "yyyy/MM/dd HH:mm"
        return df
    }()

    static func durationString(_ seconds: TimeInterval) -> String {
        guard seconds > 0, seconds.isFinite else { return "--:--" }
        let total = Int(seconds.rounded())
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

/// 基于 AppKit AVPlayerView 的原生视频播放器（避免 macOS SwiftPM 下 _AVKit_SwiftUI 弱链接崩溃）
struct NativeVideoPlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        if nsView.player !== player {
            nsView.player?.pause()
            nsView.player = player
        }
    }

    static func dismantleNSView(_ nsView: AVPlayerView, coordinator: ()) {
        nsView.player?.pause()
        nsView.player = nil
    }
}

/// 音频内置播放预览器（支持播放/暂停、进度拖动与时长显示）
struct NativeAudioPlayerView: View {
    let url: URL
    let duration: TimeInterval
    let refreshKey: String

    @State private var player: AVPlayer? = nil
    @State private var isPlaying: Bool = false
    @State private var currentTime: TimeInterval = 0
    @State private var timeObserver: Any? = nil
    @State private var endObserver: NSObjectProtocol? = nil

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(AssetCategory.audio.tintColor.opacity(0.16))
                    Image(systemName: isPlaying ? "waveform" : "music.note")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(AssetCategory.audio.tintColor)
                }
                .frame(width: 56, height: 56)

                VStack(alignment: .leading, spacing: 4) {
                    Text(isPlaying ? "正在播放音频" : "音频预览")
                        .font(.subheadline.weight(.semibold))
                    Text("\(DateDisplayFormatter.durationString(currentTime)) / \(DateDisplayFormatter.durationString(duration))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(AssetCategory.audio.tintColor)
                }
                .buttonStyle(.plain)
                .help(isPlaying ? "暂停播放" : "播放音频")
            }

            if duration > 0 {
                Slider(
                    value: Binding(
                        get: { min(currentTime, duration) },
                        set: { newVal in
                            currentTime = newVal
                            let cm = CMTime(seconds: newVal, preferredTimescale: 600)
                            player?.seek(to: cm)
                        }
                    ),
                    in: 0...max(duration, 0.1)
                )
            }
        }
        .padding(14)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
        )
        .onAppear {
            setupPlayer()
        }
        .onChange(of: refreshKey) { _, _ in
            teardownPlayer()
            setupPlayer()
        }
        .onDisappear {
            teardownPlayer()
        }
    }

    private func setupPlayer() {
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        let obs = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            let sec = CMTimeGetSeconds(time)
            if sec.isFinite {
                MainActor.assumeIsolated {
                    currentTime = sec
                }
            }
        }
        let endObs = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                isPlaying = false
                let itemDur = CMTimeGetSeconds(item.duration)
                if itemDur.isFinite && itemDur > 0 {
                    currentTime = itemDur
                }
            }
        }
        self.player = p
        self.timeObserver = obs
        self.endObserver = endObs
        self.currentTime = 0
        self.isPlaying = false
    }

    private func teardownPlayer() {
        player?.pause()
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        if let endObs = endObserver {
            NotificationCenter.default.removeObserver(endObs)
        }
        timeObserver = nil
        endObserver = nil
        player = nil
        isPlaying = false
        currentTime = 0
    }

    private func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            let itemDur = player.currentItem.map { CMTimeGetSeconds($0.duration) } ?? 0
            let effectiveDuration = duration > 0 ? duration : (itemDur.isFinite ? itemDur : 0)
            if effectiveDuration > 0 && currentTime >= effectiveDuration - 0.2 {
                player.seek(to: .zero)
                currentTime = 0
            }
            player.play()
            isPlaying = true
        }
    }
}

/// 异步缩略图组件（网格与列表共用，自动取消过期任务，切换素材立即更新缓存或清旧图）
struct ThumbnailImageView: View {
    let item: AssetItem
    let targetSize: CGSize
    let contentMode: ContentMode

    @State private var image: NSImage?

    init(item: AssetItem, targetSize: CGSize, contentMode: ContentMode = .fill) {
        self.item = item
        self.targetSize = targetSize
        self.contentMode = contentMode
        _image = State(initialValue: ThumbnailService.shared.cachedThumbnail(for: item, targetSize: targetSize))
    }

    private var taskID: String {
        "\(item.id)|\(item.modificationDate.timeIntervalSinceReferenceDate)|\(item.fileSize)|\(Int(targetSize.width))x\(Int(targetSize.height))"
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ZStack {
                    item.category.tintColor.opacity(0.08)
                    Image(systemName: item.category.systemImage)
                        .font(.system(size: min(targetSize.width, targetSize.height) * 0.28, weight: .light))
                        .foregroundStyle(item.category.tintColor.opacity(0.75))
                }
            }
        }
        .task(id: taskID) {
            // 立即切换到新素材的缓存图或占位符，避免切换大 PSD/AI 时短暂残留上一张图
            let cached = ThumbnailService.shared.cachedThumbnail(for: item, targetSize: targetSize)
            if cached != nil || image != nil {
                image = cached
            }
            if cached != nil { return }
            let loaded = await ThumbnailService.shared.thumbnail(for: item, targetSize: targetSize)
            if !Task.isCancelled {
                image = loaded
            }
        }
    }
}

/// 右侧详情与多格式交互预览面板（支持视频播放、字体实时试写、图片分辨率、PSD/AI/PPT/Excel 预览）
struct AssetInspectorView: View {
    let item: AssetItem?
    @ObservedObject var viewModel: AppViewModel

    @State private var fontSampleText: String = "视觉设计与排版预览 2026\nAa Bb Cc 1234567890"
    @State private var fontPreviewSize: Double = 24
    @State private var fontMeta: FontFileMetadata? = nil
    @State private var imageSize: CGSize? = nil
    @State private var videoDuration: TimeInterval = 0
    @State private var videoDimensions: CGSize? = nil
    @State private var audioDuration: TimeInterval = 0
    @State private var textPreview: TextPreviewResult? = nil
    @State private var videoPlayer: AVPlayer? = nil

    private func refreshKey(for item: AssetItem) -> String {
        "\(item.id)|\(item.modificationDate.timeIntervalSinceReferenceDate)|\(item.fileSize)"
    }

    var body: some View {
        Group {
            if viewModel.selectedItems.count > 1 {
                multiSelectionInspector(items: viewModel.selectedItems)
            } else if let item {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        previewSection(for: item)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(item.category.displayName)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(item.category.tintColor.opacity(0.15))
                                    .foregroundStyle(item.category.tintColor)
                                    .clipShape(Capsule())

                                Text(".\(item.fileExtension.uppercased())")
                                    .font(.caption.monospaced().weight(.medium))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.secondary.opacity(0.12))
                                    .clipShape(Capsule())

                                Spacer()
                            }

                            HStack(alignment: .top, spacing: 6) {
                                Text(item.name)
                                    .font(.headline)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                Button {
                                    viewModel.renamingItem = item
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.caption.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .help("直接重命名此文件（⌘E）")
                            }
                        }

                        // 核心快捷操作按钮
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Button {
                                    viewModel.openItem(item)
                                } label: {
                                    Label(item.category == .font ? "在字体册中打开" : "打开文件", systemImage: "arrow.up.forward.app")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.regular)

                                Button {
                                    viewModel.quickLookSelected()
                                } label: {
                                    Label("空格预览", systemImage: "eye")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.regular)
                            }

                            HStack(spacing: 8) {
                                Button {
                                    viewModel.renamingItem = item
                                } label: {
                                    Label("重命名", systemImage: "pencil")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    viewModel.revealInFinder(item)
                                } label: {
                                    Label("访达显示", systemImage: "folder")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    viewModel.copyFileToPasteboard(item)
                                } label: {
                                    Label("复制文件", systemImage: "doc.on.doc")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        Divider()

                        // 文件详细属性
                        VStack(alignment: .leading, spacing: 8) {
                            Text("素材信息")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)

                            infoRow("文件大小", item.formattedSize)
                            if let imageSize {
                                infoRow("图片尺寸", "\(Int(imageSize.width)) × \(Int(imageSize.height)) px")
                            }
                            if item.category == .video {
                                infoRow("视频时长", DateDisplayFormatter.durationString(videoDuration))
                                if let vSize = videoDimensions {
                                    infoRow("视频分辨率", "\(Int(vSize.width)) × \(Int(vSize.height))")
                                }
                            }
                            if item.category == .audio {
                                infoRow("音频时长", DateDisplayFormatter.durationString(audioDuration))
                            }
                            if let fontMeta {
                                infoRow("字体家族", fontMeta.familyName)
                                infoRow("字重样式", fontMeta.styleName)
                            }
                            infoRow("修改时间", DateDisplayFormatter.full.string(from: item.modificationDate))
                            infoRow("创建时间", DateDisplayFormatter.full.string(from: item.creationDate))
                            infoRow("添加时间", DateDisplayFormatter.full.string(from: item.addedDate))
                            infoRow("索引方式", item.isDirectLink ? "原地关联原文件（未复制）" : "监控目录原地索引")
                            infoRow("原始目录", item.rootFolder.lastPathComponent)
                            infoRow("所在位置", item.relativeFolder.isEmpty ? "目录根层" : item.relativeFolder)

                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("原始完整路径")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button("复制路径") {
                                        viewModel.copyPath(item)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                }
                                Text(item.url.path)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.secondary.opacity(0.08))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        Divider()

                        VStack(spacing: 8) {
                            if item.isDirectLink {
                                Button {
                                    viewModel.unlinkItemFromActiveLibrary(item)
                                } label: {
                                    Label("从素材库移除（保留原文件）", systemImage: "link.badge.minus")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            Button(role: .destructive) {
                                viewModel.trashItem(item)
                            } label: {
                                Label("将原文件移到废纸篓", systemImage: "trash")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(16)
                    .background(NativeScrollerSuppressor())
                }
                .sleekScrollIndicator()
                .onAppear {
                    loadRichMetadata(for: item)
                }
                .onChange(of: refreshKey(for: item)) { _, _ in
                    videoPlayer?.pause()
                    videoPlayer = nil
                    loadRichMetadata(for: item)
                }
                .onDisappear {
                    videoPlayer?.pause()
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("选择任意素材查看详情")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("支持按空格键快速预览\n或双击直接用对应软件打开")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }

    /// 多选批量操作摘要面板
    private func multiSelectionInspector(items: [AssetItem]) -> some View {
        let totalSize = items.reduce(Int64(0)) { $0 + $1.fileSize }
        let formattedTotal = ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)
        let directLinked = items.filter(\.isDirectLink)
        let groupedCounts = AssetScanner.categoryCounts(for: items).filter { $0.value > 0 }

        return ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14)
                            .fill(Color.accentColor.opacity(0.12))
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(width: 72, height: 72)

                    Text("已选中 \(items.count) 项素材")
                        .font(.headline)
                    Text("合计大小：\(formattedTotal)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)

                // 分类构成
                VStack(alignment: .leading, spacing: 6) {
                    Text("选中构成")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(viewModel.categoryOrder.filter { (groupedCounts[$0] ?? 0) > 0 }) { cat in
                        HStack {
                            Image(systemName: cat.systemImage)
                                .foregroundStyle(cat.tintColor)
                                .frame(width: 16)
                            Text(cat.displayName)
                                .font(.caption)
                            Spacer()
                            Text("\(groupedCounts[cat] ?? 0) 项")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(10)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))

                // 批量快捷操作
                VStack(spacing: 8) {
                    Button {
                        viewModel.copyItemsToPasteboard(items)
                    } label: {
                        Label("复制全部 \(items.count) 个文件（可 ⌘V 粘贴）", systemImage: "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        viewModel.revealItemsInFinder(items)
                    } label: {
                        Label("在访达中同时选中显示", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        viewModel.copyPaths(items)
                    } label: {
                        Label("复制全部路径", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    if !viewModel.otherLibraries.isEmpty {
                        Menu {
                            ForEach(viewModel.otherLibraries) { target in
                                Button("关联到「\(target.name)」") {
                                    viewModel.linkItems(items, to: target)
                                }
                            }
                        } label: {
                            Label("批量关联到其他素材库（不复制）", systemImage: "books.vertical")
                                .frame(maxWidth: .infinity)
                        }
                        .menuStyle(.borderedButton)
                    }

                    if !directLinked.isEmpty {
                        Button {
                            viewModel.unlinkItemsFromActiveLibrary(directLinked)
                        } label: {
                            Label("移除 \(directLinked.count) 项单独关联（保留原文件）", systemImage: "link.badge.minus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                    }

                    Divider()

                    Button(role: .destructive) {
                        viewModel.trashItems(items)
                    } label: {
                        Label("批量移到废纸篓（\(items.count) 项）", systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button("取消多选") {
                        viewModel.clearMultiSelection()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            .padding(16)
            .background(NativeScrollerSuppressor())
        }
        .sleekScrollIndicator()
    }

    @ViewBuilder
    private func previewSection(for item: AssetItem) -> some View {
        switch item.category {
        case .video:
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.black)
                if let player = videoPlayer {
                    NativeVideoPlayerView(player: player)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                } else {
                    ThumbnailImageView(item: item, targetSize: CGSize(width: 480, height: 320), contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .frame(height: 210)

        case .audio:
            NativeAudioPlayerView(url: item.url, duration: audioDuration, refreshKey: refreshKey(for: item))

        case .text:
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.vertical, showsIndicators: false) {
                    Text(textDisplayString)
                        .font(.system(size: 12.5))
                        .foregroundStyle(textPreview?.isCopyable == false ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(NativeScrollerSuppressor())
                }
                .frame(height: 190)
                .sleekScrollIndicator()
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.secondary.opacity(0.18), lineWidth: 1)
                )

                if let textPreview, textPreview.isTruncated {
                    Text("仅预览前 16KB · 点击下方按钮可复制完整正文，或按空格查看全文")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if let textPreview, textPreview.isCopyable {
                    Button {
                        copyFullTextContent(for: item, preview: textPreview)
                    } label: {
                        Label(textPreview.isTruncated ? "复制完整文本内容" : "复制文本内容", systemImage: "doc.on.clipboard")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

        case .font:
            VStack(alignment: .leading, spacing: 10) {
                if let meta = fontMeta {
                    let nsFont = meta.nsFont(size: CGFloat(fontPreviewSize))
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(fontSampleText.isEmpty ? "请输入试写文字" : fontSampleText)
                            .font(Font(nsFont))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(NativeScrollerSuppressor())
                    }
                    .frame(height: 150)
                    .sleekScrollIndicator()
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                    )

                    TextField("输入任意中文/英文实时预览字体...", text: $fontSampleText)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)

                    HStack(spacing: 8) {
                        Text("字号 \(Int(fontPreviewSize))pt")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Slider(value: $fontPreviewSize, in: 14...54, step: 2)
                    }

                    Text("PostScript: \(meta.postScriptName)")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 8) {
                        ThumbnailImageView(item: item, targetSize: CGSize(width: 240, height: 180), contentMode: .fit)
                            .frame(height: 130)
                        Text("该网页字体格式（.\(item.fileExtension)）暂不支持直接系统渲染，可点击「访达显示」或直接拖拽使用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(12)
                    .background(Color.secondary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

        default:
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(nsColor: .windowBackgroundColor))
                ThumbnailImageView(item: item, targetSize: CGSize(width: 560, height: 420), contentMode: .fit)
                    .padding(6)
            }
            .frame(height: 215)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.secondary.opacity(0.16), lineWidth: 1)
            )
            .onTapGesture(count: 2) {
                viewModel.quickLookSelected()
            }
            .help("双击可调用系统 QuickLook 放大/翻页预览")
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 66, alignment: .leading)
            Text(value)
                .font(.caption)
                .monospacedDigit()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var textDisplayString: String {
        guard let textPreview else { return "正在读取文本预览..." }
        if let err = textPreview.errorMessage { return err }
        if textPreview.isEmpty { return "（空文档）" }
        return textPreview.content
    }

    private func copyFullTextContent(for item: AssetItem, preview: TextPreviewResult) {
        if !preview.isTruncated {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(preview.content, forType: .string)
            viewModel.showTemporaryStatus("已复制文本内容到剪贴板")
            return
        }
        let url = item.url
        let fallback = preview.content
        Task.detached(priority: .userInitiated) {
            let fullText = FolderOrganizer.readFullText(from: url) ?? fallback
            await MainActor.run {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(fullText, forType: .string)
                viewModel.showTemporaryStatus("已复制完整文本内容到剪贴板")
            }
        }
    }

    private func loadRichMetadata(for item: AssetItem) {
        fontMeta = nil
        imageSize = nil
        videoDuration = 0
        videoDimensions = nil
        audioDuration = 0
        textPreview = nil

        let expectedKey = refreshKey(for: item)

        switch item.category {
        case .image:
            let url = item.url
            Task.detached(priority: .userInitiated) {
                let sz = ThumbnailService.imagePixelSize(for: url)
                await MainActor.run {
                    if let current = self.item, self.refreshKey(for: current) == expectedKey {
                        self.imageSize = sz
                    }
                }
            }
        case .font:
            fontMeta = FontPreviewHelper.loadFontMetadata(at: item.url, size: CGFloat(fontPreviewSize))
        case .video:
            let url = item.url
            videoPlayer = AVPlayer(url: url)
            Task {
                let info = await ThumbnailService.videoInfo(for: url)
                await MainActor.run {
                    if let current = self.item, self.refreshKey(for: current) == expectedKey {
                        self.videoDuration = info.duration
                        self.videoDimensions = info.size
                    }
                }
            }
        case .audio:
            let url = item.url
            Task {
                let dur = await ThumbnailService.audioDuration(for: url)
                await MainActor.run {
                    if let current = self.item, self.refreshKey(for: current) == expectedKey {
                        self.audioDuration = dur
                    }
                }
            }
        case .text:
            let url = item.url
            Task.detached(priority: .userInitiated) {
                let preview = FolderOrganizer.readTextPreview(from: url)
                await MainActor.run {
                    if let current = self.item, self.refreshKey(for: current) == expectedKey {
                        self.textPreview = preview
                    }
                }
            }
        default:
            break
        }
    }
}
