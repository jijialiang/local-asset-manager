import AppKit
import AssetManagerCore
import SwiftUI
import UniformTypeIdentifiers

/// 主窗口界面：严格并排三栏布局（左侧栏绝不悬浮遮挡中间列表）+ 顶部检索排序栏 + 右侧详情预览栏
struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel
    @FocusState private var isSearchFocused: Bool
    @State private var isDropTargeted: Bool = false
    @State private var draggingCategory: AssetCategory? = nil

    var body: some View {
        VStack(spacing: 0) {
            // 顶部工具栏横跨整个窗口宽度，确保左右侧边栏开关永远固定在窗口左右两端、缩放窗口绝不裁切消失
            topControlBar
            Divider()

            HSplitView {
                if viewModel.showSidebar {
                    sidebarView
                        .frame(minWidth: 216, idealWidth: 246, maxWidth: 300, maxHeight: .infinity)
                }

                mainWorkspaceView
                    .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(1)

                if viewModel.showInspector {
                    AssetInspectorView(item: viewModel.selectedItem, viewModel: viewModel)
                        .frame(minWidth: 260, idealWidth: 305, maxWidth: 380, maxHeight: .infinity)
                }
            }
        }
        .background(
            QuickLookHostView()
                .frame(width: 0, height: 0)
        )
        .onAppear {
            // 启动时不让搜索框自动抢占键盘焦点，避免按空格键直接输入到搜索栏
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                isSearchFocused = false
                QuickLookCoordinator.shared.focusHostView()
            }
        }
        .sheet(item: $viewModel.editingLibrary) { library in
            LibraryEditorSheet(library: library) { newName, newFolders, newFiles in
                viewModel.updateLibrary(
                    id: library.id,
                    name: newName,
                    watchedFolderPaths: newFolders,
                    linkedFilePaths: newFiles
                )
            }
        }
        .sheet(item: $viewModel.renamingItem) { item in
            RenameAssetSheet(item: item) { newFileName in
                viewModel.renameItem(item, toNewFileName: newFileName)
            }
        }
        .onChange(of: viewModel.searchFocusTrigger) { _, _ in
            isSearchFocused = true
        }
        .onDrop(
            of: [.fileURL],
            delegate: FileImportDropDelegate(isDropTargeted: $isDropTargeted) { urls in
                viewModel.importDroppedURLs(urls)
            }
        )
        .overlay {
            if isDropTargeted {
                ZStack {
                    Color.accentColor.opacity(0.14)
                    VStack(spacing: 10) {
                        Image(systemName: "link.badge.plus")
                            .font(.system(size: 44))
                            .foregroundStyle(Color.accentColor)
                        Text("松开鼠标即可原地导入到「\(viewModel.activeLibrary?.name ?? "当前素材库")」并自动分类")
                            .font(.title3.weight(.semibold))
                        Text("素材保持在原位置不动，绝不复制到软件目录（支持文件与整个文件夹）")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(28)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 5]))
                    )
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: - 左侧独立侧边栏（固定独立分栏，不悬浮覆盖内容）

    private var sidebarView: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // 1. 素材库切换区
                VStack(alignment: .leading, spacing: 6) {
                    let maxShortcut = min(9, max(2, viewModel.libraries.count))
                    sidebarSectionHeader(maxShortcut <= 2 ? "素材库（⌘1 / ⌘2 切换）" : "素材库（⌘1–⌘\(maxShortcut) 切换）")

                    ForEach(Array(viewModel.libraries.enumerated()), id: \.element.id) { index, library in
                        let isSelected = viewModel.activeLibrary?.id == library.id
                        HStack(spacing: 8) {
                            Button {
                                dismissSearchFocus()
                                viewModel.selectLibrary(library.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: index == 0 ? "books.vertical.fill" : "tray.2.fill")
                                        .foregroundStyle(isSelected ? .white : (index == 0 ? Color.accentColor : Color.orange))
                                        .frame(width: 18)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(library.name)
                                            .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(isSelected ? .white : .primary)
                                            .lineLimit(1)
                                        Text(librarySubtitle(library))
                                            .font(.caption2)
                                            .foregroundStyle(isSelected ? Color.white.opacity(0.82) : .secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer(minLength: 4)

                                    Text("\(viewModel.itemCount(for: library))")
                                        .font(.caption.monospacedDigit())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(isSelected ? Color.white.opacity(0.24) : Color.secondary.opacity(0.14))
                                        .foregroundStyle(isSelected ? .white : .secondary)
                                        .clipShape(Capsule())
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.editingLibrary = library
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.caption2)
                                    .foregroundStyle(isSelected ? Color.white.opacity(0.9) : .secondary)
                            }
                            .buttonStyle(.plain)
                            .help("重命名素材库或管理关联的文件夹")

                            if let firstFolder = library.primaryFolderURL {
                                Button {
                                    viewModel.openFolderInFinder(firstFolder)
                                } label: {
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.caption2)
                                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : .secondary)
                                }
                                .buttonStyle(.plain)
                                .help("在访达中打开「\(library.name)」主文件夹")
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.08))
                        )
                        .contextMenu {
                            if let firstFolder = library.primaryFolderURL {
                                Button("在访达中打开主文件夹") {
                                    viewModel.openFolderInFinder(firstFolder)
                                }
                            }
                            Button("添加关联文件夹（原地监控）...") {
                                viewModel.addFolderToLibrary(library)
                            }
                            Button("重命名 / 管理关联目录...") {
                                viewModel.editingLibrary = library
                            }
                            if viewModel.libraries.count > 1 {
                                Divider()
                                Button("移除此素材库（保留硬盘文件）", role: .destructive) {
                                    viewModel.removeLibrary(library)
                                }
                            }
                        }
                    }

                    HStack(spacing: 6) {
                        if let active = viewModel.activeLibrary {
                            Button {
                                viewModel.addFolderToLibrary(active)
                            } label: {
                                Label("关联文件夹", systemImage: "folder.badge.plus")
                                    .font(.caption)
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("将电脑上的已有文件夹原地关联到「\(active.name)」（不复制文件）")
                        }

                        Button {
                            viewModel.addNewLibrary()
                        } label: {
                            Label("新建库", systemImage: "plus")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("再添加一个新的本地素材库")
                    }
                    .padding(.top, 2)
                }

                Divider()

                // 2. 自动分类区（支持直接拖动调整顺序）
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        sidebarSectionHeader("自动分类（可拖动排序）")
                        Spacer()
                        if viewModel.categoryOrder != AssetCategory.allCases {
                            Button("重置") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    viewModel.resetCategoryOrder()
                                }
                            }
                            .buttonStyle(.link)
                            .font(.caption2)
                            .padding(.trailing, 4)
                            .help("恢复默认分类顺序")
                        }
                    }

                    sidebarCategoryRow(
                        title: "全部素材",
                        systemImage: "square.grid.2x2.fill",
                        tint: .accentColor,
                        count: totalCurrentLibraryCount,
                        isSelected: viewModel.selectedCategory == nil,
                        isDraggable: false
                    ) {
                        dismissSearchFocus()
                        draggingCategory = nil
                        viewModel.selectedCategory = nil
                    }

                    ForEach(viewModel.visibleCategoryOrder) { category in
                        sidebarCategoryRow(
                            title: category.displayName,
                            systemImage: category.systemImage,
                            tint: category.tintColor,
                            count: viewModel.categoryCounts[category] ?? 0,
                            isSelected: viewModel.selectedCategory == category,
                            isDraggable: true
                        ) {
                            dismissSearchFocus()
                            draggingCategory = nil
                            viewModel.selectedCategory = category
                        }
                        .opacity(draggingCategory == category ? 0.45 : 1.0)
                        .onDrag {
                            draggingCategory = category
                            return NSItemProvider(object: category.rawValue as NSString)
                        }
                        .onDrop(
                            of: [.plainText],
                            delegate: CategoryReorderDropDelegate(
                                targetCategory: category,
                                draggingCategory: $draggingCategory,
                                viewModel: viewModel
                            )
                        )
                        .contextMenu {
                            Button("隐藏「\(category.displayName)」分类") {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    viewModel.hideCategory(category)
                                }
                            }
                            Divider()
                            Button("恢复默认分类顺序") {
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    viewModel.resetCategoryOrder()
                                }
                            }
                        }
                    }

                    if !viewModel.hiddenCategories.isEmpty {
                        Menu {
                            ForEach(viewModel.categoryOrder.filter { viewModel.hiddenCategories.contains($0) }) { hiddenCat in
                                Button("显示「\(hiddenCat.displayName)」") {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        viewModel.showCategory(hiddenCat)
                                    }
                                }
                            }
                            Divider()
                            Button("显示全部隐藏分类") {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    viewModel.showAllCategories()
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "eye")
                                    .font(.caption2)
                                Text("已隐藏 \(viewModel.hiddenCategories.count) 个分类（点击恢复）")
                                    .font(.caption2)
                            }
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                        }
                        .menuStyle(.borderlessButton)
                    }
                }

                Divider()

                // 3. 按时间筛选区
                VStack(alignment: .leading, spacing: 3) {
                    sidebarSectionHeader("按时间筛选")

                    ForEach(TimeFilter.allCases) { tf in
                        let isSelected = viewModel.timeFilter == tf
                        Button {
                            dismissSearchFocus()
                            viewModel.timeFilter = tf
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: tf.systemImage)
                                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                                    .frame(width: 18)
                                Text(tf.displayName)
                                    .font(.system(size: 13))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(12)
            .background(NativeScrollerSuppressor())
        }
        .sleekScrollIndicator()
        .background(Color(nsColor: .controlBackgroundColor))
        .onHover { _ in
            if draggingCategory != nil && NSEvent.pressedMouseButtons == 0 {
                draggingCategory = nil
            }
        }
        .onDrop(of: [.plainText], delegate: CategoryDropCleanupDelegate(draggingCategory: $draggingCategory))
    }

    private func sidebarSectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.bottom, 2)
    }

    private func librarySubtitle(_ library: AssetLibrary) -> String {
        let folderCount = library.watchedFolderPaths.count
        let fileCount = library.linkedFilePaths.count
        if folderCount == 1 && fileCount == 0, let first = library.primaryFolderURL {
            return FolderOrganizer.abbreviatingHomePath(first.path)
        }
        var parts: [String] = []
        if folderCount > 0 { parts.append("\(folderCount) 个目录") }
        if fileCount > 0 { parts.append("\(fileCount) 个关联文件") }
        return parts.isEmpty ? "尚未关联目录或文件" : parts.joined(separator: " · ")
    }

    private var totalCurrentLibraryCount: Int {
        viewModel.categoryCounts.values.reduce(0, +)
    }

    private func sidebarCategoryRow(
        title: String,
        systemImage: String,
        tint: Color,
        count: Int,
        isSelected: Bool,
        isDraggable: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: systemImage)
                    .foregroundStyle(isSelected ? .white : tint)
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .white : .primary)
                Spacer()
                Text("\(count)")
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(isSelected ? Color.white.opacity(0.24) : Color.secondary.opacity(0.14))
                    .foregroundStyle(isSelected ? .white : .secondary)
                    .clipShape(Capsule())
                if isDraggable {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 9))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.65) : Color.secondary.opacity(0.45))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isDraggable ? "点击筛选「\(title)」，按住上下拖动可调整分类顺序" : "查看全部素材")
    }

    // MARK: - 中间主工作区

    private var mainWorkspaceView: some View {
        VStack(spacing: 0) {
            if let banner = viewModel.statusBanner {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(Color.accentColor)
                    Text(banner)
                        .font(.caption)
                    Spacer()
                    Button {
                        viewModel.statusBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.08))
                Divider()
            }

            if viewModel.filteredItems.isEmpty {
                emptyStateView
            } else if viewModel.viewMode == .grid {
                gridContentView
            } else {
                listContentView
            }

            Divider()
            bottomStatusBar
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private var topControlBar: some View {
        HStack(spacing: 8) {
            // 左侧栏显示/隐藏开关（永久固定在窗口左上角）
            Button {
                viewModel.showSidebar.toggle()
            } label: {
                Image(systemName: "sidebar.left")
            }
            .buttonStyle(.bordered)
            .layoutPriority(2)
            .help(viewModel.showSidebar ? "隐藏左侧栏（⌃⌘S）" : "显示左侧栏（⌃⌘S）")

            // 当前所在素材库标识
            if let active = viewModel.activeLibrary {
                Button {
                    viewModel.editingLibrary = active
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "books.vertical.fill")
                            .font(.caption)
                        Text(active.name)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.13))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 132, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .help("当前素材库：\(active.name)，点击重命名或管理关联文件夹")
            }

            // 文件名 / 文件内容实时搜索框（自适应伸缩填充剩余空间）
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(
                    viewModel.searchScopeMode == .filenameAndContent
                        ? "搜索文件名或文件内容（⌘F）..."
                        : "搜索文件名（⌘F）...",
                    text: $viewModel.searchQuery
                )
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit {
                    dismissSearchFocus()
                }
                if viewModel.isContentSearching {
                    ProgressView()
                        .controlSize(.mini)
                        .help("正在查询 macOS 聚焦（Spotlight）内容索引...")
                }
                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minWidth: 120, maxWidth: .infinity)
            .layoutPriority(1)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSearchFocused ? Color.accentColor : Color.secondary.opacity(0.22), lineWidth: 1)
            )

            // 搜索范围切换：仅文件名 / 含文件内容（复用 macOS Spotlight 索引）
            Picker("搜索范围", selection: $viewModel.searchScopeMode) {
                ForEach(SearchScopeMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 104)
            .help("「文件名」极速按名称检索；「含内容」复用 macOS 聚焦（Spotlight）索引搜索 PPT、Excel、AI、图片等文件内容，不额外读写硬盘")

            // 时间与属性排序
            HStack(spacing: 4) {
                Picker("排序方式", selection: $viewModel.sortField) {
                    ForEach(SortField.allCases) { field in
                        Text(field.displayName).tag(field)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 96)
                .help("选择排序依据（默认按修改时间排序）")

                Button {
                    viewModel.toggleSortOrder()
                } label: {
                    Image(systemName: viewModel.sortOrder == .descending ? "arrow.down" : "arrow.up")
                        .font(.caption.weight(.semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.bordered)
                .help(viewModel.sortOrder == .descending ? "当前：降序（最新在前），点击切换升序" : "当前：升序（最早在前），点击切换降序")
            }

            // 视图切换
            Picker("视图", selection: $viewModel.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Image(systemName: mode.systemImage)
                        .tag(mode)
                        .help(mode.displayName)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 66)

            // 原地导入按钮
            Button {
                viewModel.chooseAndImportFiles()
            } label: {
                Label("导入", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .fixedSize()
            .help("原地导入文件或文件夹到当前素材库（保留原位置，不复制文件）")

            Button {
                viewModel.openFolderInFinder(nil)
            } label: {
                Image(systemName: "folder")
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.primaryFolder == nil)
            .help("在访达中打开当前素材库主文件夹")

            Button {
                viewModel.rescan()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .help("立即重新扫描所有素材库（⌘R）")

            // 右侧详情栏显示/隐藏开关（永久固定在窗口右上角）
            Button {
                viewModel.showInspector.toggle()
            } label: {
                Image(systemName: "sidebar.right")
            }
            .buttonStyle(.bordered)
            .layoutPriority(2)
            .help(viewModel.showInspector ? "隐藏右侧详情预览栏" : "显示右侧详情预览栏")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var gridContentView: some View {
        let minWidth = CGFloat(viewModel.thumbnailSize)
        let columns = [GridItem(.adaptive(minimum: minWidth, maximum: minWidth + 44), spacing: 14)]

        return ScrollView(.vertical, showsIndicators: false) {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(viewModel.filteredItems) { item in
                    AssetGridCardView(
                        item: item,
                        isSelected: viewModel.isItemSelected(item),
                        isContentMatch: viewModel.isContentOnlyMatch(item),
                        sortField: viewModel.sortField,
                        cardWidth: minWidth
                    )
                    .onTapGesture(count: 2) {
                        dismissSearchFocus()
                        viewModel.handleItemClick(item, modifiers: [])
                        viewModel.openItem(item)
                    }
                    .simultaneousGesture(
                        TapGesture(count: 1).onEnded {
                            selectItem(item)
                        }
                    )
                    .onDrag {
                        InternalDragGuard.shared.makeAssetDragProvider(for: item.url)
                    }
                    .contextMenu {
                        itemContextMenu(for: item)
                    }
                }
            }
            .padding(16)
            .background(NativeScrollerSuppressor())
        }
        .sleekScrollIndicator()
    }

    private var listContentView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("文件名")
                    .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
                Text("分类")
                    .frame(width: 64, alignment: .leading)
                Text("格式")
                    .frame(width: 52, alignment: .leading)
                Text(viewModel.sortField == .creationDate ? "创建时间" : (viewModel.sortField == .addedDate ? "添加时间" : "修改时间"))
                    .frame(width: 124, alignment: .leading)
                Text("大小")
                    .frame(width: 72, alignment: .trailing)
                Text("原始所在位置")
                    .frame(width: 112, alignment: .leading)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.filteredItems) { item in
                        let isSelected = viewModel.isItemSelected(item)
                        HStack(spacing: 12) {
                            HStack(spacing: 10) {
                                ThumbnailImageView(item: item, targetSize: CGSize(width: 44, height: 44), contentMode: .fill)
                                    .frame(width: 30, height: 30)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                Text(item.name)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .foregroundStyle(isSelected ? .white : .primary)
                                if viewModel.isContentOnlyMatch(item) {
                                    Text("内容匹配")
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(isSelected ? Color.white.opacity(0.26) : Color.teal.opacity(0.16))
                                        .foregroundStyle(isSelected ? .white : Color.teal)
                                        .clipShape(Capsule())
                                        .fixedSize()
                                }
                            }
                            .frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)

                            Text(item.category.displayName)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(isSelected ? Color.white.opacity(0.24) : item.category.tintColor.opacity(0.14))
                                .foregroundStyle(isSelected ? .white : item.category.tintColor)
                                .clipShape(Capsule())
                                .frame(width: 64, alignment: .leading)

                            Text(item.fileExtension.uppercased())
                                .font(.caption.monospaced())
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                                .frame(width: 52, alignment: .leading)

                            Text(DateDisplayFormatter.full.string(from: item.relevantDate(for: viewModel.sortField)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                                .frame(width: 124, alignment: .leading)

                            Text(item.formattedSize)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(isSelected ? .white.opacity(0.9) : .secondary)
                                .frame(width: 72, alignment: .trailing)

                            Text(item.relativeFolder.isEmpty ? item.rootFolder.lastPathComponent : item.relativeFolder)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .foregroundStyle(isSelected ? .white.opacity(0.85) : .secondary)
                                .frame(width: 112, alignment: .leading)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(isSelected ? Color.accentColor : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            dismissSearchFocus()
                            viewModel.handleItemClick(item, modifiers: [])
                            viewModel.openItem(item)
                        }
                        .simultaneousGesture(
                            TapGesture(count: 1).onEnded {
                                selectItem(item)
                            }
                        )
                        .onDrag {
                            InternalDragGuard.shared.makeAssetDragProvider(for: item.url)
                        }
                        .contextMenu {
                            itemContextMenu(for: item)
                        }

                        Divider()
                            .padding(.leading, 54)
                    }
                }
                .background(NativeScrollerSuppressor())
            }
            .sleekScrollIndicator()
        }
    }

    private func dismissSearchFocus() {
        isSearchFocused = false
        QuickLookCoordinator.shared.focusHostView()
    }

    private func selectItem(_ item: AssetItem) {
        dismissSearchFocus()
        let mods = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        viewModel.handleItemClick(item, modifiers: mods)
    }

    private var emptyStateView: some View {
        let libName = viewModel.activeLibrary?.name ?? "当前素材库"
        return VStack(spacing: 14) {
            if !viewModel.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.secondary)
                Text(
                    viewModel.searchScopeMode == .filenameAndContent
                        ? "在「\(libName)」中没有找到文件名或内容包含「\(viewModel.searchQuery)」的素材"
                        : "在「\(libName)」中没有找到文件名包含「\(viewModel.searchQuery)」的素材"
                )
                .font(.headline)
                if viewModel.isContentSearching {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在检索文件内容（Spotlight）...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 10) {
                    if viewModel.searchScopeMode == .filenameOnly {
                        Button("试试搜索文件内容（Spotlight）") {
                            viewModel.searchScopeMode = .filenameAndContent
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    if viewModel.globalSearchMatchCount > 0 {
                        Button("在「\(libName) · 全部素材」中查看 \(viewModel.globalSearchMatchCount) 个匹配结果") {
                            viewModel.selectedCategory = nil
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    Button("清除搜索词") {
                        viewModel.searchQuery = ""
                    }
                    .buttonStyle(.bordered)
                }
            } else if viewModel.allItems.isEmpty {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 46, weight: .light))
                    .foregroundStyle(Color.accentColor)
                Text("「\(libName)」当前为空 — 拖入或关联本地文件即可自动分类")
                    .font(.title3.weight(.semibold))
                Text("原地索引管理，素材位置保持不变、绝不复制到软件文件夹\n自动识别 16 类格式：图片、视频、音频、字体、PSD、AI、C4D、3D 模型、CAD、PDF、PPT、Excel、Word、文本、思维导图、压缩包")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    Button {
                        viewModel.chooseAndImportFiles()
                    } label: {
                        Label("原地导入文件 / 文件夹", systemImage: "plus.circle")
                    }
                    .buttonStyle(.borderedProminent)

                    if let primary = viewModel.primaryFolder {
                        Button {
                            viewModel.openFolderInFinder(primary)
                        } label: {
                            Label("打开默认目录", systemImage: "folder")
                        }
                        .buttonStyle(.bordered)
                    }

                    if let active = viewModel.activeLibrary {
                        Button {
                            viewModel.editingLibrary = active
                        } label: {
                            Label("重命名 / 管理目录", systemImage: "pencil")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.top, 4)
            } else {
                Image(systemName: viewModel.selectedCategory?.systemImage ?? "tray")
                    .font(.system(size: 38, weight: .light))
                    .foregroundStyle(.secondary)
                Text("当前筛选条件下暂无素材")
                    .font(.headline)
                HStack(spacing: 10) {
                    if viewModel.selectedCategory != nil {
                        Button("查看全部素材") {
                            viewModel.selectedCategory = nil
                        }
                        .buttonStyle(.bordered)
                    }
                    if viewModel.timeFilter != .all {
                        Button("恢复全部时间") {
                            viewModel.timeFilter = .all
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    private var bottomStatusBar: some View {
        HStack(spacing: 12) {
            if viewModel.isScanning {
                ProgressView()
                    .controlSize(.small)
                Text("正在原地扫描素材库...")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("\(viewModel.activeLibrary?.name ?? "素材库")：显示 \(viewModel.filteredItems.count) 项（共 \(viewModel.allItems.count) 项 · 原地索引）")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if viewModel.selectedItems.count > 1 {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text("已多选 \(viewModel.selectedItems.count) 项")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                }
                Text("·")
                    .foregroundStyle(.tertiary)
                Text("按\(viewModel.sortField.displayName)\(viewModel.sortOrder == .descending ? "降序" : "升序")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if viewModel.viewMode == .grid {
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Slider(value: $viewModel.thumbnailSize, in: 130...250, step: 10)
                        .frame(width: 96)
                    Image(systemName: "photo")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder
    private func itemContextMenu(for item: AssetItem) -> some View {
        let targets = viewModel.effectiveTargetItems(for: item)
        let isMulti = targets.count > 1
        let directLinkedTargets = targets.filter(\.isDirectLink)

        if !isMulti {
            Button("打开文件") {
                viewModel.openItem(item)
            }
            Button("快速预览（空格）") {
                viewModel.handleItemClick(item, modifiers: [])
                viewModel.quickLookSelected()
            }
            Button("重命名文件...（⌘E）") {
                viewModel.handleItemClick(item, modifiers: [])
                viewModel.renamingItem = item
            }
        }
        Button(isMulti ? "在访达中同时显示这 \(targets.count) 项" : "在访达中显示原文件") {
            viewModel.revealItemsInFinder(targets)
        }
        Divider()
        Button(isMulti ? "复制全部 \(targets.count) 个文件（可 ⌘V 粘贴）" : "复制文件（可粘贴到其他应用）") {
            viewModel.copyItemsToPasteboard(targets)
        }
        Button(isMulti ? "复制全部 \(targets.count) 条路径" : "复制完整路径") {
            viewModel.copyPaths(targets)
        }

        if !viewModel.otherLibraries.isEmpty {
            Divider()
            Menu(isMulti ? "将这 \(targets.count) 项关联到其他素材库（不复制）" : "同时关联到其他素材库（不复制原文件）") {
                ForEach(viewModel.otherLibraries) { target in
                    Button(target.name) {
                        viewModel.linkItems(targets, to: target)
                    }
                }
            }
        }

        Divider()
        if !directLinkedTargets.isEmpty {
            Button(isMulti ? "移除这 \(directLinkedTargets.count) 项单独关联（保留原文件）" : "从当前素材库移除（保留原文件）") {
                viewModel.unlinkItemsFromActiveLibrary(directLinkedTargets)
            }
        }
        Button(isMulti ? "将这 \(targets.count) 个原文件移到废纸篓" : "将原文件移到废纸篓", role: .destructive) {
            viewModel.trashItems(targets)
        }
    }
}

/// 原地重命名素材文件弹窗（默认保留原扩展名防止误改，拦截空白/隐藏点文件名，也支持按需修改扩展名）
private struct RenameAssetSheet: View {
    let item: AssetItem
    let onCommit: (String) -> String?

    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFieldFocused: Bool
    @State private var baseName: String
    @State private var includeExtension: Bool = false
    @State private var errorMessage: String? = nil

    private let originalExtension: String

    init(item: AssetItem, onCommit: @escaping (String) -> String?) {
        self.item = item
        self.onCommit = onCommit
        let ns = item.name as NSString
        self.originalExtension = ns.pathExtension
        _baseName = State(initialValue: ns.deletingPathExtension)
    }

    private var trimmedInput: String {
        baseName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var finalFileName: String {
        guard !trimmedInput.isEmpty else { return "" }
        if includeExtension || originalExtension.isEmpty {
            return trimmedInput
        }
        return "\(trimmedInput).\(originalExtension)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("重命名素材文件")
                .font(.headline)

            Text("原文件名：\(item.name)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 6) {
                TextField("请输入新文件名", text: $baseName)
                    .textFieldStyle(.roundedBorder)
                    .focused($isFieldFocused)
                    .onChange(of: baseName) { _, _ in
                        if errorMessage != nil { errorMessage = nil }
                    }
                    .onSubmit {
                        submitRename()
                    }

                if !includeExtension && !originalExtension.isEmpty {
                    Text(".\(originalExtension)")
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.1))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }

            if !originalExtension.isEmpty {
                Toggle("同时修改文件扩展名（.\(originalExtension)）", isOn: $includeExtension)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .onChange(of: includeExtension) { _, newValue in
                        let extSuffix = ".\(originalExtension)"
                        if newValue {
                            if !baseName.lowercased().hasSuffix(extSuffix.lowercased()) {
                                baseName = "\(baseName)\(extSuffix)"
                            }
                        } else if baseName.lowercased().hasSuffix(extSuffix.lowercased()) {
                            // 仅移除原扩展名后缀，避免把 `2026.11.海报` 中的 `.海报` 误截断
                            baseName = String(baseName.dropLast(extSuffix.count))
                        }
                    }
            }

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Text("将在原文件夹位置直接重命名，不会移动或复制文件。")
                .font(.caption2)
                .foregroundStyle(.tertiary)

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("确认重命名") {
                    submitRename()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedInput.isEmpty)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isFieldFocused = true
            }
        }
    }

    private func submitRename() {
        guard !trimmedInput.isEmpty else {
            errorMessage = "文件名不能为空"
            return
        }
        let candidate = finalFileName
        if candidate == "." || candidate == ".." || candidate.hasPrefix(".") {
            errorMessage = "文件名不能以点号（.）开头，也不能为 . 或 .."
            return
        }
        if candidate == item.name {
            dismiss()
            return
        }
        if let err = onCommit(candidate) {
            errorMessage = err
        } else {
            dismiss()
        }
    }
}

/// 编辑素材库名称与原地关联文件夹/文件列表的弹窗
private struct LibraryEditorSheet: View {
    let library: AssetLibrary
    let onSave: (String, [String], [String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var folderPaths: [String]
    @State private var linkedFilePaths: [String]

    init(library: AssetLibrary, onSave: @escaping (String, [String], [String]) -> Void) {
        self.library = library
        self.onSave = onSave
        _name = State(initialValue: library.name)
        _folderPaths = State(initialValue: library.watchedFolderPaths)
        _linkedFilePaths = State(initialValue: library.linkedFilePaths)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("管理素材库（原地索引，绝不复制文件）")
                .font(.headline)

            VStack(alignment: .leading, spacing: 6) {
                Text("素材库名称（例如：工作素材库、品牌项目库）")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("请输入素材库名称", text: $name)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("关联的监控文件夹（\(folderPaths.count) 个）")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        addFolder()
                    } label: {
                        Label("添加文件夹", systemImage: "folder.badge.plus")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if folderPaths.isEmpty {
                    Text("暂无关联文件夹，点击右上角「添加文件夹」即可原地关联本机目录。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else {
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 6) {
                            ForEach(folderPaths, id: \.self) { path in
                                HStack(spacing: 8) {
                                    Image(systemName: "folder.fill")
                                        .foregroundStyle(Color.blue)
                                        .font(.caption)
                                    Text(FolderOrganizer.abbreviatingHomePath(path))
                                        .font(.caption.monospaced())
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    Button {
                                        NSWorkspace.shared.open(URL(fileURLWithPath: path))
                                    } label: {
                                        Image(systemName: "arrow.up.right.square")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                    .help("在访达中打开")

                                    Button {
                                        folderPaths.removeAll { $0 == path }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                            .font(.caption)
                                    }
                                    .buttonStyle(.plain)
                                    .help("取消关联（不会删除硬盘文件）")
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(Color.secondary.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }
                        .background(NativeScrollerSuppressor())
                    }
                    .sleekScrollIndicator()
                    .frame(maxHeight: 140)
                }
            }

            if !linkedFilePaths.isEmpty {
                let missingCount = linkedFilePaths.filter { !FileManager.default.fileExists(atPath: $0) }.count
                HStack(spacing: 10) {
                    Text("单独原地导入的文件：\(linkedFilePaths.count) 个\(missingCount > 0 ? "（其中 \(missingCount) 个原文件已不存在）" : "（全部保留在原位置）")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if missingCount > 0 {
                        Button("清理 \(missingCount) 个失效链接") {
                            linkedFilePaths.removeAll { !FileManager.default.fileExists(atPath: $0) }
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                    Button("清空单独导入记录") {
                        linkedFilePaths.removeAll()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("仅清空软件里的关联记录，绝不删除硬盘原文件")
                }
            }

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    onSave(name, folderPaths, linkedFilePaths)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 520)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.title = "选择要原地关联的本地文件夹"
        panel.prompt = "添加关联"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = true

        if panel.runModal() == .OK {
            for url in panel.urls {
                let p = url.standardizedFileURL.path
                if !folderPaths.contains(p) {
                    folderPaths.append(p)
                }
            }
        }
    }
}

/// 单个素材网格卡片
private struct AssetGridCardView: View {
    let item: AssetItem
    let isSelected: Bool
    let isContentMatch: Bool
    let sortField: SortField
    let cardWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor))

                ThumbnailImageView(
                    item: item,
                    targetSize: CGSize(width: cardWidth * 1.5, height: cardWidth * 1.15),
                    contentMode: item.category == .image || item.category == .video ? .fill : .fit
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(item.category == .image || item.category == .video ? 0 : 8)
                .clipped()

                HStack(spacing: 4) {
                    if isContentMatch {
                        Text("内容匹配")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.teal.opacity(0.92))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    Text(item.fileExtension.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(item.category.tintColor.opacity(0.9))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .padding(6)
            }
            .frame(height: max(106, cardWidth * 0.72))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.18), lineWidth: isSelected ? 2.5 : 1)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)
                    .frame(height: 32, alignment: .topLeading)

                HStack {
                    Text(DateDisplayFormatter.compact.string(from: item.relevantDate(for: sortField)))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(item.formattedSize)
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 2)
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(isSelected ? Color.accentColor.opacity(0.11) : Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(isSelected ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.12), lineWidth: 1)
        )
        .help("\(item.name)\n原路径：\(item.url.path)")
    }
}

/// 左侧分类栏拖动排序代理（实时动画重排并持久化）
private struct CategoryReorderDropDelegate: DropDelegate {
    let targetCategory: AssetCategory
    @Binding var draggingCategory: AssetCategory?
    let viewModel: AppViewModel

    func dropEntered(info: DropInfo) {
        guard let dragging = draggingCategory, dragging != targetCategory else { return }
        guard let fromIdx = viewModel.categoryOrder.firstIndex(of: dragging),
              let toIdx = viewModel.categoryOrder.firstIndex(of: targetCategory) else {
            return
        }
        withAnimation(.easeInOut(duration: 0.16)) {
            viewModel.moveCategory(from: fromIdx, to: toIdx)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingCategory = nil
        return true
    }
}

/// 兜底清理代理：若拖动释放到侧边栏空白处，及时恢复透明状态
private struct CategoryDropCleanupDelegate: DropDelegate {
    @Binding var draggingCategory: AssetCategory?

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingCategory = nil
        return true
    }
}

/// 追踪软件内部发起的素材拖拽，避免往外部软件（PS/微信/PPT/访达）拖文件时误弹出自家窗口的蓝色导入遮罩
@MainActor
private final class InternalDragGuard {
    static let shared = InternalDragGuard()
    static let internalTypeID = "com.local.assetmanager.internal-drag"

    private var isInternalDragging = false
    private var internalChangeCount: Int? = nil
    private var localMouseUpMonitor: Any?
    private var globalMouseUpMonitor: Any?

    private init() {}

    func makeAssetDragProvider(for url: URL) -> NSItemProvider {
        beginInternalDrag()
        let provider = NSItemProvider(contentsOf: url) ?? NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Self.internalTypeID, visibility: .ownProcess) { completion in
            completion(Data([1]), nil)
            return nil
        }
        return provider
    }

    func isCurrentDragInternal(info: DropInfo) -> Bool {
        if info.itemProviders(for: [.fileURL]).contains(where: { $0.hasItemConformingToTypeIdentifier(Self.internalTypeID) }) {
            return true
        }
        guard isInternalDragging else { return false }
        if NSEvent.pressedMouseButtons == 0 {
            endInternalDrag()
            return false
        }
        if let expected = internalChangeCount {
            let current = NSPasteboard(name: .drag).changeCount
            if current != expected && current != expected + 1 {
                endInternalDrag()
                return false
            }
        }
        return true
    }

    private func beginInternalDrag() {
        isInternalDragging = true
        let initialCount = NSPasteboard(name: .drag).changeCount
        internalChangeCount = initialCount
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isInternalDragging else { return }
            self.internalChangeCount = NSPasteboard(name: .drag).changeCount
        }
        installMouseUpMonitors()
    }

    func endInternalDrag() {
        isInternalDragging = false
        internalChangeCount = nil
        if let local = localMouseUpMonitor {
            NSEvent.removeMonitor(local)
            localMouseUpMonitor = nil
        }
        if let global = globalMouseUpMonitor {
            NSEvent.removeMonitor(global)
            globalMouseUpMonitor = nil
        }
    }

    private func installMouseUpMonitors() {
        if localMouseUpMonitor == nil {
            localMouseUpMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                self?.endInternalDrag()
                return event
            }
        }
        if globalMouseUpMonitor == nil {
            globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.endInternalDrag()
                }
            }
        }
    }
}

/// 并发安全的拖拽 URL 收集容器（满足 Swift 6 严格并发校验）
private final class SendableURLCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []

    func append(_ url: URL) {
        lock.lock()
        storage.append(url)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

/// 外部文件/文件夹拖入导入代理（自动忽略自家卡片拖出，杜绝拖拽出软件时误闪全屏导入遮罩）
private struct FileImportDropDelegate: DropDelegate {
    @Binding var isDropTargeted: Bool
    let onDropURLs: @MainActor ([URL]) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        guard info.hasItemsConforming(to: [.fileURL]) else { return false }
        return !InternalDragGuard.shared.isCurrentDragInternal(info: info)
    }

    func dropEntered(info: DropInfo) {
        guard !InternalDragGuard.shared.isCurrentDragInternal(info: info) else {
            isDropTargeted = false
            return
        }
        isDropTargeted = true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if InternalDragGuard.shared.isCurrentDragInternal(info: info) {
            isDropTargeted = false
            return DropProposal(operation: .forbidden)
        }
        return DropProposal(operation: .copy)
    }

    func dropExited(info: DropInfo) {
        isDropTargeted = false
    }

    func performDrop(info: DropInfo) -> Bool {
        isDropTargeted = false
        if InternalDragGuard.shared.isCurrentDragInternal(info: info) {
            InternalDragGuard.shared.endInternalDrag()
            return false
        }

        let providers = info.itemProviders(for: [.fileURL])
        guard !providers.isEmpty else { return false }

        let group = DispatchGroup()
        let collector = SendableURLCollector()
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                    defer { group.leave() }
                    if let data = item as? Data,
                       let url = URL(dataRepresentation: data, relativeTo: nil) {
                        collector.append(url)
                    } else if let url = item as? URL {
                        collector.append(url)
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collector.urls
            if !urls.isEmpty {
                Task { @MainActor in
                    onDropURLs(urls)
                }
            }
        }
        return true
    }
}

/// 在 AppKit 层彻底隐藏底层 NSScrollView 的原生粗黑滚动条（兼容外接鼠标、嵌套滚动区与 macOS 26）
struct NativeScrollerSuppressor: NSViewRepresentable {
    func makeNSView(context: Context) -> ScrollerSuppressorNSView {
        ScrollerSuppressorNSView(frame: .zero)
    }

    func updateNSView(_ nsView: ScrollerSuppressorNSView, context: Context) {
        nsView.suppressEnclosingScroller()
    }
}

final class ScrollerSuppressorNSView: NSView {
    private nonisolated(unsafe) var styleObserver: NSObjectProtocol?
    private weak var observedScrollView: NSScrollView?
    private nonisolated(unsafe) var verticalScrollerObservation: NSKeyValueObservation?

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        scheduleSuppress()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if styleObserver == nil {
            styleObserver = NotificationCenter.default.addObserver(
                forName: NSScroller.preferredScrollerStyleDidChangeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.suppressEnclosingScroller()
                }
            }
        }
        scheduleSuppress()
    }

    override func layout() {
        super.layout()
        suppressEnclosingScroller()
    }

    deinit {
        if let styleObserver {
            NotificationCenter.default.removeObserver(styleObserver)
        }
        verticalScrollerObservation?.invalidate()
    }

    private func scheduleSuppress() {
        suppressEnclosingScroller()
        DispatchQueue.main.async { [weak self] in
            self?.suppressEnclosingScroller()
        }
    }

    func suppressEnclosingScroller() {
        // 仅绑定最近一层包裹的 NSScrollView（每个 ScrollView 均独立挂载抑制器，避免嵌套时外层覆盖内层 KVO）
        var current: NSView? = self
        while let view = current {
            if let sv = view as? NSScrollView {
                applySuppression(to: sv)
                if observedScrollView !== sv {
                    observedScrollView = sv
                    verticalScrollerObservation = sv.observe(\.hasVerticalScroller, options: [.new]) { [weak self] scrollView, _ in
                        Task { @MainActor [weak self, weak scrollView] in
                            guard let scrollView, scrollView.hasVerticalScroller else { return }
                            self?.applySuppression(to: scrollView)
                        }
                    }
                }
                break
            }
            current = view.superview
        }
    }

    private func applySuppression(to scrollView: NSScrollView) {
        scrollView.scrollerStyle = .overlay
        if scrollView.hasVerticalScroller {
            scrollView.hasVerticalScroller = false
        }
        if scrollView.hasHorizontalScroller {
            scrollView.hasHorizontalScroller = false
        }
        scrollView.autohidesScrollers = true
        scrollView.verticalScroller?.isHidden = true
        scrollView.verticalScroller?.alphaValue = 0
        scrollView.horizontalScroller?.isHidden = true
        scrollView.horizontalScroller?.alphaValue = 0
        for sub in scrollView.subviews where sub is NSScroller {
            sub.isHidden = true
            sub.alphaValue = 0
        }
    }
}

/// 隐藏系统粗大突兀的默认滚动条，改用静止完全隐藏、仅在滚动时浮现的 3.5pt 极细半透明悬浮指示条
extension View {
    func sleekScrollIndicator() -> some View {
        modifier(SleekScrollIndicatorModifier())
    }
}

private struct SleekScrollIndicatorModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content
                .scrollIndicators(.hidden)
                .modifier(AutoFadingSlimScrollbar())
        } else {
            content
                .scrollIndicators(.hidden)
        }
    }
}

@available(macOS 15.0, *)
private struct ScrollTrackMetrics: Equatable {
    var offsetY: CGFloat = 0
    var contentHeight: CGFloat = 0
    var containerHeight: CGFloat = 0
}

@available(macOS 15.0, *)
private struct AutoFadingSlimScrollbar: ViewModifier {
    @State private var metrics = ScrollTrackMetrics()
    @State private var isVisible = false
    @State private var hideTask: Task<Void, Never>? = nil

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: ScrollTrackMetrics.self) { geo in
                ScrollTrackMetrics(
                    offsetY: geo.contentOffset.y + geo.contentInsets.top,
                    contentHeight: geo.contentSize.height,
                    containerHeight: geo.containerSize.height
                )
            } action: { oldVal, newVal in
                metrics = newVal
                let moved = abs(oldVal.offsetY - newVal.offsetY) > 0.5
                let overflows = newVal.contentHeight > newVal.containerHeight + 4
                if moved && overflows {
                    revealTemporarily()
                } else if !overflows {
                    isVisible = false
                }
            }
            .overlay(alignment: .topTrailing) {
                if metrics.contentHeight > metrics.containerHeight + 4 && metrics.containerHeight > 24 {
                    let inset: CGFloat = 6
                    let trackHeight = max(1, metrics.containerHeight - inset * 2)
                    let ratio = min(1, max(0.06, metrics.containerHeight / metrics.contentHeight))
                    let thumbHeight = max(26, trackHeight * ratio)
                    let maxScroll = max(1, metrics.contentHeight - metrics.containerHeight)
                    let progress = min(1, max(0, metrics.offsetY / maxScroll))
                    let offsetY = inset + progress * (trackHeight - thumbHeight)

                    Capsule()
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 3.5, height: thumbHeight)
                        .padding(.trailing, 3)
                        .offset(y: offsetY)
                        .opacity(isVisible ? 1 : 0)
                        .animation(.easeOut(duration: isVisible ? 0.12 : 0.35), value: isVisible)
                        .allowsHitTesting(false)
                }
            }
            .onDisappear {
                hideTask?.cancel()
            }
    }

    private func revealTemporarily() {
        if !isVisible {
            isVisible = true
        }
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 750_000_000)
            if !Task.isCancelled {
                await MainActor.run {
                    isVisible = false
                }
            }
        }
    }
}
