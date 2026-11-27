import AppKit
import CoreText
import Foundation

/// 字体文件信息与免安装实时渲染工具（缓存 CTFontDescriptor，调节字号零磁盘读取）
struct FontFileMetadata {
    let familyName: String
    let styleName: String
    let postScriptName: String
    let descriptor: CTFontDescriptor

    /// 直接基于已缓存的字体描述符按指定字号生成 NSFont（零文件 I/O）
    func nsFont(size: CGFloat) -> NSFont {
        CTFontCreateWithFontDescriptor(descriptor, size, nil) as NSFont
    }
}

enum FontPreviewHelper {
    /// 直接从本地字体文件加载字体元数据与描述符（无需先安装到系统字体册）
    static func loadFontMetadata(at url: URL, size: CGFloat = 28) -> FontFileMetadata? {
        guard let cfDescriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor],
              let first = cfDescriptors.first else {
            return nil
        }

        let ctFont = CTFontCreateWithFontDescriptor(first, size, nil)
        let family = (CTFontCopyFamilyName(ctFont) as String?) ?? url.deletingPathExtension().lastPathComponent
        let style = (CTFontCopyAttribute(ctFont, kCTFontStyleNameAttribute) as? String) ?? "Regular"
        let psName = (CTFontCopyPostScriptName(ctFont) as String?) ?? family

        return FontFileMetadata(
            familyName: family,
            styleName: style,
            postScriptName: psName,
            descriptor: first
        )
    }

    /// 使用线程安全的离屏 NSBitmapImageRep 渲染 Retina 字体缩略图卡片（避免后台线程调用 NSImage.lockFocus）
    static func renderFontThumbnail(at url: URL, targetSize: CGSize) -> NSImage? {
        guard let meta = loadFontMetadata(at: url, size: max(26, targetSize.height * 0.34)) else {
            return nil
        }

        let pointWidth = max(140, targetSize.width)
        let pointHeight = max(110, targetSize.height)
        let scale: CGFloat = 2.0
        let pixelWidth = Int((pointWidth * scale).rounded())
        let pixelHeight = Int((pointHeight * scale).rounded())

        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelWidth,
            pixelsHigh: pixelHeight,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = NSSize(width: pointWidth, height: pointHeight)

        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
            return nil
        }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        defer { NSGraphicsContext.restoreGraphicsState() }

        // 背景卡片（精致纸感白底）
        let rect = NSRect(x: 0, y: 0, width: pointWidth, height: pointHeight)
        let bgPath = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        NSColor(calibratedRed: 0.97, green: 0.975, blue: 0.99, alpha: 1.0).setFill()
        bgPath.fill()

        // 顶部细装饰条
        let barRect = NSRect(x: 0, y: pointHeight - 5, width: pointWidth, height: 5)
        NSColor(calibratedRed: 0.38, green: 0.33, blue: 0.78, alpha: 0.85).setFill()
        barRect.fill()

        // 样本主字形
        let sample = "Aa 永"
        let nsFont = meta.nsFont(size: max(26, pointHeight * 0.34))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail

        let mainAttrs: [NSAttributedString.Key: Any] = [
            .font: nsFont,
            .foregroundColor: NSColor(calibratedRed: 0.12, green: 0.15, blue: 0.24, alpha: 1.0),
            .paragraphStyle: paragraph
        ]
        let mainStr = NSAttributedString(string: sample, attributes: mainAttrs)
        let textSize = mainStr.size()
        let mainRect = NSRect(
            x: 8,
            y: max(28, (pointHeight - textSize.height) / 2 + 6),
            width: pointWidth - 16,
            height: min(pointHeight - 32, textSize.height + 6)
        )
        mainStr.draw(in: mainRect)

        // 底部字体族名称
        let subAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10.5, weight: .medium),
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph
        ]
        let subStr = NSAttributedString(string: meta.familyName, attributes: subAttrs)
        subStr.draw(in: NSRect(x: 8, y: 8, width: pointWidth - 16, height: 16))

        let img = NSImage(size: NSSize(width: pointWidth, height: pointHeight))
        img.addRepresentation(rep)
        return img
    }
}
