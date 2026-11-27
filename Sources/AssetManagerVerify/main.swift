import AssetManagerCore
import Foundation

final class TestRunner: @unchecked Sendable {
    var failures: [String] = []
    var passed = 0

    func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
        } else {
            failures.append("FAIL: \(message)")
            fputs("FAIL: \(message)\n", stderr)
        }
    }
}

let runner = TestRunner()
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    runner.check(condition(), message)
}

func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("AssetManagerVerify-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

// 1. 七大格式分类识别测试
do {
    check(AssetCategory.classify(fileExtension: "JPG") == .image, "JPG -> image")
    check(AssetCategory.classify(fileExtension: "png") == .image, "png -> image")
    check(AssetCategory.classify(fileExtension: "heic") == .image, "heic -> image")
    check(AssetCategory.classify(fileExtension: "webp") == .image, "webp -> image")

    check(AssetCategory.classify(fileExtension: "mp4") == .video, "mp4 -> video")
    check(AssetCategory.classify(fileExtension: "MOV") == .video, "MOV -> video")
    check(AssetCategory.classify(fileExtension: "mkv") == .video, "mkv -> video")

    check(AssetCategory.classify(fileExtension: "ttf") == .font, "ttf -> font")
    check(AssetCategory.classify(fileExtension: "otf") == .font, "otf -> font")
    check(AssetCategory.classify(fileExtension: "woff2") == .font, "woff2 -> font")

    check(AssetCategory.classify(fileExtension: "psd") == .psd, "psd -> psd")
    check(AssetCategory.classify(fileExtension: "PSB") == .psd, "PSB -> psd")

    check(AssetCategory.classify(fileExtension: "ai") == .ai, "ai -> ai")
    check(AssetCategory.classify(fileExtension: "eps") == .ai, "eps -> ai")

    check(AssetCategory.classify(fileExtension: "ppt") == .ppt, "ppt -> ppt")
    check(AssetCategory.classify(fileExtension: "pptx") == .ppt, "pptx -> ppt")
    check(AssetCategory.classify(fileExtension: "key") == .ppt, "key -> ppt")

    check(AssetCategory.classify(fileExtension: "xls") == .excel, "xls -> excel")
    check(AssetCategory.classify(fileExtension: "xlsx") == .excel, "xlsx -> excel")
    check(AssetCategory.classify(fileExtension: "csv") == .excel, "csv -> excel")
    check(AssetCategory.classify(fileExtension: "numbers") == .excel, "numbers -> excel")

    check(AssetCategory.classify(fileExtension: "doc") == .word, "doc -> word")
    check(AssetCategory.classify(fileExtension: "docx") == .word, "docx -> word")
    check(AssetCategory.classify(fileExtension: "rtf") == .word, "rtf -> word")
    check(AssetCategory.classify(fileExtension: "pages") == .word, "pages -> word")

    check(AssetCategory.classify(fileExtension: "c4d") == .c4d, "c4d -> c4d")
    check(AssetCategory.classify(fileExtension: "LIB4D") == .c4d, "LIB4D -> c4d")

    check(AssetCategory.classify(fileExtension: "mp3") == .audio, "mp3 -> audio")
    check(AssetCategory.classify(fileExtension: "WAV") == .audio, "WAV -> audio")
    check(AssetCategory.classify(fileExtension: "flac") == .audio, "flac -> audio")
    check(AssetCategory.classify(fileExtension: "m4a") == .audio, "m4a -> audio")

    check(AssetCategory.classify(fileExtension: "pdf") == .pdf, "pdf -> pdf")
    check(AssetCategory.classify(fileExtension: "zip") == .archive, "zip -> archive")
    check(AssetCategory.classify(fileExtension: "RAR") == .archive, "RAR -> archive")
    check(AssetCategory.classify(fileExtension: "7z") == .archive, "7z -> archive")
    check(AssetCategory.classify(fileExtension: "obj") == .model3d, "obj -> model3d")
    check(AssetCategory.classify(fileExtension: "FBX") == .model3d, "FBX -> model3d")
    check(AssetCategory.classify(fileExtension: "usdz") == .model3d, "usdz -> model3d")
    check(AssetCategory.classify(fileExtension: "skp") == .model3d, "skp -> model3d")
    check(AssetCategory.classify(fileExtension: "hdr") == .model3d, "hdr -> model3d")
    check(AssetCategory.classify(fileExtension: "dwg") == .cad, "dwg -> cad")
    check(AssetCategory.classify(fileExtension: "DXF") == .cad, "DXF -> cad")
    check(AssetCategory.classify(fileExtension: "txt") == .text, "txt -> text")
    check(AssetCategory.classify(fileExtension: "md") == .text, "md -> text")
    check(AssetCategory.classify(fileExtension: "xmind") == .mindmap, "xmind -> mindmap")

    check(AssetCategory.classify(fileExtension: "bin") == nil, "bin -> nil")
    check(AssetCategory.classify(fileExtension: "tmp") == nil, "tmp -> nil")

    // 自定义排序规范化测试：保留自定义顺序、去重、自动补齐缺失分类
    let custom = AssetCategory.normalizedOrder(from: ["pdf", "c4d", "cad", "pdf", "invalid"])
    check(custom.count == AssetCategory.allCases.count, "规范化分类顺序包含全部 16 类")
    check(Array(custom.prefix(3)) == [.pdf, .c4d, .cad], "保留用户自定义的顶部三个分类顺序")
}

// 2. 扫描、自动分类与隐藏/临时文件过滤测试
do {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let files = [
        "春季主视觉.png",
        "宣传短片.mp4",
        "背景配乐.mp3",
        "思源黑体.otf",
        "门店海报_v2.psd",
        "品牌Logo矢量.ai",
        "花柱三维模型.c4d",
        "展具白模.fbx",
        "中庭点位图.dwg",
        "VI品牌手册.pdf",
        "季度复盘.pptx",
        "排期明细表.xlsx",
        "品牌文案终版.docx",
        "推广标题草稿.txt",
        "双十一推广导图.xmind",
        "新品图库合集.zip",
        "~$季度复盘.pptx",
        ".hidden.png",
        "临时缓存.tmp"
    ]
    for name in files {
        try Data("test".utf8).write(to: dir.appendingPathComponent(name))
    }

    let scanned = AssetScanner.scan(folders: [dir])
    check(scanned.count == 16, "应识别 16 个受支持文件，实际 \(scanned.count)")

    let counts = AssetScanner.categoryCounts(for: scanned)
    for cat in AssetCategory.allCases {
        check(counts[cat] == 1, "分类 \(cat.displayName) 数量应为 1")
    }
}

// 3. 按时间排序与多词文件名搜索测试
do {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let now = Date()
    let f1 = dir.appendingPathComponent("Alpha_冬季海报_A.psd")
    let f2 = dir.appendingPathComponent("Beta_冬季海报_B.ai")
    let f3 = dir.appendingPathComponent("Alpha_门店陈列.jpg")

    try Data("1".utf8).write(to: f1)
    try Data("2".utf8).write(to: f2)
    try Data("3".utf8).write(to: f3)

    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-3600)], ofItemAtPath: f1.path)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-60)], ofItemAtPath: f2.path)
    try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-7200)], ofItemAtPath: f3.path)

    let scanned = AssetScanner.scan(folders: [dir])

    let desc = AssetScanner.filterAndSort(items: scanned, sortField: .modificationDate, sortOrder: .descending)
    check(
        desc.map(\.name) == ["Beta_冬季海报_B.ai", "Alpha_冬季海报_A.psd", "Alpha_门店陈列.jpg"],
        "按修改时间降序排列"
    )

    let asc = AssetScanner.filterAndSort(items: scanned, sortField: .modificationDate, sortOrder: .ascending)
    check(
        asc.map(\.name) == ["Alpha_门店陈列.jpg", "Alpha_冬季海报_A.psd", "Beta_冬季海报_B.ai"],
        "按修改时间升序排列"
    )

    let search = AssetScanner.filterAndSort(items: scanned, searchQuery: "alpha 海报")
    check(search.map(\.name) == ["Alpha_冬季海报_A.psd"], "多关键词不区分大小写文件名搜索")

    let aiOnly = AssetScanner.filterAndSort(items: scanned, category: .ai)
    check(aiOnly.map(\.name) == ["Beta_冬季海报_B.ai"], "按 AI 分类筛选")
}

