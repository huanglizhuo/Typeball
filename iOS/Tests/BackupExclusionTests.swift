import XCTest

/// R40 打过的内容不进系统备份。
final class BackupExclusionTests: XCTestCase {
    private let suite = "typeball.tests.backup"
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    private func excluded(_ url: URL) throws -> Bool {
        // 新建 URL：资源值有缓存。
        try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    func testKeptWordsMoveOnceIntoAnExcludedFile() throws {
        let local = try XCTUnwrap(UserDefaults(suiteName: suite))
        let file = directory.appendingPathComponent("kept-words.json")
        func settings() -> KeyboardSettings { KeyboardSettings(local: local, shared: nil, keptFile: file) }
        local.set(["teh", "wrold"], forKey: "clothtype.keptWords")

        let first = settings()
        XCTAssertNil(local.object(forKey: "clothtype.keptWords"))
        XCTAssertEqual(first.keptWords, ["teh", "wrold"])
        XCTAssertTrue(try excluded(file))

        let second = settings()
        XCTAssertEqual(second.keptWords, ["teh", "wrold"])
        second.keepWord("adn")
        XCTAssertEqual(first.keptWords, ["teh", "wrold", "adn"], "实例之间不能不一致")
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(contentsOf: file)), first.keptWords)
        XCTAssertTrue(try excluded(file), "再次写入后仍不备份")

        first.forgetKeptWords()
        XCTAssertEqual(second.keptWords, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testDraftFilesStayExcludedAcrossSavesAndReopening() throws {
        let url = directory.appendingPathComponent("trial-draft.sqlite")
        let files = ["", "-wal", "-shm"].map { URL(fileURLWithPath: url.path + $0) }
        for text in ["first", "second"] {
            let store = try TrialDraftStore(url: url)
            try store.save(text, selection: NSRange(location: 0, length: 0))
            try store.save(text + " again", selection: NSRange(location: 1, length: 0))
            for file in files { XCTAssertTrue(try excluded(file), file.lastPathComponent) }
        }
    }

    func testExistingContentAndTheEngineDirectoryAreExcluded() throws {
        let rime = directory.appendingPathComponent("Rime")
        try FileManager.default.createDirectory(at: rime, withIntermediateDirectories: true)
        let draft = directory.appendingPathComponent("trial-draft.sqlite")
        try Data("x".utf8).write(to: draft)
        KeyboardSettings.excludeTypedContent(in: directory)
        XCTAssertTrue(try excluded(rime))
        XCTAssertTrue(try excluded(draft))

        let user = directory.appendingPathComponent("user")
        let data = try XCTUnwrap(Bundle.keyboardResources.url(forResource: "pinyin-data", withExtension: nil))
        _ = PinyinEngine(dataDirectory: data, userDirectory: user)
        XCTAssertTrue(try excluded(user))
    }
}
