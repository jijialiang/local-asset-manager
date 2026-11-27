import Foundation

/// 素材自动分类枚举：覆盖 16 大常用视觉、空间、三维与办公素材格式
public enum AssetCategory: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case image
    case video
    case audio
    case font
    case psd
    case ai
    case c4d
    case model3d
    case cad
    case pdf
    case ppt
    case excel
    case word
    case text
    case mindmap
    case archive

    public var id: String { rawValue }

    /// 界面显示名称
    public var displayName: String {
        switch self {
        case .image: return "图片"
        case .video: return "视频"
        case .audio: return "音频"
        case .font: return "字体"
        case .psd: return "PSD"
        case .ai: return "AI"
        case .c4d: return "C4D"
        case .model3d: return "3D 模型"
        case .cad: return "CAD"
        case .pdf: return "PDF"
        case .ppt: return "PPT"
        case .excel: return "Excel"
        case .word: return "Word"
        case .text: return "文本"
        case .mindmap: return "思维导图"
        case .archive: return "压缩包"
        }
    }

    /// 分类文件夹名
    public var folderName: String {
        displayName
    }

    /// SF Symbol 图标名
    public var systemImage: String {
        switch self {
        case .image: return "photo.on.rectangle"
        case .video: return "film"
        case .audio: return "waveform"
        case .font: return "textformat"
        case .psd: return "square.stack.3d.up"
        case .ai: return "beziercurve"
        case .c4d: return "cube.transparent"
        case .model3d: return "cube"
        case .cad: return "ruler"
        case .pdf: return "doc.richtext"
        case .ppt: return "play.rectangle"
        case .excel: return "tablecells"
        case .word: return "doc.text"
        case .text: return "note.text"
        case .mindmap: return "point.3.connected.trianglepath.dotted"
        case .archive: return "doc.zipper"
        }
    }

    /// 支持的文件扩展名（小写，不含点）
    public var supportedExtensions: Set<String> {
        switch self {
        case .image:
            return ["jpg", "jpeg", "png", "gif", "webp", "svg", "heic", "heif", "tif", "tiff", "bmp", "ico", "raw", "cr2", "nef", "arw"]
        case .video:
            return ["mp4", "mov", "m4v", "avi", "mkv", "webm", "wmv", "flv", "ts", "mts"]
        case .audio:
            return ["mp3", "wav", "aac", "m4a", "flac", "ogg", "aif", "aiff", "wma", "opus", "caf"]
        case .font:
            return ["ttf", "otf", "ttc", "woff", "woff2", "dfont"]
        case .psd:
            return ["psd", "psb"]
        case .ai:
            return ["ai", "eps"]
        case .c4d:
            return ["c4d", "lib4d"]
        case .model3d:
            return ["obj", "fbx", "glb", "gltf", "usdz", "skp", "blend", "stl", "3ds", "dae", "abc", "hdr", "exr"]
        case .cad:
            return ["dwg", "dxf"]
        case .pdf:
            return ["pdf"]
        case .ppt:
            return ["ppt", "pptx", "pps", "ppsx", "key"]
        case .excel:
            return ["xls", "xlsx", "xlsm", "xlsb", "csv", "numbers"]
        case .word:
            return ["doc", "docx", "docm", "dot", "dotx", "rtf", "pages"]
        case .text:
            return ["txt", "md", "markdown"]
        case .mindmap:
            return ["xmind", "mm", "opml"]
        case .archive:
            return ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz"]
        }
    }

    /// 根据文件扩展名自动识别分类
    public static func classify(fileExtension ext: String) -> AssetCategory? {
        let lower = ext.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        guard !lower.isEmpty else { return nil }
        for category in AssetCategory.allCases {
            if category.supportedExtensions.contains(lower) {
                return category
            }
        }
        return nil
    }

    /// 根据 URL 自动识别分类
    public static func classify(url: URL) -> AssetCategory? {
        classify(fileExtension: url.pathExtension)
    }

    /// 规范化自定义分类顺序：保留用户拖动顺序，自动去重并补齐新增的默认分类
    public static func normalizedOrder(from savedRawValues: [String]?) -> [AssetCategory] {
        var result: [AssetCategory] = []
        var seen = Set<AssetCategory>()
        if let savedRawValues {
            for raw in savedRawValues {
                if let cat = AssetCategory(rawValue: raw), seen.insert(cat).inserted {
                    result.append(cat)
                }
            }
        }
        for cat in AssetCategory.allCases where seen.insert(cat).inserted {
            result.append(cat)
        }
        return result
    }
}

/// 搜索范围模式（仅搜文件名 / 同时复用系统 Spotlight 搜文件内容）
public enum SearchScopeMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case filenameOnly
    case filenameAndContent

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .filenameOnly: return "文件名"
        case .filenameAndContent: return "含内容"
        }
    }
}

/// 排序字段
public enum SortField: String, CaseIterable, Identifiable, Codable, Sendable {
    case modificationDate
    case creationDate
    case addedDate
    case name
    case fileSize

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .modificationDate: return "修改时间"
        case .creationDate: return "创建时间"
        case .addedDate: return "添加时间"
        case .name: return "文件名"
        case .fileSize: return "文件大小"
        }
    }
}

/// 排序方向
public enum AssetSortOrder: String, CaseIterable, Identifiable, Codable, Sendable {
    case descending
    case ascending

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .descending: return "降序（最新在前）"
        case .ascending: return "升序（最早在前）"
        }
    }
}

