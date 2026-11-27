import Foundation

/// 文本预览读取结果（将干净正文与截断/空文档/错误状态分离，避免复制时混入提示尾注）
public struct TextPreviewResult: Sendable, Equatable {
    public let content: String
    public let isTruncated: Bool
    public let isEmpty: Bool
    public let errorMessage: String?

    public init(content: String, isTruncated: Bool, isEmpty: Bool, errorMessage: String? = nil) {
        self.content = content
        self.isTruncated = isTruncated
        self.isEmpty = isEmpty
        self.errorMessage = errorMessage
    }

    public var isCopyable: Bool {
        !isEmpty && errorMessage == nil && !content.isEmpty
    }
}

/// 负责初始化默认目录、原地安全重命名文件、路径归属判断与安全文本预览读取（绝不复制或移动用户原文件）
public enum FolderOrganizer {
    /// 文件重命名错误类型
    public enum RenameError: LocalizedError, Sendable, Equatable {
        case emptyName
        case invalidCharacters
        case hiddenOrInvalidName
        case unchanged
        case alreadyExists(String)

        public var errorDescription: String? {
            switch self {
            case .emptyName:
                return "文件名不能为空"
            case .invalidCharacters:
                return "文件名不能包含斜杠（/）或冒号（:）"
            case .hiddenOrInvalidName:
                return "文件名不能以点号（.）开头，也不能为 . 或 .."
            case .unchanged:
                return "新文件名与原文件名相同"
            case .alreadyExists(let name):
                return "同一文件夹下已存在「\(name)」，请更换其他名称"
            }
        }
    }

