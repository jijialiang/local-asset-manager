import AppKit
import AssetManagerCore
import Combine
import Foundation
import SwiftUI

enum ViewMode: String, CaseIterable, Identifiable {
    case grid
    case list

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .grid: return "网格"
        case .list: return "列表"
        }
    }

    var systemImage: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}

extension AssetCategory {
    var tintColor: Color {
        switch self {
        case .image: return Color(red: 0.16, green: 0.50, blue: 0.94)
        case .video: return Color(red: 0.56, green: 0.28, blue: 0.88)
        case .audio: return Color(red: 0.88, green: 0.26, blue: 0.48)
        case .font: return Color(red: 0.34, green: 0.34, blue: 0.84)
        case .psd: return Color(red: 0.12, green: 0.58, blue: 0.96)
        case .ai: return Color(red: 0.95, green: 0.53, blue: 0.08)
        case .c4d: return Color(red: 0.06, green: 0.56, blue: 0.74)
        case .model3d: return Color(red: 0.05, green: 0.62, blue: 0.60)
        case .cad: return Color(red: 0.28, green: 0.42, blue: 0.56)
        case .pdf: return Color(red: 0.84, green: 0.16, blue: 0.18)
        case .ppt: return Color(red: 0.84, green: 0.27, blue: 0.17)
        case .excel: return Color(red: 0.12, green: 0.55, blue: 0.31)
        case .word: return Color(red: 0.14, green: 0.36, blue: 0.76)
        case .text: return Color(red: 0.38, green: 0.45, blue: 0.54)
        case .mindmap: return Color(red: 0.90, green: 0.38, blue: 0.16)
        case .archive: return Color(red: 0.68, green: 0.46, blue: 0.14)
        }
    }
}

@MainActor
final class AppViewModel: ObservableObject {
    private static let legacyFoldersKey = "AssetManager.watchedFolderPaths"
    private static let librariesKey = "AssetManager.libraries.v2"
    private static let activeLibraryIDKey = "AssetManager.activeLibraryID"
    private static let categoryOrderKey = "AssetManager.categoryOrder"
    private static let hiddenCategoriesKey = "AssetManager.hiddenCategories"
    private static let searchScopeModeKey = "AssetManager.searchScopeMode"
    private static let sortFieldKey = "AssetManager.sortField"
    private static let sortOrderKey = "AssetManager.sortOrder"
    private static let viewModeKey = "AssetManager.viewMode"
    private static let thumbSizeKey = "AssetManager.thumbnailSize"

    @Published var libraries: [AssetLibrary] = []
    @Published var categoryOrder: [AssetCategory] = AssetCategory.allCases
    @Published var hiddenCategories: Set<AssetCategory> = []
    @Published var activeLibraryID: UUID? = nil {
        didSet {
            if let id = activeLibraryID {
                UserDefaults.standard.set(id.uuidString, forKey: Self.activeLibraryIDKey)
            }
            selectedItemID = nil
            selectedItemIDs = []
            selectionAnchorID = nil
            triggerSpotlightSearchIfNeeded()
            applyFiltersAndSort()
        }
    }
    @Published var itemsByLibrary: [UUID: [AssetItem]] = [:]

    @Published var selectedCategory: AssetCategory? = nil {
        didSet {
            applyFiltersAndSort()
        }
    }
    @Published var timeFilter: TimeFilter = .all {
        didSet {
            applyFiltersAndSort()
        }
    }
    @Published var searchQuery: String = ""
    @Published var searchScopeMode: SearchScopeMode = .filenameOnly {
        didSet {
            UserDefaults.standard.set(searchScopeMode.rawValue, forKey: Self.searchScopeModeKey)
            triggerSpotlightSearchIfNeeded()
            applyFiltersAndSort()
        }
    }
    @Published var isContentSearching: Bool = false
    @Published var contentMatchedPaths: Set<String> = []
    @Published var sortField: SortField = .modificationDate {
        didSet {
            UserDefaults.standard.set(sortField.rawValue, forKey: Self.sortFieldKey)
            applyFiltersAndSort()
        }
    }
    @Published var sortOrder: AssetSortOrder = .descending {
        didSet {
            UserDefaults.standard.set(sortOrder.rawValue, forKey: Self.sortOrderKey)
            applyFiltersAndSort()
        }
    }
    @Published var viewMode: ViewMode = .grid {
        didSet {
            UserDefaults.standard.set(viewMode.rawValue, forKey: Self.viewModeKey)
        }
    }
    @Published var thumbnailSize: Double = 176 {
        didSet {
            UserDefaults.standard.set(thumbnailSize, forKey: Self.thumbSizeKey)
        }
    }
    @Published var showSidebar: Bool = true
    @Published var showInspector: Bool = true
    @Published var isScanning: Bool = false
    @Published var filteredItems: [AssetItem] = []
    @Published var categoryCounts: [AssetCategory: Int] = [:]
    @Published var selectedItemID: String? = nil {
        didSet {
            let item = selectedItem
            let thumb = item.flatMap {
                ThumbnailService.shared.cachedThumbnail(for: $0, targetSize: CGSize(width: 560, height: 420))
                    ?? ThumbnailService.shared.cachedThumbnail(for: $0, targetSize: CGSize(width: thumbnailSize * 1.5, height: thumbnailSize * 1.15))
            }
            QuickLookCoordinator.shared.updateIfVisible(for: item?.url, transitionImage: thumb)
        }
    }
    @Published var selectedItemIDs: Set<String> = []
    private var selectionAnchorID: String? = nil
    @Published var statusBanner: String? = nil
    @Published var searchFocusTrigger: Int = 0
    @Published var editingLibrary: AssetLibrary? = nil
    @Published var renamingItem: AssetItem? = nil

