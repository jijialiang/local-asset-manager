import AppKit
import AVFoundation
import AssetManagerCore
import Foundation
import ImageIO
import QuickLookThumbnailing

/// 异步缩略图与媒体元信息服务（内置线程安全缓存，支持图片、视频、字体、PSD、AI、PPT、Excel）
final class ThumbnailService: @unchecked Sendable {
    static let shared = ThumbnailService()

    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 450
        c.totalCostLimit = 128 * 1024 * 1024
        return c
    }()

    private init() {}

    func clearCache() {
        cache.removeAllObjects()
    }

    private func cacheKey(for item: AssetItem, size: CGSize) -> NSString {
        let bucket = Int(max(size.width, size.height).rounded())
        return "\(item.id)|\(Int(item.modificationDate.timeIntervalSince1970))|\(item.fileSize)|\(bucket)" as NSString
    }

    /// 读取缓存缩略图（若命中直接返回，避免列表滚动闪烁）
    func cachedThumbnail(for item: AssetItem, targetSize: CGSize) -> NSImage? {
        cache.object(forKey: cacheKey(for: item, size: targetSize))
    }

    /// 异步生成缩略图
    func thumbnail(for item: AssetItem, targetSize: CGSize) async -> NSImage {
        let key = cacheKey(for: item, size: targetSize)
        if let hit = cache.object(forKey: key) {
            return hit
        }

        let generated: NSImage
        if item.category == .font {
            generated = await generateFontThumbnail(for: item, targetSize: targetSize)
        } else if let qlImage = await generateQuickLookThumbnail(for: item.url, targetSize: targetSize) {
            generated = qlImage
        } else if item.category == .image, let cgThumb = await generateImageIOThumbnail(for: item.url, maxPixel: max(targetSize.width, targetSize.height) * 2) {
            generated = cgThumb
        } else {
            generated = NSWorkspace.shared.icon(forFile: item.url.path)
        }

        let cost = Int(generated.size.width * generated.size.height * 4)
        cache.setObject(generated, forKey: key, cost: max(1, cost))
        return generated
    }

    private func generateFontThumbnail(for item: AssetItem, targetSize: CGSize) async -> NSImage {
        await Task.detached(priority: .userInitiated) {
            if let rendered = FontPreviewHelper.renderFontThumbnail(at: item.url, targetSize: targetSize) {
                return rendered
            }
            return NSWorkspace.shared.icon(forFile: item.url.path)
        }.value
    }

    private func generateQuickLookThumbnail(for url: URL, targetSize: CGSize) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: targetSize,
            scale: 2.0,
            representationTypes: .thumbnail
        )
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                if let rep = representation {
                    continuation.resume(returning: rep.nsImage)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func generateImageIOThumbnail(for url: URL, maxPixel: CGFloat) async -> NSImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: Int(maxPixel)
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }.value
    }

    /// 读取图片像素分辨率（不完整解码位图，开销极低）
    static func imagePixelSize(for url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? CGFloat,
              let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
              w > 0, h > 0 else {
            return nil
        }
        return CGSize(width: w, height: h)
    }

    /// 读取视频时长与分辨率
    static func videoInfo(for url: URL) async -> (duration: TimeInterval, size: CGSize?) {
        let asset = AVURLAsset(url: url)
        var durationSec: TimeInterval = 0
        var videoSize: CGSize?

        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite && seconds > 0 {
                durationSec = seconds
            }
        }
        if let tracks = try? await asset.loadTracks(withMediaType: .video), let first = tracks.first {
            if let natural = try? await first.load(.naturalSize),
               let transform = try? await first.load(.preferredTransform) {
                let transformed = natural.applying(transform)
                videoSize = CGSize(width: abs(transformed.width), height: abs(transformed.height))
            }
        }
        return (durationSec, videoSize)
    }

    /// 读取音频时长
    static func audioDuration(for url: URL) async -> TimeInterval {
        let asset = AVURLAsset(url: url)
        if let duration = try? await asset.load(.duration) {
            let seconds = CMTimeGetSeconds(duration)
            if seconds.isFinite && seconds > 0 {
                return seconds
            }
        }
        return 0
    }
}