// 4. UTF-8 大中文文本截断安全预览 + 监控目录包含关系判断测试
do {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    // 构造大于 16KB 的中文 UTF-8 文本，验证不会因切断多字节字符导致乱码或报错
    let line = "活动推广文案：Alpha 秋冬新品上市，欢迎到店体验。\n"
    var bigText = ""
    while bigText.utf8.count < 22_000 {
        bigText += line
    }
    let bigTxtURL = dir.appendingPathComponent("大文案.txt")
    try Data(bigText.utf8).write(to: bigTxtURL)

    let snippet = FolderOrganizer.readTextPreviewSnippet(from: bigTxtURL, maxBytes: 16_384)
    check(snippet.hasPrefix("活动推广文案：Alpha"), "超过 16KB 的中文 UTF-8 文件可正常预览不报错")
    check(snippet.contains("仅预览前 16KB"), "超过 16KB 时正确附带截断提示")

    // 结构化文本预览与完整正文复制测试（绝不混入提示尾注或占位提示）
    let structuredBig = FolderOrganizer.readTextPreview(from: bigTxtURL, maxBytes: 16_384)
    check(structuredBig.isTruncated && structuredBig.isCopyable && !structuredBig.content.contains("仅预览前 16KB"), "结构化预览干净正文不含提示尾注")
    let fullCopied = FolderOrganizer.readFullText(from: bigTxtURL)
    check(fullCopied == bigText, "大文档 readFullText 可完整读取全部 22KB 正文用于复制")

    let emptyURL = dir.appendingPathComponent("空文档.txt")
    try Data().write(to: emptyURL)
    let structuredEmpty = FolderOrganizer.readTextPreview(from: emptyURL)
    check(structuredEmpty.isEmpty && !structuredEmpty.isCopyable && FolderOrganizer.readFullText(from: emptyURL) == nil, "空文档不可复制占位文字")

    let missingPreview = FolderOrganizer.readTextPreview(from: dir.appendingPathComponent("不存在.txt"))
    check(missingPreview.errorMessage != nil && !missingPreview.isCopyable, "不存在的文本返回错误且不可复制")

    // 短文本不应带截断提示
    let shortURL = dir.appendingPathComponent("短文案.md")
    try Data("春季活动标题".utf8).write(to: shortURL)
    let shortSnippet = FolderOrganizer.readTextPreviewSnippet(from: shortURL, maxBytes: 16_384)
    check(shortSnippet == "春季活动标题", "短文本完整显示且无截断提示")

    // 家目录前缀安全缩写测试（避免 /Users/alex 误替换 /Users/alexander）
    check(FolderOrganizer.abbreviatingHomePath("/Users/alex", homeDirectory: "/Users/alex") == "~", "家目录自身缩写为 ~")
    check(FolderOrganizer.abbreviatingHomePath("/Users/alex/Documents", homeDirectory: "/Users/alex") == "~/Documents", "家目录子路径缩写为 ~/...")
    check(FolderOrganizer.abbreviatingHomePath("/Users/alexander/Documents", homeDirectory: "/Users/alex") == "/Users/alexander/Documents", "同名但非前缀目录不会被误替换")

    // macOS 包格式文件（.key 包目录）真实体积累加测试
    let keyPkg = dir.appendingPathComponent("发布会方案.key", isDirectory: true)
    try FileManager.default.createDirectory(at: keyPkg, withIntermediateDirectories: true)
    try Data(repeating: 0x41, count: 12_345).write(to: keyPkg.appendingPathComponent("index.apxl"))
    let pkgScanned = AssetScanner.scan(folders: [dir])
    let scannedKey = pkgScanned.first(where: { $0.name == "发布会方案.key" })
    check(scannedKey != nil && scannedKey?.fileSize == 12_345, "包格式 .key 文档准确汇总内部文件大小（实际 \(scannedKey?.fileSize ?? -1)）")

    // 监控目录包含判断（用于防止重复加入单独关联列表）
    let subDir = dir.appendingPathComponent("商业活动项目", isDirectory: true)
    try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
    let insideFile = subDir.appendingPathComponent("海报.ai")
    try Data("ai".utf8).write(to: insideFile)
    check(FolderOrganizer.isFile(insideFile, insideAnyOf: [dir.path]), "子目录内文件能正确识别已在监控目录中")
    check(!FolderOrganizer.isFile(insideFile, insideAnyOf: ["/tmp/non-matching-dir"]), "外部目录返回 false")
}

    // 5. FSEvents 实时目录监控测试