    /// 首次启动初始化默认空素材库目录时创建分类子文件夹
    public static func ensureCategorySubfolders(in rootURL: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: rootURL.path) {
            try fm.createDirectory(at: rootURL, withIntermediateDirectories: true)
        }
        for category in AssetCategory.allCases {
            let folder = rootURL.appendingPathComponent(category.folderName, isDirectory: true)
            if !fm.fileExists(atPath: folder.path) {
                try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            }
        }
    }

    /// 在原位置直接重命名文件（不移动目录、不复制文件，自动校验合法性、隐藏点文件与重名冲突）
    public static func renameFile(at sourceURL: URL, toNewFileName rawNewName: String) throws -> URL {
        let trimmed = rawNewName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw RenameError.emptyName
        }
        if trimmed.contains("/") || trimmed.contains(":") {
            throw RenameError.invalidCharacters
        }
        if trimmed == "." || trimmed == ".." || trimmed.hasPrefix(".") {
            throw RenameError.hiddenOrInvalidName
        }

        let stdSource = sourceURL.standardizedFileURL
        let currentName = stdSource.lastPathComponent
        if trimmed == currentName {
            throw RenameError.unchanged
        }

        let parentDir = stdSource.deletingLastPathComponent()
        let destination = parentDir.appendingPathComponent(trimmed).standardizedFileURL

        let fm = FileManager.default
        let isCaseOnlyChange = currentName.lowercased() == trimmed.lowercased()
        if !isCaseOnlyChange && fm.fileExists(atPath: destination.path) {
            throw RenameError.alreadyExists(trimmed)
        }

        try fm.moveItem(at: stdSource, to: destination)
        return destination
    }

    /// 判断某个文件是否已经位于给定监控文件夹集合内部（解析符号链接，避免重复单独关联）
    public static func isFile(_ fileURL: URL, insideAnyOf folderPaths: [String]) -> Bool {
        let canonicalFile = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
        for rawFolder in folderPaths where !rawFolder.isEmpty {
            let canonicalFolder = URL(fileURLWithPath: rawFolder).standardizedFileURL.resolvingSymlinksInPath().path
            let prefix = canonicalFolder.hasSuffix("/") ? canonicalFolder : canonicalFolder + "/"
            if canonicalFile.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    /// 安全将当前用户家目录前缀缩写为 `~`（仅匹配完整目录边界，避免 `/Users/alex` 误替换 `/Users/alexander`）
    public static func abbreviatingHomePath(_ path: String, homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path) -> String {
        let normalizedHome = homeDirectory.hasSuffix("/") && homeDirectory.count > 1
            ? String(homeDirectory.dropLast())
            : homeDirectory
        if path == normalizedHome {
            return "~"
        }
        if path.hasPrefix(normalizedHome + "/") {
            return "~/" + String(path.dropFirst(normalizedHome.count + 1))
        }
        return path
    }

    /// 结构化读取文本文件头部预览（分离干净正文与截断/空文档/错误状态）
    public static func readTextPreview(from url: URL, maxBytes: Int = 16_384) -> TextPreviewResult {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return TextPreviewResult(content: "", isTruncated: false, isEmpty: false, errorMessage: "无法读取该文本文件")
        }
        defer { try? handle.close() }

        // 多读 1 字节用于判断文件是否超过 maxBytes
        let rawData = (try? handle.read(upToCount: maxBytes + 1)) ?? Data()
        if rawData.isEmpty {
            return TextPreviewResult(content: "", isTruncated: false, isEmpty: true, errorMessage: nil)
        }

        let truncated = rawData.count > maxBytes
        let slice = truncated ? Data(rawData.prefix(maxBytes)) : rawData
        let decoded = decodeCleanText(slice, truncated: truncated)
        return TextPreviewResult(content: decoded, isTruncated: truncated, isEmpty: false, errorMessage: nil)
    }

    /// 读取干净的完整文本正文（供「复制文本内容」使用，不含任何截断提示，上限默认 8MB 防极端大文件 OOM）
    public static func readFullText(from url: URL, maxBytes: Int = 8 * 1024 * 1024) -> String? {
        let preview = readTextPreview(from: url, maxBytes: maxBytes)
        guard preview.isCopyable else { return nil }
        return preview.content
    }

    /// 兼容接口：安全读取大文本文件头部预览片段（自动处理 UTF-8 / GB18030 多字节中文截断边界）
    public static func readTextPreviewSnippet(from url: URL, maxBytes: Int = 16_384) -> String {
        let result = readTextPreview(from: url, maxBytes: maxBytes)
        if let err = result.errorMessage {
            return err
        }
        if result.isEmpty {
            return "（空文档）"
        }
        return result.isTruncated
            ? result.content + "\n\n……（仅预览前 16KB，双击或按空格查看完整内容）"
            : result.content
    }

    /// 将字节片段安全解码为预览字符串（截断到完整字符边界）
    public static func decodeTextSnippet(_ data: Data, truncated: Bool) -> String {
        if data.isEmpty { return "（空文档）" }
        let suffix = truncated ? "\n\n……（仅预览前 16KB，双击或按空格查看完整内容）" : ""
        return decodeCleanText(data, truncated: truncated) + suffix
    }

    /// 将字节片段安全解码为干净正文（不附带任何 UI 提示尾注）
    public static func decodeCleanText(_ data: Data, truncated: Bool) -> String {
        if data.isEmpty { return "" }

        // 1. UTF-16 BOM 检测
        if data.count >= 2 {
            let b0 = data[data.startIndex]
            let b1 = data[data.index(after: data.startIndex)]
            if (b0 == 0xFF && b1 == 0xFE) || (b0 == 0xFE && b1 == 0xFF) {
                let evenLen = data.count - (data.count % 2)
                if let utf16 = String(data: data.prefix(evenLen), encoding: .utf16) {
                    return utf16
                }
            }
        }

        // 2. 尝试 UTF-8（若截断刚好劈断末尾多字节中文，最多回退 3 个字节对齐完整字符边界）
        let maxTrim = truncated ? min(3, data.count - 1) : 0
        for trim in 0...maxTrim {
            let candidate = trim == 0 ? data : data.dropLast(trim)
            if let utf8 = String(data: candidate, encoding: .utf8) {
                return utf8
            }
        }

        // 3. 回退 GB18030（兼容国内 Windows 导出的 ANSI/GBK 文本文档，同样处理末尾截断边界）
        let gbkEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        for trim in 0...maxTrim {
            let candidate = trim == 0 ? data : data.dropLast(trim)
            if let gbk = String(data: candidate, encoding: gbkEncoding) {
                return gbk
            }
        }

        // 4. 兜底有损 UTF-8 解码，确保绝不因个别异常字节完全拒绝预览
        return String(decoding: data, as: UTF8.self)
    }
}