    private nonisolated(unsafe) var watcher: DirectoryWatcher?
    private let spotlightSearcher = SpotlightContentSearcher()
    private var spotlightRequestID: Int = 0
    private var scanGeneration: Int = 0
    private var cancellables = Set<AnyCancellable>()
    private var statusDismissTask: Task<Void, Never>?

    var activeLibrary: AssetLibrary? {
        if let id = activeLibraryID, let hit = libraries.first(where: { $0.id == id }) {
            return hit
        }
        return libraries.first
    }

    var otherLibraries: [AssetLibrary] {
        guard let activeID = activeLibrary?.id else { return [] }
        return libraries.filter { $0.id != activeID }
    }

    var allItems: [AssetItem] {
        guard let id = activeLibrary?.id else { return [] }
        return itemsByLibrary[id] ?? []
    }

    var selectedItem: AssetItem? {
        guard let id = selectedItemID else { return nil }
        return filteredItems.first(where: { $0.id == id }) ?? allItems.first(where: { $0.id == id })
    }

    /// 当前多选中的所有素材（按当前视图顺序排列）
    var selectedItems: [AssetItem] {
        if selectedItemIDs.isEmpty {
            return selectedItem.map { [$0] } ?? []
        }
        let ordered = filteredItems.filter { selectedItemIDs.contains($0.id) }
        if !ordered.isEmpty { return ordered }
        return selectedItem.map { [$0] } ?? []
    }

    func isItemSelected(_ item: AssetItem) -> Bool {
        selectedItemIDs.contains(item.id) || selectedItemID == item.id
    }

    /// 若右键点击的素材属于当前多选集合，则对全部选中项批量操作；否则仅针对该单个素材
    func effectiveTargetItems(for clickedItem: AssetItem) -> [AssetItem] {
        if selectedItemIDs.count > 1 && selectedItemIDs.contains(clickedItem.id) {
            return selectedItems
        }
        return [clickedItem]
    }

    var primaryFolder: URL? {
        activeLibrary?.primaryFolderURL
    }

    func itemCount(for library: AssetLibrary) -> Int {
        itemsByLibrary[library.id]?.count ?? 0
    }

