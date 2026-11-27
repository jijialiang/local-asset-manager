import Foundation

/// 复用 macOS 原生 Spotlight（NSMetadataQuery）索引检索文件内容，不额外读取硬盘文件、不自建索引库
public final class SpotlightContentSearcher: @unchecked Sendable {
    private var activeQuery: NSMetadataQuery?
    private var finishObserver: NSObjectProtocol?
    private var timeoutWorkItem: DispatchWorkItem?

    public init() {}

    deinit {
        cancel()
    }

    /// 构造 Spotlight 安全查询谓词（支持多关键词空格分词，匹配正文内容、标题、文件名与访达注释）
    public static func buildPredicate(for queryText: String) -> NSPredicate? {
        let tokens = queryText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }

        guard !tokens.isEmpty else { return nil }

        let tokenPredicates: [NSPredicate] = tokens.map { rawToken in
            let escaped = escapeLikeToken(rawToken)
            let pattern = "*\(escaped)*"
            let textPred = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemTextContentKey, pattern)
            let namePred = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemDisplayNameKey, pattern)
            let titlePred = NSPredicate(format: "%K LIKE[cd] %@", NSMetadataItemTitleKey, pattern)
            let commentPred = NSPredicate(format: "%K LIKE[cd] %@", "kMDItemFinderComment", pattern)
            return NSCompoundPredicate(orPredicateWithSubpredicates: [textPred, namePred, titlePred, commentPred])
        }

        if tokenPredicates.count == 1 {
            return tokenPredicates[0]
        }
        return NSCompoundPredicate(andPredicateWithSubpredicates: tokenPredicates)
    }

    /// 在指定目录集合内异步查询 Spotlight 索引，完成后在主线程返回命中的规范文件路径集合
    public func search(
        queryText: String,
        in directories: [URL],
        timeout: TimeInterval = 8.0,
        completion: @escaping @Sendable (Set<String>) -> Void
    ) {
        cancel()

        let existingDirs = directories
            .map { $0.standardizedFileURL.resolvingSymlinksInPath() }
            .filter { FileManager.default.fileExists(atPath: $0.path) }

        guard !existingDirs.isEmpty,
              let predicate = Self.buildPredicate(for: queryText) else {
            completion([])
            return
        }

        let query = NSMetadataQuery()
        query.searchScopes = existingDirs
        query.predicate = predicate
        activeQuery = query

        final class OnceBox: @unchecked Sendable {
            private var done = false
            func runOnce(_ action: () -> Void) {
                guard !done else { return }
                done = true
                action()
            }
        }
        let once = OnceBox()
        let finishOnce: @Sendable (Set<String>) -> Void = { [weak self] paths in
            once.runOnce {
                self?.cancel()
                completion(paths)
            }
        }

        finishObserver = NotificationCenter.default.addObserver(
            forName: .NSMetadataQueryDidFinishGathering,
            object: query,
            queue: .main
        ) { notification in
            guard let active = notification.object as? NSMetadataQuery else {
                finishOnce([])
                return
            }
            active.disableUpdates()
            var matched = Set<String>()
            let count = active.resultCount
            for idx in 0..<count {
                if let item = active.result(at: idx) as? NSMetadataItem,
                   let path = item.value(forAttribute: NSMetadataItemPathKey) as? String {
                    let canonical = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                    matched.insert(canonical)
                }
            }
            active.enableUpdates()
            finishOnce(matched)
        }

        let work = DispatchWorkItem {
            finishOnce([])
        }
        timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)

        if !query.start() {
            finishOnce([])
        }
    }

    /// 取消当前正在进行的 Spotlight 查询并释放监听
    public func cancel() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil

        if let observer = finishObserver {
            NotificationCenter.default.removeObserver(observer)
            finishObserver = nil
        }
        if let query = activeQuery {
            query.stop()
            activeQuery = nil
        }
    }

    private static func escapeLikeToken(_ token: String) -> String {
        token
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "*", with: "\\*")
            .replacingOccurrences(of: "?", with: "\\?")
    }
}
