import AppKit
import Foundation

/// 生成 macOS 原生多分辨率应用图标（AppIcon.iconset）
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output_iconset_dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data {
    let size = CGFloat(pixelSize)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS 标准圆角矩形留白与阴影底座
    let inset = size * 0.08
    let cardRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = cardRect.width * 0.225

    // 深海蓝渐变背景
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.21, blue: 0.38, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.08, green: 0.12, blue: 0.24, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -65)

    // 微妙顶部高光描边
    NSColor.white.withAlphaComponent(0.18).setStroke()
    bgPath.lineWidth = max(1, size * 0.012)
    bgPath.stroke()

    // 中心四宫格素材色块（分别象征 图片 / 视频 / AI·PSD / Excel·PPT）
    let gridMargin = cardRect.width * 0.16
    let gap = cardRect.width * 0.075
    let tileSize = (cardRect.width - gridMargin * 2 - gap) / 2
    let tileRadius = tileSize * 0.22

    struct TileSpec {
        let col: Int
        let row: Int
        let topColor: NSColor
        let bottomColor: NSColor
        let label: String
    }

    let tiles: [TileSpec] = [
        TileSpec(
            col: 0, row: 1,
            topColor: NSColor(calibratedRed: 0.26, green: 0.65, blue: 1.0, alpha: 1.0),
            bottomColor: NSColor(calibratedRed: 0.12, green: 0.45, blue: 0.90, alpha: 1.0),
            label: "IMG"
        ),
        TileSpec(
            col: 1, row: 1,
            topColor: NSColor(calibratedRed: 1.0, green: 0.64, blue: 0.16, alpha: 1.0),
            bottomColor: NSColor(calibratedRed: 0.90, green: 0.42, blue: 0.06, alpha: 1.0),
            label: "Ai"
        ),
        TileSpec(
            col: 0, row: 0,
            topColor: NSColor(calibratedRed: 0.62, green: 0.42, blue: 0.96, alpha: 1.0),
            bottomColor: NSColor(calibratedRed: 0.44, green: 0.24, blue: 0.80, alpha: 1.0),
            label: "Aa"
        ),
        TileSpec(
            col: 1, row: 0,
            topColor: NSColor(calibratedRed: 0.20, green: 0.74, blue: 0.46, alpha: 1.0),
            bottomColor: NSColor(calibratedRed: 0.10, green: 0.54, blue: 0.30, alpha: 1.0),
            label: "XLS"
        )
    ]

    for tile in tiles {
        let x = cardRect.minX + gridMargin + CGFloat(tile.col) * (tileSize + gap)
        let y = cardRect.minY + gridMargin + CGFloat(tile.row) * (tileSize + gap)
        let rect = NSRect(x: x, y: y, width: tileSize, height: tileSize)
        let path = NSBezierPath(roundedRect: rect, xRadius: tileRadius, yRadius: tileRadius)

        let tileGrad = NSGradient(starting: tile.topColor, ending: tile.bottomColor)!
        tileGrad.draw(in: path, angle: -70)

        if pixelSize >= 64 {
            let fontSize = tileSize * (tile.label.count == 2 ? 0.46 : 0.34)
            let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
            let para = NSMutableParagraphStyle()
            para.alignment = .center
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white,
                .paragraphStyle: para
            ]
            let attrStr = NSAttributedString(string: tile.label, attributes: attrs)
            let strSize = attrStr.size()
            let drawRect = NSRect(
                x: rect.minX,
                y: rect.midY - strSize.height / 2,
                width: rect.width,
                height: strSize.height
            )
            attrStr.draw(in: drawRect)
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    let data = renderIcon(pixelSize: px)
    try data.write(to: outputDir.appendingPathComponent(filename))
}
print("Generated iconset at \(outputDir.path)")