do {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let sem = DispatchSemaphore(value: 0)
    final class TriggerFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func markOnce() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if value { return false }
            value = true
            return true
        }
        var triggered: Bool {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
    }
    let flag = TriggerFlag()
    let watcher = DirectoryWatcher(debounceInterval: 0.15) {
        if flag.markOnce() {
            sem.signal()
        }
    }
    watcher.start(watching: [dir])
    defer { watcher.stop() }

    DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) {
        try? Data("psd-bytes".utf8).write(to: dir.appendingPathComponent("实时新增海报.psd"))
    }

    let waited = sem.wait(timeout: .now() + 5.0)
    check(waited == .success && flag.triggered, "FSEvents 在 5 秒内自动感知新拖入文件")
}

// 6. 双独立素材库原地索引与旧版配置兼容测试（不复制原文件）
do {
    let lib1Dir = try makeTempDir()
    let lib2Dir = try makeTempDir()
    let externalDir = try makeTempDir()
    defer {
        try? FileManager.default.removeItem(at: lib1Dir)
        try? FileManager.default.removeItem(at: lib2Dir)
        try? FileManager.default.removeItem(at: externalDir)
    }

    let externalPSD = externalDir.appendingPathComponent("原地保留海报.psd")
    try Data("psd-origin".utf8).write(to: externalPSD)

    let lib1 = AssetLibrary(name: "素材库 1", watchedFolderPaths: [lib1Dir.path], linkedFilePaths: [externalPSD.path])
    let lib2 = AssetLibrary(name: "素材库 2", watchedFolderPaths: [lib2Dir.path], linkedFilePaths: [])
    let encoded = try JSONEncoder().encode([lib1, lib2])
    let decoded = try JSONDecoder().decode([AssetLibrary].self, from: encoded)
    check(decoded.count == 2 && decoded[0].linkedFilePaths == [externalPSD.standardizedFileURL.path], "双库与原地关联路径持久化编解码")

    // 兼容旧版单 folderPath 字段解码
    let legacyJSON = #"[{"id":"17C05B3F-1866-4ECE-8560-A003BE21D8D1","name":"素材库 1","folderPath":"\#(lib1Dir.path)"}]"#
    let legacyDecoded = try JSONDecoder().decode([AssetLibrary].self, from: Data(legacyJSON.utf8))
    check(legacyDecoded.first?.watchedFolderPaths == [lib1Dir.standardizedFileURL.path], "兼容旧版单 folderPath 字段自动迁移")

    // 验证原地扫描直接识别外部原文件，且目标软件目录下不会生成任何复制文件
    let scannedLib1 = AssetScanner.scan(library: lib1)
    check(scannedLib1.count == 1 && scannedLib1[0].url == externalPSD.standardizedFileURL && scannedLib1[0].isDirectLink, "原地扫描直接指向原始文件路径")
    let lib1Contents = try FileManager.default.contentsOfDirectory(atPath: lib1Dir.path)
    check(lib1Contents.isEmpty, "导入后绝不会在软件目录下生成复制文件")
}

