import Foundation

/// 负责原地扫描本地监控目录与直接关联的文件，自动分类、按文件名搜索与按时间排序（绝不移动或复制原文件）
public enum AssetScanner {
    private static let resourceKeys: Set<URLResourceKey> = [
        .isRegularFileKey,
        .isPackageKey,
        .isDirectoryKey,
        .fileSizeKey,
        .totalFileSizeKey,
        .contentModificationDateKey,
        .creationDateKey,
        .addedToDirectoryDateKey
    ]

    /// 扫描一个素材库（包含其所有监控目录与单独原地导入关联的文件），自动去重并识别 7 类格式
    public static func scan(library: AssetLibrary) -> [AssetItem] {
        scan(folders: library.watchedFolderURLs, linkedFiles: library.linkedFileURLs)
    }

    /// 扫描一个或多个本地监控文件夹以及单独原地关联的文件，返回所有受支持格式的素材
    public static func scan(folders: [URL], linkedFiles: [URL] = []) -> [AssetItem] {
        let fm = FileManager.default
        var seenPaths = Set<String>()
        var results: [AssetItem] = []

        // 1. 扫描监控目录（递归，跳过隐藏文件和包内部内容）
        for rawRoot in folders {
            let rootURL = rawRoot.standardizedFileURL.resolvingSymlinksInPath()
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }

            guard let enumerator = fm.enumerator(
                at: rootURL,
                includingPropertiesForKeys: Array(resourceKeys),
                options: [.skipsHiddenFiles, .skipsPackageDescendants],
                errorHandler: { _, _ in true }
            ) else {
                continue
            }

            let rootPath = rootURL.path
            for case let fileURL as URL in enumerator {
                if let item = makeAssetItem(
                    from: fileURL,
                    rootURL: rootURL,
                    rootPath: rootPath,
                    isDirectLink: false,
                    seenPaths: &seenPaths
                ) {
                    results.append(item)
                }
            }
        }

        // 2. 扫描单独原地导入的文件（保留原始路径，不复制）
        for rawFile in linkedFiles {
            let fileURL = rawFile.standardizedFileURL
            guard fm.fileExists(atPath: fileURL.path) else {
                continue
            }
            let parentURL = fileURL.deletingLastPathComponent().standardizedFileURL
            if let item = makeAssetItem(
                from: fileURL,
                rootURL: parentURL,
                rootPath: parentURL.resolvingSymlinksInPath().path,
                isDirectLink: true,
                seenPaths: &seenPaths
            ) {
                results.append(item)
            }
        }