/// 时间范围筛选
public enum TimeFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case today
    case last7Days
    case last30Days

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "全部时间"
        case .today: return "今天"
        case .last7Days: return "最近 7 天"
        case .last30Days: return "最近 30 天"
        }
    }

    public var systemImage: String {
        switch self {
        case .all: return "clock"
        case .today: return "sun.max"
        case .last7Days: return "calendar"
        case .last30Days: return "calendar.badge.clock"
        }
    }

    /// 判断给定日期是否满足时间范围
    public func matches(_ date: Date, relativeTo now: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch self {
        case .all:
            return true
        case .today:
            return calendar.isDate(date, inSameDayAs: now)
        case .last7Days:
            guard let cutoff = calendar.date(byAdding: .day, value: -7, to: now) else { return true }
            return date >= cutoff
        case .last30Days:
            guard let cutoff = calendar.date(byAdding: .day, value: -30, to: now) else { return true }
            return date >= cutoff
        }
    }
}

/// 单条本地素材元数据（始终指向文件在磁盘上的原始路径，不复制原文件）
public struct AssetItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let name: String
    public let fileExtension: String
    public let category: AssetCategory
    public let fileSize: Int64
    public let modificationDate: Date
    public let creationDate: Date
    public let addedDate: Date
    public let rootFolder: URL
    public let relativeFolder: String
    /// 是否通过「单独导入文件」直接原地关联进来
    public let isDirectLink: Bool

    public init(
        url: URL,
        name: String,
        fileExtension: String,
        category: AssetCategory,
        fileSize: Int64,
        modificationDate: Date,
        creationDate: Date,
        addedDate: Date,
        rootFolder: URL,
        relativeFolder: String,
        isDirectLink: Bool = false
    ) {
        self.id = url.standardizedFileURL.path
        self.url = url.standardizedFileURL
        self.name = name
        self.fileExtension = fileExtension.lowercased()
        self.category = category
        self.fileSize = fileSize
        self.modificationDate = modificationDate
        self.creationDate = creationDate
        self.addedDate = addedDate
        self.rootFolder = rootFolder.standardizedFileURL
        self.relativeFolder = relativeFolder
        self.isDirectLink = isDirectLink
    }

    /// 用于显示当前排序所对应的时间
    public func relevantDate(for sortField: SortField) -> Date {
        switch sortField {
        case .creationDate: return creationDate
        case .addedDate: return addedDate
        case .modificationDate, .name, .fileSize: return modificationDate
        }
    }

    /// 格式化文件大小字符串
    public var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

/// 独立素材库配置：原地监控文件夹与原地关联单个文件，绝不复制或移动用户的原始素材
public struct AssetLibrary: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    /// 监控的本地文件夹路径列表（文件原地保留，放入即可自动分类）
    public var watchedFolderPaths: [String]
    /// 单独导入关联的文件原路径列表（文件原地保留，不复制到软件目录）
    public var linkedFilePaths: [String]

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case watchedFolderPaths
        case linkedFilePaths
        case folderPath // 兼容旧版单目录配置字段
    }

    public init(
        id: UUID = UUID(),
        name: String,
        watchedFolderPaths: [String] = [],
        linkedFilePaths: [String] = []
    ) {
        self.id = id
        self.name = name
        self.watchedFolderPaths = Self.deduplicate(watchedFolderPaths)
        self.linkedFilePaths = Self.deduplicate(linkedFilePaths)
    }

    public init(
        id: UUID = UUID(),
        name: String,
        folderPath: String
    ) {
        self.init(id: id, name: name, watchedFolderPaths: [folderPath], linkedFilePaths: [])
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decode(String.self, forKey: .name)

        if let multi = try container.decodeIfPresent([String].self, forKey: .watchedFolderPaths) {
            watchedFolderPaths = Self.deduplicate(multi)
        } else if let legacySingle = try container.decodeIfPresent(String.self, forKey: .folderPath), !legacySingle.isEmpty {
            watchedFolderPaths = Self.deduplicate([legacySingle])
        } else {
            watchedFolderPaths = []
        }

        let linked = try container.decodeIfPresent([String].self, forKey: .linkedFilePaths) ?? []
        linkedFilePaths = Self.deduplicate(linked)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(watchedFolderPaths, forKey: .watchedFolderPaths)
        try container.encode(linkedFilePaths, forKey: .linkedFilePaths)
    }

    public var watchedFolderURLs: [URL] {
        watchedFolderPaths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    public var linkedFileURLs: [URL] {
        linkedFilePaths.map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    /// 主目录（第一个监控文件夹，供快捷在访达中打开）
    public var primaryFolderURL: URL? {
        watchedFolderURLs.first
    }

    /// 需要 FSEvents 监听的所有目录（包含监控目录以及单独关联文件的父目录）
    public var allDirectoriesToWatch: [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for url in watchedFolderURLs {
            let p = url.standardizedFileURL.path
            if seen.insert(p).inserted {
                result.append(url)
            }
        }
        for fileURL in linkedFileURLs {
            let parent = fileURL.deletingLastPathComponent().standardizedFileURL
            let p = parent.path
            if seen.insert(p).inserted {
                result.append(parent)
            }
        }
        return result
    }

    private static func deduplicate(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in paths where !raw.isEmpty {
            let std = URL(fileURLWithPath: raw).standardizedFileURL.path
            if seen.insert(std).inserted {
                out.append(std)
            }
        }
        return out
    }
}
