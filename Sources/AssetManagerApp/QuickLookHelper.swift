import AppKit
import Foundation
import Quartz
import SwiftUI

/// 挂在主窗口响应链中的原生 NSView，负责接管系统 QLPreviewPanel 控制权并作为非输入态的 firstResponder
final class QuickLookResponderNSView: NSView {
    override var acceptsFirstResponder: Bool { true }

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
            if panel.dataSource === QuickLookCoordinator.shared {
                panel.dataSource = nil
            }
            if panel.delegate === QuickLookCoordinator.shared {
                panel.delegate = nil
            }
        }
    }
}

/// SwiftUI 宿主视图（0 尺寸透明挂载在主窗口内）
struct QuickLookHostView: NSViewRepresentable {
    func makeNSView(context: Context) -> QuickLookResponderNSView {
        let view = QuickLookResponderNSView(frame: .zero)
        QuickLookCoordinator.shared.hostView = view
        return view
    }

    func updateNSView(_ nsView: QuickLookResponderNSView, context: Context) {
        QuickLookCoordinator.shared.hostView = nsView
    }
}

/// 桥接 macOS 原生 QuickLook 预览面板（支持空格键快速预览 PPT 翻页、Excel 表格、PSD、AI、视频、图片、字体）
@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = QuickLookCoordinator()

    weak var hostView: QuickLookResponderNSView?
    var currentURL: URL?
    var currentTransitionImage: NSImage?

    private override init() {
        super.init()
    }

    /// 将焦点从搜索输入框等文本控件移交回主窗口的 QuickLook 宿主视图
    func focusHostView() {
        guard let host = hostView, let window = host.window else {
            NSApp.keyWindow?.makeFirstResponder(nil)
            return
        }
        if window.firstResponder !== host {
            window.makeFirstResponder(host)
        }
    }

    func togglePreview(for url: URL?, transitionImage: NSImage? = nil) {
        currentURL = url
        currentTransitionImage = transitionImage
        guard let panel = QLPreviewPanel.shared() else { return }

        if QLPreviewPanel.sharedPreviewPanelExists() && panel.isVisible {
            panel.orderOut(nil)
            focusHostView()
            return
        }

        guard url != nil else { return }
        focusHostView()
        if panel.dataSource === self {
            panel.reloadData()
            panel.makeKeyAndOrderFront(nil)
        } else {
            // 首次打开时由 makeKeyAndOrderFront 触发一次 beginPreviewPanelControl，避免重复绑定和白框闪烁
            panel.makeKeyAndOrderFront(nil)
        }
    }

    func updateIfVisible(for url: URL?, transitionImage: NSImage? = nil) {
        currentURL = url
        currentTransitionImage = transitionImage
        guard QLPreviewPanel.sharedPreviewPanelExists(),
              let panel = QLPreviewPanel.shared(),
              panel.isVisible else {
            return
        }
        if url == nil {
            panel.orderOut(nil)
        } else {
            panel.reloadData()
        }
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            currentURL == nil ? 0 : 1
        }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            currentURL as NSURL?
        }
    }

    // MARK: - QLPreviewPanelDelegate（提供已缓存缩略图作为过渡图，减少系统 XPC 渲染前的透明空框）

    nonisolated func previewPanel(
        _ panel: QLPreviewPanel!,
        transitionImageFor item: (any QLPreviewItem)!,
        contentRect: UnsafeMutablePointer<NSRect>!
    ) -> Any! {
        MainActor.assumeIsolated {
            currentTransitionImage
        }
    }
}