        return results
    }

    private static func makeAssetItem(
        from fileURL: URL,
        rootURL: URL,
        rootPath: String,
        isDirectLink: Bool,
        seenPaths: inout Set<String>
    ) -> AssetItem? {
        let name = fileURL.lastPathComponent
        if name.hasPrefix(".") || name.hasPrefix("~$") || name.hasPrefix("._") {
            return nil
        }

        guard let values = try? fileURL.resourceValues(forKeys: resourceKeys) else {
            return nil
        }
        let isRegular = values.isRegularFile ?? false
        let isPackage = values.isPackage ?? false
        guard isRegular || isPackage else {
            return nil
        }

        guard let category = AssetCategory.classify(url: fileURL) else {
            return nil
        }

        let standardized = fileURL.standardizedFileURL
        let canonicalPath = standardized.resolvingSymlinksInPath().path
        if seenPaths.contains(canonicalPath) {
            return nil
        }
        seenPaths.insert(canonicalPath)

        let modDate = values.contentModificationDate ?? Date.distantPast
        let createDate = values.creationDate ?? modDate
        let addedDate = values.addedToDirectoryDate ?? modDate
        let rawSize = Int64(values.fileSize ?? values.totalFileSize ?? 0)
        let size = (isPackage && rawSize == 0) ? packageTotalSize(at: standardized) : rawSize

        let parentPath = standardized.resolvingSymlinksInPath().deletingLastPathComponent().path
        let relativeFolder: String
        if isDirectLink {
            relativeFolder = parentURLDisplayName(standardized.deletingLastPathComponent())
        } else if parentPath == rootPath {
            relativeFolder = ""
        } else if parentPath.hasPrefix(rootPath + "/") {
            relativeFolder = String(parentPath.dropFirst(rootPath.count + 1))
        } else {
            relativeFolder = ""
        }

        return AssetItem(
            url: standardized,
            name: name,
            fileExtension: standardized.pathExtension,
            category: category,
            fileSize: size,
            modificationDate: modDate,
            creationDate: createDate,
            addedDate: addedDate,
            rootFolder: rootURL,
            relativeFolder: relativeFolder,
            isDirectLink: isDirectLink
        )
    }

    /// 准确汇总 macOS 包格式文档（如 .key / .pages / .numbers 包目录）的内部文件体积
    private static func packageTotalSize(at packageURL: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: packageURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .totalFileSizeKey],
            options: [],
            errorHandler: { _, _ in true }
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let childURL as URL in enumerator {
            if let v = try? childURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .totalFileSizeKey]),
               v.isRegularFile == true {
                total += Int64(v.fileSize ?? v.totalFileSize ?? 0)
            }
        }
        return total
    }

    private static func parentURLDisplayName(_ dirURL: URL) -> String {
        FolderOrganizer.abbreviatingHomePath(dirURL.standardizedFileURL.path)
    }

    /// 判断素材文件名是否匹配给定搜索词（支持空格多关键词，不区分大小写）
    public static func matchesFilename(item: AssetItem, searchQuery: String) -> Bool {
        let tokens = searchQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .map { $0.lowercased() }
        guard !tokens.isEmpty else { return true }
        let lowerName = item.name.lowercased()
        for token in tokens {
            if !lowerName.contains(token) {
                return false
            }
        }
        return true
    }

    /// 按分类、目录、时间范围、文件名关键词（及可选 Spotlight 内容命中路径）筛选，并按指定时间或属性排序
    public static func filterAndSort(
        items: [AssetItem],
        category: AssetCategory? = nil,
        rootFolder: URL? = nil,
        timeFilter: TimeFilter = .all,
        searchQuery: String = "",
        contentMatchedPaths: Set<String> = [],
        sortField: SortField = .modificationDate,
        sortOrder: AssetSortOrder = .descending,
        now: Date = Date()
    ) -> [AssetItem] {
        let trimmedQuery = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetRootPath = rootFolder?.standardizedFileURL.resolvingSymlinksInPath().path

        let filtered = items.filter { item in
            if let category, item.category != category {
                return false
            }
            if let targetRootPath {
                let itemRootPath = item.rootFolder.standardizedFileURL.resolvingSymlinksInPath().path
                if itemRootPath != targetRootPath {
                    return false
                }
            }
            if timeFilter != .all {
                let checkDate = item.relevantDate(for: sortField)
                if !timeFilter.matches(checkDate, relativeTo: now) {
                    return false
                }
            }
            if !trimmedQuery.isEmpty {
                let nameHit = matchesFilename(item: item, searchQuery: trimmedQuery)
                if !nameHit {
                    if contentMatchedPaths.isEmpty {
                        return false
                    }
                    let canonical = item.url.standardizedFileURL.resolvingSymlinksInPath().path
                    if !contentMatchedPaths.contains(canonical) {
                        return false
                    }
                }
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let primaryResult: ComparisonResult
            switch sortField {
            case .modificationDate:
                primaryResult = compareDates(lhs.modificationDate, rhs.modificationDate)
            case .creationDate:
                primaryResult = compareDates(lhs.creationDate, rhs.creationDate)
            case .addedDate:
                primaryResult = compareDates(lhs.addedDate, rhs.addedDate)
            case .name:
                primaryResult = lhs.name.localizedStandardCompare(rhs.name)
            case .fileSize:
                if lhs.fileSize == rhs.fileSize {
                    primaryResult = .orderedSame
                } else {
                    primaryResult = lhs.fileSize < rhs.fileSize ? .orderedAscending : .orderedDescending
                }
            }

            if primaryResult != .orderedSame {
                return sortOrder == .descending
                    ? (primaryResult == .orderedDescending)
                    : (primaryResult == .orderedAscending)
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
    }

    /// 统计各分类素材数量
    public static func categoryCounts(for items: [AssetItem]) -> [AssetCategory: Int] {
        var counts: [AssetCategory: Int] = [:]
        for cat in AssetCategory.allCases {
            counts[cat] = 0
        }
        for item in items {
            counts[item.category, default: 0] += 1
        }
        return counts
    }

    private static func compareDates(_ lhs: Date, _ rhs: Date) -> ComparisonResult {
        if lhs == rhs { return .orderedSame }
        return lhs < rhs ? .orderedAscending : .orderedDescending
    }
}