    /// 当当前分类下搜索无结果，但在当前素材库的「全部素材」中存在匹配时返回匹配数
    var globalSearchMatchCount: Int {
        guard selectedCategory != nil, !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return 0
        }
        return AssetScanner.filterAndSort(
            items: allItems,
            category: nil,
            rootFolder: nil,
            timeFilter: timeFilter,
            searchQuery: searchQuery,
            contentMatchedPaths: effectiveContentMatchedPaths,
            sortField: sortField,
            sortOrder: sortOrder
        ).count
    }

    private var effectiveContentMatchedPaths: Set<String> {
        searchScopeMode == .filenameAndContent ? contentMatchedPaths : []
    }

    /// 判断某条素材是否是仅通过文件内容（而非文件名）命中当前搜索词
    func isContentOnlyMatch(_ item: AssetItem) -> Bool {
        guard searchScopeMode == .filenameAndContent else { return false }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if AssetScanner.matchesFilename(item: item, searchQuery: trimmed) {
            return false
        }
        let canonical = item.url.standardizedFileURL.resolvingSymlinksInPath().path
        return contentMatchedPaths.contains(canonical)
    }

    init() {
        loadPreferences()
        setupReactiveBindings()
        startWatchingAndScan()
    }

    deinit {
        watcher?.stop()
        spotlightSearcher.cancel()
    }

    private func defaultDocumentsURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents")
    }

    private func loadPreferences() {
        let defaults = UserDefaults.standard

        if let rawField = defaults.string(forKey: Self.sortFieldKey), let f = SortField(rawValue: rawField) {
            sortField = f
        }
        if let rawScope = defaults.string(forKey: Self.searchScopeModeKey), let s = SearchScopeMode(rawValue: rawScope) {
            searchScopeMode = s
        }
        if let rawOrder = defaults.string(forKey: Self.sortOrderKey), let o = AssetSortOrder(rawValue: rawOrder) {
            sortOrder = o
        }
        if let rawMode = defaults.string(forKey: Self.viewModeKey), let m = ViewMode(rawValue: rawMode) {
            viewMode = m
        }
        let savedThumb = defaults.double(forKey: Self.thumbSizeKey)
        if savedThumb >= 120 && savedThumb <= 280 {
            thumbnailSize = savedThumb
        }
        categoryOrder = AssetCategory.normalizedOrder(from: defaults.stringArray(forKey: Self.categoryOrderKey))
        if let rawHidden = defaults.stringArray(forKey: Self.hiddenCategoriesKey) {
            hiddenCategories = Set(rawHidden.compactMap { AssetCategory(rawValue: $0) })
        }

        if let data = defaults.data(forKey: Self.librariesKey),
           let decoded = try? JSONDecoder().decode([AssetLibrary].self, from: data),
           !decoded.isEmpty {
            libraries = decoded
            // 立即写回标准化结构（兼容旧版单 folderPath 字段迁移）
            saveLibraries()
        } else {
            let docsURL = defaultDocumentsURL()
            let legacyPaths = defaults.stringArray(forKey: Self.legacyFoldersKey) ?? []

            let folder1: URL
            if let first = legacyPaths.first, !first.isEmpty {
                folder1 = URL(fileURLWithPath: first).standardizedFileURL
            } else {
                folder1 = docsURL.appendingPathComponent("工作素材库", isDirectory: true).standardizedFileURL
            }
            if !FileManager.default.fileExists(atPath: folder1.path) {
                try? FolderOrganizer.ensureCategorySubfolders(in: folder1)
            }

            let folder2 = docsURL.appendingPathComponent("工作素材库2", isDirectory: true).standardizedFileURL
            if !FileManager.default.fileExists(atPath: folder2.path) {
                try? FolderOrganizer.ensureCategorySubfolders(in: folder2)
            }

            libraries = [
                AssetLibrary(name: "素材库 1", folderPath: folder1.path),
                AssetLibrary(name: "素材库 2", folderPath: folder2.path)
            ]
            saveLibraries()
        }

        if let rawID = defaults.string(forKey: Self.activeLibraryIDKey),
           let uuid = UUID(uuidString: rawID),
           libraries.contains(where: { $0.id == uuid }) {
            activeLibraryID = uuid
        } else {
            activeLibraryID = libraries.first?.id
        }
    }

    private func saveLibraries() {
        if let data = try? JSONEncoder().encode(libraries) {
            UserDefaults.standard.set(data, forKey: Self.librariesKey)
        }
    }

    var visibleCategoryOrder: [AssetCategory] {
        categoryOrder.filter { !hiddenCategories.contains($0) }
    }

    private func saveCategoryOrder() {
        UserDefaults.standard.set(categoryOrder.map(\.rawValue), forKey: Self.categoryOrderKey)
    }

    private func saveHiddenCategories() {
        UserDefaults.standard.set(hiddenCategories.map(\.rawValue), forKey: Self.hiddenCategoriesKey)
    }

    /// 拖动调整左侧素材分类顺序并持久化保存
    func moveCategory(from sourceIndex: Int, to targetIndex: Int) {
        guard sourceIndex != targetIndex,
              categoryOrder.indices.contains(sourceIndex),
              categoryOrder.indices.contains(targetIndex) else {
            return
        }
        let moved = categoryOrder.remove(at: sourceIndex)
        categoryOrder.insert(moved, at: targetIndex)
        saveCategoryOrder()
    }

    /// 隐藏某个不常用的分类（不影响文件本身和全部素材视图）
    func hideCategory(_ category: AssetCategory) {
        hiddenCategories.insert(category)
        if selectedCategory == category {
            selectedCategory = nil
        }
        saveHiddenCategories()
        showTemporaryStatus("已隐藏「\(category.displayName)」分类，可随时从下方恢复显示")
    }

    /// 恢复显示单个隐藏分类
    func showCategory(_ category: AssetCategory) {
        hiddenCategories.remove(category)
        saveHiddenCategories()
    }

    /// 恢复显示全部隐藏分类
    func showAllCategories() {
        hiddenCategories.removeAll()
        saveHiddenCategories()
        showTemporaryStatus("已显示全部分类")
    }

    /// 恢复默认素材分类顺序
    func resetCategoryOrder() {
        categoryOrder = AssetCategory.allCases
        saveCategoryOrder()
        showTemporaryStatus("已恢复默认分类顺序")
    }

    private func setupReactiveBindings() {
        $searchQuery
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.applyFiltersAndSort()
            }
            .store(in: &cancellables)

        $searchQuery
            .debounce(for: .milliseconds(220), scheduler: RunLoop.main)
            .sink { [weak self] _ in
                self?.triggerSpotlightSearchIfNeeded()
            }
            .store(in: &cancellables)
    }

    func triggerSpotlightSearchIfNeeded() {
        spotlightRequestID += 1
        let reqID = spotlightRequestID

        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard searchScopeMode == .filenameAndContent,
              !trimmed.isEmpty,
              let active = activeLibrary else {
            spotlightSearcher.cancel()
            isContentSearching = false
            if !contentMatchedPaths.isEmpty {
                contentMatchedPaths = []
                applyFiltersAndSort()
            }
            return
        }

        let dirs = active.allDirectoriesToWatch
        guard !dirs.isEmpty else {
            spotlightSearcher.cancel()
            isContentSearching = false
            contentMatchedPaths = []
            return
        }

        isContentSearching = true
        spotlightSearcher.search(queryText: trimmed, in: dirs) { [weak self] matchedPaths in
            Task { @MainActor [weak self] in
                guard let self, self.spotlightRequestID == reqID else { return }
                self.isContentSearching = false
                self.contentMatchedPaths = matchedPaths
                self.applyFiltersAndSort()
            }
        }
    }

    func startWatchingAndScan() {
        watcher?.stop()

        // 收集所有素材库需要监听的目录（监控文件夹 + 单独导入文件的父目录）
        var seenDirs = Set<String>()
        var watchDirs: [URL] = []
        for lib in libraries {
            for dir in lib.allDirectoriesToWatch {
                let p = dir.standardizedFileURL.path
                if seenDirs.insert(p).inserted {
                    watchDirs.append(dir)
                }
            }
        }

        let newWatcher = DirectoryWatcher(debounceInterval: 0.35) { [weak self] in
            Task { @MainActor [weak self] in
                self?.rescan()
            }
        }
        newWatcher.start(watching: watchDirs)
        watcher = newWatcher
        rescan()
    }

    func rescan() {
        scanGeneration += 1
        let gen = scanGeneration
        let libs = libraries
        isScanning = true

        Task.detached(priority: .userInitiated) {
            var scannedMap: [UUID: [AssetItem]] = [:]
            for lib in libs {
                scannedMap[lib.id] = AssetScanner.scan(library: lib)
            }
            let finalMap = scannedMap
            await MainActor.run { [weak self] in
                guard let self, self.scanGeneration == gen else { return }
                self.itemsByLibrary = finalMap
                self.isScanning = false
                self.applyFiltersAndSort()
                // 若当前处于「含内容（Spotlight）」搜索模式，目录文件或关联文件夹变更后自动同步刷新内容检索结果
                if self.searchScopeMode == .filenameAndContent,
                   !self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.triggerSpotlightSearchIfNeeded()
                }
            }
        }
    }

    func applyFiltersAndSort() {
        let currentItems = allItems
        categoryCounts = AssetScanner.categoryCounts(for: currentItems)

        filteredItems = AssetScanner.filterAndSort(
            items: currentItems,
            category: selectedCategory,
            rootFolder: nil,
            timeFilter: timeFilter,
            searchQuery: searchQuery,
            contentMatchedPaths: effectiveContentMatchedPaths,
            sortField: sortField,
            sortOrder: sortOrder
        )

        let validIDs = Set(filteredItems.map(\.id))
        let prunedSelection = selectedItemIDs.intersection(validIDs)
        if prunedSelection != selectedItemIDs {
            selectedItemIDs = prunedSelection
        }
        if let anchor = selectionAnchorID, !validIDs.contains(anchor) {
            selectionAnchorID = nil
        }

        if let currentID = selectedItemID {
            if !validIDs.contains(currentID) {
                let orderedHit = filteredItems.first(where: { prunedSelection.contains($0.id) })?.id
                selectedItemID = orderedHit ?? filteredItems.first?.id
            }
            if let primary = selectedItemID, selectedItemIDs.isEmpty {
                selectedItemIDs = [primary]
            }
        } else if !selectedItemIDs.isEmpty {
            // 修复多选局部移除主选中项后 selectedItemID 为 nil 导致的详情空态/空格预览失效
            selectedItemID = filteredItems.first(where: { selectedItemIDs.contains($0.id) })?.id
        }
    }

    // MARK: - 多素材库切换与配置管理（纯原地索引，绝不复制或移动文件）

    func selectLibrary(_ id: UUID) {
        guard libraries.contains(where: { $0.id == id }) else { return }
        activeLibraryID = id
    }

    func selectLibrary(at index: Int) {
        guard index >= 0 && index < libraries.count else { return }
        activeLibraryID = libraries[index].id
    }

    func updateLibrary(id: UUID, name: String, watchedFolderPaths: [String], linkedFilePaths: [String]) {
        guard let idx = libraries.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        libraries[idx].name = trimmed.isEmpty ? "素材库 \(idx + 1)" : trimmed
        let cleanedLinkedFiles = linkedFilePaths.filter { !FolderOrganizer.isFile(URL(fileURLWithPath: $0), insideAnyOf: watchedFolderPaths) }
        libraries[idx] = AssetLibrary(
            id: libraries[idx].id,
            name: libraries[idx].name,
            watchedFolderPaths: watchedFolderPaths,
            linkedFilePaths: cleanedLinkedFiles
        )

        saveLibraries()
        startWatchingAndScan()
        showTemporaryStatus("已更新「\(libraries[idx].name)」配置（所有文件保持原位置不动）")
    }

    func addFolderToLibrary(_ library: AssetLibrary) {
        let panel = NSOpenPanel()
        panel.title = "为「\(library.name)」添加监控文件夹（原地索引，不复制文件）"
        panel.prompt = "关联文件夹"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        guard let idx = libraries.firstIndex(where: { $0.id == library.id }) else { return }

        var paths = libraries[idx].watchedFolderPaths
        var added = 0
        for url in panel.urls {
            let p = url.standardizedFileURL.path
            if !paths.contains(p) {
                paths.append(p)
                added += 1
            }
        }
        if added > 0 {
            let cleanedLinked = libraries[idx].linkedFilePaths.filter {
                !FolderOrganizer.isFile(URL(fileURLWithPath: $0), insideAnyOf: paths)
            }
            libraries[idx] = AssetLibrary(
                id: libraries[idx].id,
                name: libraries[idx].name,
                watchedFolderPaths: paths,
                linkedFilePaths: cleanedLinked
            )
            saveLibraries()
            startWatchingAndScan()
            showTemporaryStatus("已为「\(libraries[idx].name)」关联 \(added) 个文件夹（原地监控，未复制文件）")
        }
    }

    func addNewLibrary() {
        let panel = NSOpenPanel()
        panel.title = "选择新建素材库要关联的本地文件夹（原地索引，不复制文件）"
        panel.prompt = "创建素材库"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let chosen = panel.url?.standardizedFileURL else { return }
        let defaultName = chosen.lastPathComponent.isEmpty ? "素材库 \(libraries.count + 1)" : chosen.lastPathComponent
        let newLib = AssetLibrary(name: defaultName, folderPath: chosen.path)
        libraries.append(newLib)
        activeLibraryID = newLib.id
        saveLibraries()
        startWatchingAndScan()
        showTemporaryStatus("已新建素材库「\(newLib.name)」（原地关联目录，未复制文件）")
    }

    func removeLibrary(_ library: AssetLibrary) {
        guard libraries.count > 1 else {
            showTemporaryStatus("至少需要保留 1 个素材库")
            return
        }
        let alert = NSAlert()
        alert.messageText = "移除素材库「\(library.name)」？"
        alert.informativeText = "仅从软件中移除该素材库配置，不会删除或移动您硬盘上的任何真实文件。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "移除")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        libraries.removeAll { $0.id == library.id }
        itemsByLibrary.removeValue(forKey: library.id)
        if activeLibraryID == library.id {
            activeLibraryID = libraries.first?.id
        }
        saveLibraries()
        startWatchingAndScan()
        showTemporaryStatus("已移除素材库「\(library.name)」（硬盘文件完好保留）")
    }

    func openFolderInFinder(_ folder: URL?) {
        guard let url = folder ?? primaryFolder else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - 原地导入文件或文件夹（素材位置不动，绝不复制到软件目录）

    func chooseAndImportFiles() {
        guard let active = activeLibrary else { return }
        let panel = NSOpenPanel()
        panel.title = "原地导入素材到「\(active.name)」（保留原位置，不复制文件）"
        panel.prompt = "原地导入"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importDroppedURLs(panel.urls)
    }

    /// 原地关联拖入或选中的文件夹和文件：文件夹加入监控列表，单个文件加入原路径索引，绝不复制或移动磁盘文件
    func importDroppedURLs(_ urls: [URL]) {
        guard let active = activeLibrary,
              let idx = libraries.firstIndex(where: { $0.id == active.id }) else {
            return
        }

        var nextFolders = libraries[idx].watchedFolderPaths
        var nextFiles = libraries[idx].linkedFilePaths
        var addedFolders = 0
        var addedFiles = 0
        var alreadyCoveredCount = 0
        var ignoredCount = 0

        for rawURL in urls {
            let std = rawURL.standardizedFileURL
            let values = try? std.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            let isDir = values?.isDirectory ?? false
            let isPkg = values?.isPackage ?? false

            if isDir && !isPkg {
                if !nextFolders.contains(std.path) {
                    nextFolders.append(std.path)
                    addedFolders += 1
                }
            } else {
                if AssetCategory.classify(url: std) != nil {
                    // 若该文件已在当前素材库的监控文件夹内，跳过重复写入单独关联列表
                    if FolderOrganizer.isFile(std, insideAnyOf: nextFolders) {
                        alreadyCoveredCount += 1
                    } else if !nextFiles.contains(std.path) {
                        nextFiles.append(std.path)
                        addedFiles += 1
                    }
                } else {
                    ignoredCount += 1
                }
            }
        }

        // 若新加入了监控文件夹，顺带清理已被新监控目录覆盖的旧单独关联记录
        if addedFolders > 0 {
            nextFiles.removeAll { FolderOrganizer.isFile(URL(fileURLWithPath: $0), insideAnyOf: nextFolders) }
        }

        if addedFolders > 0 || addedFiles > 0 {
            libraries[idx] = AssetLibrary(
                id: libraries[idx].id,
                name: libraries[idx].name,
                watchedFolderPaths: nextFolders,
                linkedFilePaths: nextFiles
            )
            saveLibraries()
            startWatchingAndScan()

            var parts: [String] = []
            if addedFolders > 0 { parts.append("\(addedFolders) 个文件夹") }
            if addedFiles > 0 { parts.append("\(addedFiles) 个文件") }
            showTemporaryStatus("已原地导入 \(parts.joined(separator: "、")) 到「\(active.name)」（素材保留在原位置，未复制）")
        } else if alreadyCoveredCount > 0 {
            showTemporaryStatus("所选素材已包含在「\(active.name)」的监控文件夹中，无需重复导入")
        } else if ignoredCount > 0 {
            showTemporaryStatus("所选文件不属于受支持的 16 类素材格式")
        } else {
            showTemporaryStatus("所选素材已在「\(active.name)」中")
        }
    }

    // MARK: - 多选交互与单文件/批量操作

    func handleItemClick(_ item: AssetItem, modifiers: NSEvent.ModifierFlags) {
        let isCommand = modifiers.contains(.command)
        let isShift = modifiers.contains(.shift)

        if isShift,
           let anchorID = selectionAnchorID ?? selectedItemID,
           let anchorIdx = filteredItems.firstIndex(where: { $0.id == anchorID }),
           let targetIdx = filteredItems.firstIndex(where: { $0.id == item.id }) {
            let lower = min(anchorIdx, targetIdx)
            let upper = max(anchorIdx, targetIdx)
            let rangeIDs = filteredItems[lower...upper].map(\.id)
            if isCommand {
                selectedItemIDs.formUnion(rangeIDs)
            } else {
                selectedItemIDs = Set(rangeIDs)
            }
            if selectionAnchorID == nil {
                selectionAnchorID = anchorID
            }
            selectedItemID = item.id
        } else if isCommand {
            if selectedItemIDs.contains(item.id) {
                selectedItemIDs.remove(item.id)
                if selectedItemID == item.id {
                    selectedItemID = filteredItems.first(where: { selectedItemIDs.contains($0.id) })?.id
                }
                if selectionAnchorID == item.id {
                    selectionAnchorID = selectedItemID
                }
            } else {
                if selectedItemIDs.isEmpty, let existing = selectedItemID {
                    selectedItemIDs.insert(existing)
                }
                selectedItemIDs.insert(item.id)
                selectedItemID = item.id
                selectionAnchorID = item.id
            }
        } else {
            selectedItemIDs = [item.id]
            selectedItemID = item.id
            selectionAnchorID = item.id
        }
    }

    func selectAllFiltered() {
        guard !filteredItems.isEmpty else { return }
        selectedItemIDs = Set(filteredItems.map(\.id))
        if selectedItemID == nil || !selectedItemIDs.contains(selectedItemID!) {
            selectedItemID = filteredItems.first?.id
        }
        selectionAnchorID = selectedItemID
        showTemporaryStatus("已全选当前视图中的 \(filteredItems.count) 项素材")
    }

    func clearMultiSelection() {
        if let primary = selectedItemID {
            selectedItemIDs = [primary]
            selectionAnchorID = primary
        } else {
            selectedItemIDs = []
            selectionAnchorID = nil
        }
    }

    /// 将一个或多个素材原地关联到另一个素材库（不复制文件，跳过已在目标库监控目录或关联列表中的项）
    func linkItems(_ items: [AssetItem], to targetLibrary: AssetLibrary) {
        guard let idx = libraries.firstIndex(where: { $0.id == targetLibrary.id }) else { return }
        var nextFiles = libraries[idx].linkedFilePaths
        let watched = libraries[idx].watchedFolderPaths
        var added = 0

        for item in items {
            let path = item.url.standardizedFileURL.path
            if FolderOrganizer.isFile(item.url, insideAnyOf: watched) || nextFiles.contains(path) {
                continue
            }
            nextFiles.append(path)
            added += 1
        }

        if added > 0 {
            libraries[idx] = AssetLibrary(
                id: libraries[idx].id,
                name: libraries[idx].name,
                watchedFolderPaths: watched,
                linkedFilePaths: nextFiles
            )
            saveLibraries()
            startWatchingAndScan()
            showTemporaryStatus("已将 \(added) 项素材原地关联到「\(targetLibrary.name)」（未复制原文件）")
        } else {
            showTemporaryStatus("所选素材均已在「\(targetLibrary.name)」中")
        }
    }

    func linkItem(_ item: AssetItem, to targetLibrary: AssetLibrary) {
        linkItems([item], to: targetLibrary)
    }

    /// 仅从当前素材库移除单独导入的链接记录（绝不删除磁盘原文件）
    func unlinkItemsFromActiveLibrary(_ items: [AssetItem]) {
        guard let active = activeLibrary,
              let idx = libraries.firstIndex(where: { $0.id == active.id }) else {
            return
        }
        let targetCanonicals = Set(items.map { $0.url.standardizedFileURL.resolvingSymlinksInPath().path })
        var nextFiles = libraries[idx].linkedFilePaths
        let before = nextFiles.count
        nextFiles.removeAll { path in
            let canon = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
            return targetCanonicals.contains(canon)
        }
        let removedCount = before - nextFiles.count
        guard removedCount > 0 else {
            showTemporaryStatus("所选文件来自监控文件夹，如需移除关联请在素材库设置中移除对应文件夹")
            return
        }

        libraries[idx] = AssetLibrary(
            id: libraries[idx].id,
            name: libraries[idx].name,
            watchedFolderPaths: libraries[idx].watchedFolderPaths,
            linkedFilePaths: nextFiles
        )
        for item in items {
            selectedItemIDs.remove(item.id)
            if selectedItemID == item.id {
                selectedItemID = filteredItems.first(where: { selectedItemIDs.contains($0.id) })?.id
            }
            if selectionAnchorID == item.id {
                selectionAnchorID = selectedItemID
            }
        }
        saveLibraries()
        startWatchingAndScan()
        showTemporaryStatus("已从「\(active.name)」移除 \(removedCount) 项关联记录（原文件仍在磁盘原位置）")
    }

    func unlinkItemFromActiveLibrary(_ item: AssetItem) {
        unlinkItemsFromActiveLibrary([item])
    }

    func openItem(_ item: AssetItem) {
        NSWorkspace.shared.open(item.url)
    }

    /// 原地重命名素材文件，并按规范路径同步更新所有素材库中的单独关联路径、内存列表与当前选中状态
    func renameItem(_ item: AssetItem, toNewFileName newFileName: String) -> String? {
        let oldCanonical = item.url.standardizedFileURL.resolvingSymlinksInPath().path
        do {
            let newURL = try FolderOrganizer.renameFile(at: item.url, toNewFileName: newFileName)
            let newPath = newURL.standardizedFileURL.path

            var updatedAnyLibrary = false
            for idx in libraries.indices {
                var changed = false
                let nextLinks = libraries[idx].linkedFilePaths.map { path -> String in
                    let canon = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                    if canon == oldCanonical {
                        changed = true
                        return newPath
                    }
                    return path
                }
                if changed {
                    libraries[idx] = AssetLibrary(
                        id: libraries[idx].id,
                        name: libraries[idx].name,
                        watchedFolderPaths: libraries[idx].watchedFolderPaths,
                        linkedFilePaths: nextLinks
                    )
                    updatedAnyLibrary = true
                }
            }
            if updatedAnyLibrary {
                saveLibraries()
            }

            // 乐观就地更新内存条目，避免等待后台重扫期间右侧详情闪空态或意外关掉 QuickLook 面板
            let newCategory = AssetCategory.classify(url: newURL)
            for (libID, list) in itemsByLibrary {
                if let hitIdx = list.firstIndex(where: { $0.id == item.id }) {
                    var nextList = list
                    if let newCategory {
                        let old = nextList[hitIdx]
                        nextList[hitIdx] = AssetItem(
                            url: newURL,
                            name: newURL.lastPathComponent,
                            fileExtension: newURL.pathExtension,
                            category: newCategory,
                            fileSize: old.fileSize,
                            modificationDate: old.modificationDate,
                            creationDate: old.creationDate,
                            addedDate: old.addedDate,
                            rootFolder: old.rootFolder,
                            relativeFolder: old.relativeFolder,
                            isDirectLink: old.isDirectLink
                        )
                    } else {
                        nextList.remove(at: hitIdx)
                    }
                    itemsByLibrary[libID] = nextList
                }
            }

            if selectedItemIDs.remove(item.id) != nil, newCategory != nil {
                selectedItemIDs.insert(newPath)
            }
            if selectedItemID == item.id {
                selectedItemID = newCategory != nil ? newPath : filteredItems.first(where: { selectedItemIDs.contains($0.id) })?.id
            }
            if selectionAnchorID == item.id {
                selectionAnchorID = selectedItemID
            }
            applyFiltersAndSort()

            showTemporaryStatus("已重命名为「\(newURL.lastPathComponent)」")
            rescan()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func revealItemsInFinder(_ items: [AssetItem]) {
        guard !items.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url))
    }

    func revealInFinder(_ item: AssetItem) {
        revealItemsInFinder([item])
    }

    func copyPaths(_ items: [AssetItem]) {
        guard !items.isEmpty else { return }
        let joined = items.map(\.url.path).joined(separator: "\n")
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(joined, forType: .string)
        showTemporaryStatus(items.count == 1 ? "已复制路径：\(items[0].name)" : "已复制 \(items.count) 条完整路径")
    }

    func copyPath(_ item: AssetItem) {
        copyPaths([item])
    }

    func copyItemsToPasteboard(_ items: [AssetItem]) {
        guard !items.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(items.map { $0.url as NSURL })
        showTemporaryStatus(
            items.count == 1
                ? "已复制文件「\(items[0].name)」，可直接 ⌘V 粘贴到其他应用"
                : "已复制 \(items.count) 个文件，可直接 ⌘V 粘贴到微信/访达/设计软件"
        )
    }

    func copyFileToPasteboard(_ item: AssetItem) {
        copyItemsToPasteboard([item])
    }

    func quickLookSelected() {
        let item = selectedItem
        let thumb = item.flatMap {
            ThumbnailService.shared.cachedThumbnail(for: $0, targetSize: CGSize(width: 560, height: 420))
                ?? ThumbnailService.shared.cachedThumbnail(for: $0, targetSize: CGSize(width: thumbnailSize * 1.5, height: thumbnailSize * 1.15))
        }
        QuickLookCoordinator.shared.togglePreview(for: item?.url, transitionImage: thumb)
    }

    func trashItems(_ items: [AssetItem]) {
        guard !items.isEmpty else { return }
        let alert = NSAlert()
        if items.count == 1 {
            alert.messageText = "将硬盘上的原文件「\(items[0].name)」移到废纸篓？"
            alert.informativeText = "注意：此操作会将原位置的真实文件移至系统废纸篓（\(items[0].url.path)）。如果只是不想在管理器里看到单独导入的文件，请选择「从素材库移除（保留原文件）」。"
        } else {
            alert.messageText = "将选中的 \(items.count) 个硬盘原文件移到废纸篓？"
            alert.informativeText = "注意：此操作会将这 \(items.count) 个真实文件移至系统废纸篓（可在系统废纸篓还原）。"
        }
        alert.alertStyle = .warning
        alert.addButton(withTitle: "移到废纸篓")
        alert.addButton(withTitle: "取消")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        var trashedCount = 0
        var trashedCanonicals = Set<String>()
        var firstError: String? = nil
        for item in items {
            let canonical = item.url.standardizedFileURL.resolvingSymlinksInPath().path
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                trashedCanonicals.insert(canonical)
                selectedItemIDs.remove(item.id)
                if selectedItemID == item.id {
                    selectedItemID = filteredItems.first(where: { selectedItemIDs.contains($0.id) })?.id
                }
                if selectionAnchorID == item.id {
                    selectionAnchorID = selectedItemID
                }
                trashedCount += 1
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }

        // 同步清理各素材库中已移入废纸篓文件的单独关联记录，避免立刻留下失效链接
        if !trashedCanonicals.isEmpty {
            var prunedLinks = false
            for idx in libraries.indices {
                let before = libraries[idx].linkedFilePaths.count
                let nextLinks = libraries[idx].linkedFilePaths.filter { path in
                    let canon = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                    return !trashedCanonicals.contains(canon)
                }
                if nextLinks.count != before {
                    libraries[idx] = AssetLibrary(
                        id: libraries[idx].id,
                        name: libraries[idx].name,
                        watchedFolderPaths: libraries[idx].watchedFolderPaths,
                        linkedFilePaths: nextLinks
                    )
                    prunedLinks = true
                }
            }
            if prunedLinks {
                saveLibraries()
            }
        }

        if let firstError, trashedCount == 0 {
            showTemporaryStatus("移到废纸篓失败：\(firstError)")
        } else if let firstError {
            showTemporaryStatus("已移到废纸篓 \(trashedCount) 项，部分失败：\(firstError)")
        } else {
            showTemporaryStatus(items.count == 1 ? "已将「\(items[0].name)」移到废纸篓" : "已将 \(trashedCount) 项素材移到废纸篓")
        }
        rescan()
    }

    func trashItem(_ item: AssetItem) {
        trashItems([item])
    }

    func moveSelection(offset: Int) {
        guard !filteredItems.isEmpty else { return }
        guard let currentID = selectedItemID,
              let idx = filteredItems.firstIndex(where: { $0.id == currentID }) else {
            if let first = filteredItems.first {
                selectedItemID = first.id
                selectedItemIDs = [first.id]
                selectionAnchorID = first.id
            }
            return
        }
        let next = max(0, min(filteredItems.count - 1, idx + offset))
        let target = filteredItems[next]
        selectedItemID = target.id
        selectedItemIDs = [target.id]
        selectionAnchorID = target.id
    }

    func toggleSortOrder() {
        sortOrder = (sortOrder == .descending) ? .ascending : .descending
    }

    func showTemporaryStatus(_ message: String) {
        statusBanner = message
        statusDismissTask?.cancel()
        statusDismissTask = Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    if self.statusBanner == message {
                        self.statusBanner = nil
                    }
                }
            }
        }
    }
}
