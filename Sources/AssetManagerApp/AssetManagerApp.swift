import AppKit
import Quartz
import SwiftUI

final class AssetManagerAppDelegate: NSObject, NSApplicationDelegate {
    weak var viewModel: AppViewModel?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        // 监听键盘事件：模态框/Sheet/输入态绝不误拦截；非输入态支持空格预览、回车打开、方向键切换、⌘A/⌘C 批量操作
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let vm = self.viewModel else { return event }

            // 1. 任何系统模态弹窗（NSOpenPanel、NSAlert）或 Sheet 打开时，绝不拦截键盘事件
            if NSApp.modalWindow != nil {
                return event
            }
            if let keyWin = NSApp.keyWindow, keyWin.isSheet || keyWin.sheetParent != nil {
                return event
            }

            // 2. 仅作用于主窗口或系统 QuickLook 预览面板，忽略其他辅助窗口
            let mainHostWindow = QuickLookCoordinator.shared.hostView?.window
            let isQLPanel = QLPreviewPanel.sharedPreviewPanelExists() && NSApp.keyWindow === QLPreviewPanel.shared()
            if let keyWin = NSApp.keyWindow, let mainHostWindow, keyWin !== mainHostWindow && !isQLPanel {
                return event
            }

            // 3. 当前焦点在文本输入框或可编辑文本视图内：仅支持 Esc 退出焦点，其他按键全部放行
            let responder = NSApp.keyWindow?.firstResponder
            if let responder, (responder is NSTextView || responder is NSText) {
                if event.keyCode == 53 {
                    QuickLookCoordinator.shared.focusHostView()
                    return nil
                }
                return event
            }

            // 4. 非输入态下支持 ⌘A 全选当前素材、⌘C 复制选中文件到剪贴板
            //    注意：若焦点在 QuickLook 面板，或当前响应者自身支持文本复制（如右侧详情栏划选了文件名/路径/正文），优先放行给系统复制文字
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if mods == [.command] && !isQLPanel {
                let keyChar = event.charactersIgnoringModifiers?.lowercased()
                let isCustomTextResponder: Bool = {
                    guard let responder else { return false }
                    if responder === QuickLookCoordinator.shared.hostView || responder === mainHostWindow {
                        return false
                    }
                    return responder.responds(to: #selector(NSText.copy(_:)))
                        || String(describing: type(of: responder)).contains("Text")
                }()

                if keyChar == "a", !isCustomTextResponder {
                    Task { @MainActor in vm.selectAllFiltered() }
                    return nil
                }
                if keyChar == "c", !isCustomTextResponder, !vm.selectedItems.isEmpty {
                    Task { @MainActor in vm.copyItemsToPasteboard(vm.selectedItems) }
                    return nil
                }
            }

            // 不拦截带 Command / Control / Option 修饰键的其他快捷键
            let majorMods = event.modifierFlags.intersection([.command, .control, .option])
            guard majorMods.isEmpty else { return event }

            switch event.keyCode {
            case 49: // Spacebar -> 原生 QuickLook 预览开关
                Task { @MainActor in vm.quickLookSelected() }
                return nil
            case 36: // Return -> 非 QuickLook 焦点时打开选中素材
                guard !isQLPanel else { return event }
                Task { @MainActor in
                    if let item = vm.selectedItem {
                        vm.openItem(item)
                    }
                }
                return nil
            case 123: // Left Arrow -> 主窗口网格/列表向左切换（QuickLook 面板内保留给 PPT/PDF 翻页）
                guard !isQLPanel else { return event }
                Task { @MainActor in vm.moveSelection(offset: -1) }
                return nil
            case 124: // Right Arrow -> 主窗口网格/列表向右切换（QuickLook 面板内保留给 PPT/PDF 翻页）
                guard !isQLPanel else { return event }
                Task { @MainActor in vm.moveSelection(offset: 1) }
                return nil
            case 125: // Down Arrow -> 下一项（预览期间也可直接切换）
                Task { @MainActor in vm.moveSelection(offset: 1) }
                return nil
            case 126: // Up Arrow -> 上一项（预览期间也可直接切换）
                Task { @MainActor in vm.moveSelection(offset: -1) }
                return nil
            default:
                return event
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    // MARK: - QLPreviewPanelController（兜底接管全局 QuickLook 面板）

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = QuickLookCoordinator.shared
            panel.delegate = QuickLookCoordinator.shared
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = nil
            panel.delegate = nil
        }
    }
}

@main
struct AssetManagerDesktopApp: App {
    @NSApplicationDelegateAdaptor(AssetManagerAppDelegate.self) private var appDelegate
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("本地素材管理器") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 980, minHeight: 620)
                .onAppear {
                    appDelegate.viewModel = viewModel
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1260, height: 780)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("导入素材到当前素材库...") {
                    viewModel.chooseAndImportFiles()
                }
                .keyboardShortcut("i", modifiers: [.command])

                Button("新建素材库...") {
                    viewModel.addNewLibrary()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("在访达中打开当前素材库文件夹") {
                    viewModel.openFolderInFinder(nil)
                }
                .keyboardShortcut("o", modifiers: [.command])

                Divider()

                ForEach(0..<min(9, viewModel.libraries.count), id: \.self) { index in
                    let shortcutChar = KeyEquivalent(Character("\(index + 1)"))
                    Button("切换到「\(viewModel.libraries[index].name)」") {
                        viewModel.selectLibrary(at: index)
                    }
                    .keyboardShortcut(shortcutChar, modifiers: [.command])
                }

                Divider()

                Button("立即重新扫描所有素材库") {
                    viewModel.rescan()
                }
                .keyboardShortcut("r", modifiers: [.command])
            }

            CommandGroup(after: .textEditing) {
                Button("搜索文件名") {
                    viewModel.searchFocusTrigger += 1
                }
                .keyboardShortcut("f", modifiers: [.command])

                Button("重命名选中文件...") {
                    if let item = viewModel.selectedItem {
                        viewModel.renamingItem = item
                    }
                }
                .keyboardShortcut("e", modifiers: [.command])
                .disabled(viewModel.selectedItem == nil)

                Divider()

                Button(viewModel.showSidebar ? "隐藏左侧栏" : "显示左侧栏") {
                    viewModel.showSidebar.toggle()
                }
                .keyboardShortcut("s", modifiers: [.control, .command])

                Button(viewModel.showInspector ? "隐藏右侧详情栏" : "显示右侧详情栏") {
                    viewModel.showInspector.toggle()
                }
                .keyboardShortcut("i", modifiers: [.option, .command])
            }
        }
    }
}
