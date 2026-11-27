import Foundation
import CoreServices

/// 基于 macOS 原生 FSEvents 的实时目录监控器，自动监听文件夹内新增、修改、重命名、删除事件
public final class DirectoryWatcher: @unchecked Sendable {
    private static let queueKey = DispatchSpecificKey<UInt8>()

    private var streamRef: FSEventStreamRef?
    private let queue = DispatchQueue(label: "com.local.assetmanager.fsevents", qos: .utility)
    private let debounceInterval: TimeInterval
    private var pendingWorkItem: DispatchWorkItem?
    private let onChange: @Sendable () -> Void

    public init(debounceInterval: TimeInterval = 0.3, onChange: @escaping @Sendable () -> Void) {
        self.debounceInterval = debounceInterval
        self.onChange = onChange
        self.queue.setSpecific(key: Self.queueKey, value: 1)
    }

    deinit {
        stop()
    }

    /// 开始监控指定的一个或多个文件夹
    public func start(watching folders: [URL]) {
        stop()

        let existingPaths = folders
            .map { $0.standardizedFileURL.resolvingSymlinksInPath().path }
            .filter { FileManager.default.fileExists(atPath: $0) }

        guard !existingPaths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, clientCallBackInfo, _, _, _, _ in
            guard let info = clientCallBackInfo else { return }
            let watcher = Unmanaged<DirectoryWatcher>.fromOpaque(info).takeUnretainedValue()
            watcher.scheduleDebouncedCallback()
        }

        let flags = FSEventStreamCreateFlags(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            existingPaths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.2,
            flags
        ) else {
            return
        }

        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.streamRef = stream
    }

    /// 停止监控并释放 FSEventStream（自动规避在回调队列内 deinit 时同队列 sync 死锁）
    public func stop() {
        if let stream = streamRef {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            streamRef = nil
        }
        let clearPending = {
            self.pendingWorkItem?.cancel()
            self.pendingWorkItem = nil
        }
        if DispatchQueue.getSpecific(key: Self.queueKey) != nil {
            clearPending()
        } else {
            queue.sync(execute: clearPending)
        }
    }

    private func scheduleDebouncedCallback() {
        pendingWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.onChange()
        }
        pendingWorkItem = work
        queue.asyncAfter(deadline: .now() + debounceInterval, execute: work)
    }
}