// 7. 原地直接重命名文件测试（含非法字符校验与防重名覆盖校验）
do {
    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fileA = dir.appendingPathComponent("截屏 2026.png")
    let fileB = dir.appendingPathComponent("已存在.png")
    try Data("a".utf8).write(to: fileA)
    try Data("b".utf8).write(to: fileB)

    // 重名冲突应抛出错误且保留两份原文件
    var conflictCaught = false
    do {
        _ = try FolderOrganizer.renameFile(at: fileA, toNewFileName: "已存在.png")
    } catch {
        conflictCaught = true
    }
    check(conflictCaught && FileManager.default.fileExists(atPath: fileA.path), "重名冲突拦截且不覆盖原文件")

    // 非法斜杠应拦截
    var slashCaught = false
    do {
        _ = try FolderOrganizer.renameFile(at: fileA, toNewFileName: "子目录/新名.png")
    } catch {
        slashCaught = true
    }
    check(slashCaught, "含斜杠文件名被拦截")

    // 空主文件名导致的隐藏点文件（.png / . / .. / .hidden.png）全部必须拦截，防止文件消失
    for badName in [".png", ".", "..", ".hidden.png", "   "] {
        var rejected = false
        do {
            _ = try FolderOrganizer.renameFile(at: fileA, toNewFileName: badName)
        } catch {
            rejected = true
        }
        check(rejected && FileManager.default.fileExists(atPath: fileA.path), "拦截非法/隐藏点文件名 '\(badName)' 且保留原文件")
    }

    // 正常原地重命名成功
    let renamed = try FolderOrganizer.renameFile(at: fileA, toNewFileName: "Alpha冬季海报.png")
    check(
        renamed.lastPathComponent == "Alpha冬季海报.png"
            && FileManager.default.fileExists(atPath: renamed.path)
            && !FileManager.default.fileExists(atPath: fileA.path),
        "正常原地重命名成功且未改变目录位置"
    )
}

