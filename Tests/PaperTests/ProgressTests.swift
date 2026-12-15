import CryptoKit
import Foundation
import Testing
@testable import PaperApp

@MainActor private struct ProgressTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("Progress-\(UUID().uuidString)")
    private var archive: URL { root.appendingPathComponent("项目.aiprogress") }
    private var target: URL { root.appendingPathComponent("恢复工作区", isDirectory: true) }
    private var original: Workspace { Workspace(url: root.appendingPathComponent("工作区", isDirectory: true)) }

    private func clean() { try? FileManager.default.removeItem(at: root) }

    @Test func portableDraftAndBinaryAssets() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        desk.trusted = false
        let paper = "paper/template-A/main.tex"
        let chapter = "paper/template-A/章节.tex"
        try original.write(paper, "\\documentclass{article}\n\\input{章节}")
        try original.write(chapter, "旧版正文")
        try original.write("templates/custom.cls", "% class")
        let bytes = Data([0, 0xFF, 0x80, 10, 4])
        try bytes.write(to: original.file("references/图.pdf"))
        try original.write("research/experiments/empty.md", "")
        for name in [".aipaper/backup/previous", ".aipaper/inbox/active", "exports/final.pdf", "paper/.env",
                     "projects/auth.json", "projects/build/test", "projects/token.pem", "projects/node_modules/pkg/data",
                     "projects/credentials.yaml", "projects/API-KEY.txt", "projects/.cache/tmp"] {
            try original.write(name, "EXCLUDED_PAYLOAD")
        }
        try FileManager.default.createSymbolicLink(at: original.file("projects/link"), withDestinationURL: original.file("exports"))
        desk.refresh()
        desk.entry = paper
        desk.engine = "LuaLaTeX"
        desk.open(chapter)
        desk.reference("data/raw/window.csv")
        desk.route = .live
        desk.mode = .source
        desk.page = 3
        desk.showSidebar = false
        desk.prompt = "核对数字与公式\n保留引用"
        desk.begin()
        desk.phase = .listening
        desk.draft = "待确认的结果。"
        desk.pending = "EXCLUDED_PAYLOAD"
        desk.console = "EXCLUDED_PAYLOAD"
        desk.compileLog = "EXCLUDED_PAYLOAD"
        desk.promptCopy = "EXCLUDED_PAYLOAD"
        let snapshot = ProgressState(desk)
        try await ProgressPackage.export(snapshot, from: original, to: archive)
        #expect(desk.phase == .listening)
        #expect(try original.load(chapter) == "旧版正文")
        let data = try Data(contentsOf: archive)
        #expect(data.range(of: Data("EXCLUDED_PAYLOAD".utf8)) == nil)
        #expect(data.range(of: Data(root.path.utf8)) == nil)

        // The archive must still work when the source has disappeared.
        try FileManager.default.removeItem(at: original.url)
        let other = Desk(workspace: Workspace(url: root.appendingPathComponent("另一个项目")))
        let previous = other.ws
        let oldBody = other.source
        other.showReplay = true
        other.console = "previous terminal"
        other.pending = "previous API prompt"
        other.lastBuild = "old PDF"
        try await other.importProgress(from: archive, to: target)
        #expect(other.ws.url == target)
        #expect(ProgressState(other) == snapshot)
        #expect(!other.trusted && !other.pdfCurrent && !other.compiling && other.buildTask == nil)
        #expect(other.phase == .review && other.writing == nil && other.receiving == nil)
        #expect(other.console.isEmpty && other.pending.isEmpty && !other.showReplay && other.lastBuild.isEmpty)
        #expect(try other.ws.load(chapter) == "旧版正文")
        #expect(try other.ws.load(".aipaper/entry") == paper)
        #expect(try other.ws.load(".aipaper/engine") == "LuaLaTeX")
        #expect(try other.ws.load("templates/custom.cls") == "% class")
        #expect(try other.ws.load("research/experiments/empty.md") == "")
        #expect(try Data(contentsOf: other.ws.file("references/图.pdf")) == bytes)
        #expect(other.ws.list("exports").isEmpty)
        #expect(other.ws.list(".aipaper/inbox").isEmpty)
        #expect(other.ws.list(".aipaper/backup").isEmpty)
        other.save(accept: true)
        #expect(try other.ws.load(chapter).contains(snapshot.draft))
        #expect(try previous.load(Workspace.target) == oldBody)
        other.undo()
        #expect(try other.ws.load(chapter) == "旧版正文")
    }

    @Test func unsavedSourceRemainsEditable() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        desk.trusted = false
        let initial = desk.base
        desk.edit("距离截稿还有两天。")
        try await ProgressPackage.export(ProgressState(desk), from: original, to: archive)
        desk.reload()
        try await desk.importProgress(from: archive, to: target)
        #expect(desk.dirty && !desk.changed && desk.phase == .idle)
        #expect(try desk.ws.load(desk.path) == initial)
        desk.save()
        #expect(try desk.ws.load(desk.path) == "距离截稿还有两天。")
        #expect(try original.load(desk.path) == initial)
    }

    @Test func unsavedConflictAndSwitchProtection() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        desk.trusted = false
        let initial = desk.base
        desk.edit("未保存的编辑")
        desk.showAgent = false
        desk.area = .idea
        desk.selecting = "research/ideas/01.md"
        desk.answer = "资料摘要"
        desk.asking = true
        desk.reply = "这是只读回复。"
        try original.write(desk.path, "外部修改")
        try await ProgressPackage.export(ProgressState(desk), from: original, to: archive)
        await #expect(throws: Issue.self) { try await desk.importProgress(from: archive, to: target) }
        #expect(desk.source == "未保存的编辑" && desk.ws.url == original.url)
        #expect(!FileManager.default.fileExists(atPath: target.path))
        desk.reload()
        try await desk.importProgress(from: archive, to: target)
        #expect(desk.source == "未保存的编辑" && desk.base == initial && desk.dirty && desk.changed)
        #expect(desk.area == .idea && !desk.showAgent && desk.answer == "资料摘要")
        #expect(desk.asking && desk.reply == "这是只读回复。")
        #expect(desk.activeMaterial == "research/ideas/01.md")
        #expect(desk.phase == .idle)
        desk.save()
        #expect(try desk.ws.load(desk.path) == "外部修改")
        #expect(try original.load(desk.path) == "外部修改")
    }

    @Test func staleOrExcludedReferenceDoesNotBlockExport() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        desk.trusted = false
        try original.write("projects/train.log", "EXCLUDED_PAYLOAD")
        try original.write("research/ideas/03.md", "# 临时想法")
        desk.refresh()
        desk.reference("projects/train.log")
        #expect(desk.context == "EXCLUDED_PAYLOAD")
        desk.selecting = "research/ideas/03.md"
        desk.answer = "临时想法的分析"
        try FileManager.default.removeItem(at: original.file("research/ideas/03.md"))
        desk.edit("未保存的编辑")
        let prompt = desk.prompt
        try await ProgressPackage.export(ProgressState(desk), from: original, to: archive)
        #expect(try Data(contentsOf: archive).range(of: Data("EXCLUDED_PAYLOAD".utf8)) == nil)
        desk.reload()
        try await desk.importProgress(from: archive, to: target)
        #expect(desk.ws.url == target && desk.source == "未保存的编辑" && desk.dirty && !desk.changed)
        #expect(desk.prompt == prompt && desk.contextPath.isEmpty && desk.context.isEmpty)
        #expect(desk.selecting.isEmpty && desk.answer.isEmpty)
    }

    @Test func rejectUnsafeOrCorruptProgress() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        let snapshot = ProgressState(desk)
        try await ProgressPackage.export(snapshot, from: original, to: archive)
        let valid = try Data(contentsOf: archive)
        await #expect(throws: Issue.self) { try await ProgressPackage.export(snapshot, from: original, to: archive) }
        #expect(try Data(contentsOf: archive) == valid)
        await #expect(throws: Issue.self) { try await desk.importProgress(from: archive, to: original.url) }
        await #expect(throws: Issue.self) { try await desk.importProgress(from: archive, to: original.file("nested")) }
        let newline = try #require(valid.firstIndex(of: 10))
        let header = try JSONDecoder().decode(ProgressPackage.self, from: valid[..<newline])
        let content = valid[(newline + 1)..<(valid.count - SHA256.byteCount)]
        let paths = ["paper/../../escaped", "/tmp/file.tex", "paper//foo", "paper/./foo", "paper/..\\foo",
                     "paper/a\0b", "paper/.env", ".aipaper/inbox/active", "paper/MAIN.tex", "paper/01-intro.tex/child"]
        var invalid = [Data(valid.dropLast()), Data(), Data("not a package".utf8)]
        // Recompute the digest so path, size and version checks are exercised independently.
        for path in paths + ["version", "size"] {
            var files = header.files
            if path != "version" {
                files.append(.init(path: path == "size" ? "paper/a.tex" : path, size: path == "size" ? Int.max : 0))
            }
            let altered = ProgressPackage(format: header.format, version: path == "version" ? 999 : 1, state: snapshot, files: files)
            var data = try JSONEncoder().encode(altered)
            data.append(10)
            data.append(content)
            data.append(contentsOf: SHA256.hash(data: data))
            invalid.append(data)
        }
        for bytes in invalid {
            try bytes.write(to: archive)
            await #expect(throws: (any Error).self) { try await desk.importProgress(from: archive, to: target) }
            #expect(ProgressState(desk) == snapshot && desk.ws.url == original.url && desk.trusted)
            #expect(!FileManager.default.fileExists(atPath: target.path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("escaped").path))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 2)
    }

    @Test func rejectOversizedProgress() async throws {
        defer { clean() }
        let desk = Desk(workspace: original)
        desk.reply = String(repeating: "x", count: 2_000_001)
        await #expect(throws: Issue.self) { try await ProgressPackage.export(ProgressState(desk), from: original, to: archive) }
        desk.reply = ""
        let huge = original.file("data/raw/huge.dat")
        try Data().write(to: huge)
        let handle = try FileHandle(forWritingTo: huge)
        try handle.truncate(atOffset: 70_000_000)
        try handle.close()
        await #expect(throws: Issue.self) { try await ProgressPackage.export(ProgressState(desk), from: original, to: archive) }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
        await #expect(throws: Issue.self) { try await desk.importProgress(from: huge, to: target) }
        #expect(desk.ws.url == original.url)
    }
}