// 8. Spotlight 内容检索谓词构造与内容命中联合筛选测试
do {
    let predSingle = SpotlightContentSearcher.buildPredicate(for: "冬季上新")
    check(predSingle != nil, "单个关键词应生成 Spotlight 谓词")

    let predMulti = SpotlightContentSearcher.buildPredicate(for: "Alpha *活动? 2026")
    check(predMulti != nil, "包含通配符特殊字符的多关键词应安全生成谓词")

    let dir = try makeTempDir()
    defer { try? FileManager.default.removeItem(at: dir) }

    let fNameHit = dir.appendingPathComponent("冬季活动方案.pptx")
    let fContentHit = dir.appendingPathComponent("汇报终版_v3.xlsx")
    let fMiss = dir.appendingPathComponent("其他文件.png")
    try Data("1".utf8).write(to: fNameHit)
    try Data("2".utf8).write(to: fContentHit)
    try Data("3".utf8).write(to: fMiss)

    let scanned = AssetScanner.scan(folders: [dir])
    let contentSet: Set<String> = [fContentHit.standardizedFileURL.resolvingSymlinksInPath().path]

    // 仅搜文件名模式：只命中 fNameHit
    let nameOnly = AssetScanner.filterAndSort(items: scanned, searchQuery: "冬季", contentMatchedPaths: [])
    check(nameOnly.map(\.name) == ["冬季活动方案.pptx"], "仅文件名搜索只命中文件名匹配项")

    // 含内容模式：同时命中文件名匹配项与 Spotlight 内容匹配项
    let withContent = AssetScanner.filterAndSort(items: scanned, searchQuery: "冬季", contentMatchedPaths: contentSet)
    check(Set(withContent.map(\.name)) == Set(["冬季活动方案.pptx", "汇报终版_v3.xlsx"]), "含内容搜索同时返回文件名与内容匹配项")
    check(!AssetScanner.matchesFilename(item: scanned.first(where: { $0.name == "汇报终版_v3.xlsx" })!, searchQuery: "冬季"), "能准确识别仅通过内容命中的文件以显示「内容匹配」徽章")
}

if runner.failures.isEmpty {
    print("ALL \(runner.passed) CHECKS PASSED")
    exit(0)
} else {
    fputs("\(runner.failures.count) FAILED, \(runner.passed) PASSED\n", stderr)
    exit(1)
}
