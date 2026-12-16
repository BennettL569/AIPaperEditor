import CoreGraphics
import CoreText
import Foundation
import KnowledgeCore
import Testing

@Suite("KnowledgeBase")
struct KnowledgeBaseTests {
    private let fileManager = FileManager.default

    private func temporaryFolder(_ label: String) -> URL {
        fileManager.temporaryDirectory.appendingPathComponent(
            "KnowledgeBaseTests-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
    }

    @discardableResult
    private func write(_ contents: String, named name: String, in folder: URL) throws -> URL {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func writePDF(_ contents: String, named name: String, in folder: URL) throws -> URL {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = try #require(CGContext(url as CFURL, mediaBox: &page, nil))
        context.beginPDFPage(nil)
        let font = CTFontCreateWithName("Helvetica" as CFString, 14, nil)
        let attributed = NSAttributedString(
            string: contents,
            attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]
        )
        let line = CTLineCreateWithAttributedString(attributed)
        context.textPosition = CGPoint(x: 48, y: 720)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return url
    }

    private func cleanup(_ folder: URL) {
        try? fileManager.removeItem(at: folder)
    }

    @Test func globalStorageAndWorkspaceActivationAreIndependent() async throws {
        let folder = temporaryFolder("activation")
        defer { cleanup(folder) }
        let globalRoot = folder.appendingPathComponent("GlobalLibraries", isDirectory: true)
        let workspaceA = folder.appendingPathComponent("WorkspaceA", isDirectory: true)
        let workspaceB = folder.appendingPathComponent("WorkspaceB", isDirectory: true)
        let store = KnowledgeStore(root: globalRoot)
        let library = try await store.create(name: "Research")
        let original = try write("PRIVATE_GLOBAL_CORPUS", named: "note.md", in: folder.appendingPathComponent("Originals"))

        let results = try await store.stage(id: library.id, files: [original])
        let source = try #require(results.first?.source)
        #expect(results.count == 1 && results[0].isSuccess)
        #expect(fileManager.fileExists(atPath: original.path))
        let managedCopy = try await store.sourceURL(libraryID: library.id, sourceID: source.id)
        #expect(managedCopy.path != original.path && managedCopy.path.hasPrefix(globalRoot.path))
        #expect(try String(contentsOf: managedCopy, encoding: .utf8) == "PRIVATE_GLOBAL_CORPUS")

        let copies = try fileManager.contentsOfDirectory(
            at: globalRoot.appendingPathComponent(library.id.uuidString).appendingPathComponent("Sources"),
            includingPropertiesForKeys: nil
        )
        #expect(copies.count == 1)

        try await store.setActive(ids: [library.id, UUID(), library.id], workspace: workspaceA)
        #expect(try await store.activeIDs(workspace: workspaceA) == [library.id])
        #expect(try await store.activeIDs(workspace: workspaceB) == [])
        try await store.setActive(ids: [], workspace: workspaceB)
        #expect(try await store.activeIDs(workspace: workspaceA) == [library.id])

        let selection = try Data(contentsOf: workspaceA.appendingPathComponent(".aipaper/knowledge.json"))
        #expect(selection.range(of: Data("PRIVATE_GLOBAL_CORPUS".utf8)) == nil)
    }

    @Test func pendingSourcesAreInvisibleUntilBuilt() async throws {
        let folder = temporaryFolder("pending")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Physics")
        let file = try write(
            "Quantum entanglement provides a distinctive searchable phrase.",
            named: "quantum.txt",
            in: folder.appendingPathComponent("Input")
        )
        let results = try await store.stage(id: library.id, files: [file])
        let source = try #require(results.first?.source)
        try fileManager.removeItem(at: file) // Building uses the global copy, not the original.

        #expect(try await store.search(query: "entanglement", libraryIDs: [library.id]).isEmpty)
        let report = try await store.build(id: library.id)
        #expect(report.addedSources == 1 && report.failedSources == 0 && report.addedChunks > 0)
        let hits = try await store.search(query: "entanglement", libraryIDs: [library.id])
        let hit = try #require(hits.first)
        #expect(hit.libraryID == library.id && hit.libraryName == "Physics")
        #expect(hit.sourceID == source.id && hit.sourceName == "quantum.txt")
        #expect(hit.snippet.contains("entanglement") && hit.score > 0)
        #expect(try await store.get(id: library.id).sources[0].status == .indexed)
    }

    @Test func incrementalBuildPreservesExistingChunks() async throws {
        let folder = temporaryFolder("incremental")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Library")
        let input = folder.appendingPathComponent("Input")
        let first = try write("Photosynthesis converts light into stored chemical energy.", named: "one.md", in: input)
        _ = try await store.stage(id: library.id, files: [first])
        _ = try await store.build(id: library.id)
        let oldHit = try #require(try await store.search(query: "photosynthesis", libraryIDs: [library.id]).first)

        let second = try write("Granular convection separates particles by size.", named: "two.md", in: input)
        _ = try await store.stage(id: library.id, files: [second])
        let report = try await store.build(id: library.id)
        #expect(report.addedSources == 1 && report.skippedSources == 1 && report.failedSources == 0)
        let preserved = try #require(try await store.search(query: "photosynthesis", libraryIDs: [library.id]).first)
        #expect(preserved.chunkID == oldHit.chunkID)
        #expect(try await !store.search(query: "granular", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.get(id: library.id).sources.allSatisfy { $0.status == .indexed })
    }

    @Test func stagingRejectsDuplicatesUnsupportedAndUnsafeFilesIndividually() async throws {
        let folder = temporaryFolder("staging")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Mixed")
        let input = folder.appendingPathComponent("Input")
        let good = try write("A valid document about calderas.", named: "good.md", in: input)
        let other = try write("Another valid document about tessellations.", named: "other.txt", in: input)
        let unsupported = try write("not empty", named: "bad.exe", in: input)
        let empty = try write("", named: "empty.txt", in: input)
        let directory = input.appendingPathComponent("directory.md", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let link = input.appendingPathComponent("link.md")
        try fileManager.createSymbolicLink(at: link, withDestinationURL: good)

        let results = try await store.stage(id: library.id, files: [good, unsupported, other, good, empty, directory, link])
        #expect(results.count == 7)
        #expect(results.filter(\.isSuccess).count == 2)
        #expect(results[1].error?.contains("not supported") == true)
        #expect(results[3].error?.contains("already present") == true)
        #expect(results[4].error != nil && results[5].error != nil && results[6].error != nil)
        #expect(try await store.get(id: library.id).sources.count == 2)
        let report = try await store.build(id: library.id)
        #expect(report.addedSources == 2 && report.failedSources == 0)
    }

    @Test func staleFingerprintRejectsTheWholeBuild() async throws {
        let folder = temporaryFolder("fingerprint")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Authorized")
        let input = folder.appendingPathComponent("Input")
        let first = try write("The first authorized source mentions aardvarks.", named: "first.txt", in: input)
        _ = try await store.stage(id: library.id, files: [first])
        let authorized = try await store.pendingFingerprint(id: library.id)
        let second = try write("A later unauthorized source mentions xylophones.", named: "second.txt", in: input)
        _ = try await store.stage(id: library.id, files: [second])
        let current = try await store.pendingFingerprint(id: library.id)
        #expect(current != authorized)

        do {
            _ = try await store.build(id: library.id, expectedFingerprint: authorized)
            Issue.record("A stale fingerprint must reject the build")
        } catch {
            #expect(error as? KnowledgeError == .fingerprintMismatch(expected: authorized, actual: current))
        }
        #expect(try await store.search(query: "aardvarks", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.search(query: "xylophones", libraryIDs: [library.id]).isEmpty)

        let report = try await store.build(id: library.id, expectedFingerprint: current)
        #expect(report.addedSources == 2 && report.failedSources == 0)
    }

    @Test func removingSourceAlsoRemovesItsIndexEntries() async throws {
        let folder = temporaryFolder("remove")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Removable")
        let input = folder.appendingPathComponent("Input")
        let remove = try write("A source about xenoliths will be removed.", named: "remove.md", in: input)
        let keep = try write("A source about watersheds will remain.", named: "keep.md", in: input)
        let results = try await store.stage(id: library.id, files: [remove, keep])
        let removedID = try #require(results[0].source?.id)
        _ = try await store.build(id: library.id)
        #expect(try await !store.search(query: "xenoliths", libraryIDs: [library.id]).isEmpty)

        try await store.removeSource(libraryID: library.id, sourceID: removedID)
        #expect(try await store.search(query: "xenoliths", libraryIDs: [library.id]).isEmpty)
        #expect(try await !store.search(query: "watersheds", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.get(id: library.id).sources.map(\.id) == [results[1].source?.id].compactMap { $0 })
    }

    @Test func ChineseEnglishQueriesAndExplicitLibraryScope() async throws {
        let folder = temporaryFolder("queries")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let selected = try await store.create(name: "选中知识库")
        let other = try await store.create(name: "其他知识库")
        let input = folder.appendingPathComponent("Input")
        let chinese = try write("全局知识库支持中文检索，量子计算提供新的研究方法。", named: "中文.md", in: input)
        let english = try write("Knowledge graphs organise reusable research evidence.", named: "english.md", in: input)
        let elsewhere = try write("Knowledge outside the selected library must not leak.", named: "other.txt", in: input)
        _ = try await store.stage(id: selected.id, files: [chinese, english])
        _ = try await store.stage(id: other.id, files: [elsewhere])
        _ = try await store.build(id: selected.id)
        _ = try await store.build(id: other.id)

        let chineseHits = try await store.search(query: "知识库", libraryIDs: [selected.id])
        #expect(chineseHits.contains { $0.snippet.contains("知识库") })
        #expect(try await !store.search(query: "知", libraryIDs: [selected.id]).isEmpty)
        #expect(try await !store.search(query: "量子", libraryIDs: [selected.id]).isEmpty)
        #expect(try await !store.search(query: "KNOWLEDGE", libraryIDs: [selected.id]).isEmpty)
        #expect(try await store.search(query: "knowledge", libraryIDs: []).isEmpty)
        let scoped = try await store.search(query: "knowledge", libraryIDs: [selected.id])
        #expect(!scoped.isEmpty && scoped.allSatisfy { $0.libraryID == selected.id })
    }

    @Test func pdfTextIsExtractedFromTheGlobalCopy() async throws {
        let folder = temporaryFolder("pdf")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "PDF Library")
        let pdf = try writePDF(
            "PDF extraction preserves spectroscopy terminology.",
            named: "paper.pdf",
            in: folder.appendingPathComponent("Input")
        )
        _ = try await store.stage(id: library.id, files: [pdf])
        try fileManager.removeItem(at: pdf)
        let report = try await store.build(id: library.id)

        #expect(report.addedSources == 1 && report.failedSources == 0)
        let hit = try #require(try await store.search(query: "spectroscopy", libraryIDs: [library.id]).first)
        #expect(hit.sourceName == "paper.pdf" && hit.snippet.contains("spectroscopy"))
    }

    @Test func failedExtractionStaysPendingAndPreservesOldIndex() async throws {
        let folder = temporaryFolder("failure")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Failures")
        let input = folder.appendingPathComponent("Input")
        let valid = try write("An indexed source about bioluminescence remains searchable.", named: "valid.txt", in: input)
        _ = try await store.stage(id: library.id, files: [valid])
        _ = try await store.build(id: library.id)

        let invalidPDF = input.appendingPathComponent("broken.pdf")
        try Data("%PDF-1.4\nthis is not a complete PDF".utf8).write(to: invalidPDF)
        let results = try await store.stage(id: library.id, files: [invalidPDF])
        let failedID = try #require(results[0].source?.id)
        let report = try await store.build(id: library.id)
        #expect(report.addedSources == 0 && report.skippedSources == 1)
        #expect(report.failedSources == 1 && report.failedSourceIDs == [failedID])
        let failed = try #require(try await store.get(id: library.id).sources.first { $0.id == failedID })
        #expect(failed.status == .pending && failed.error != nil)
        #expect(try await !store.search(query: "bioluminescence", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.search(query: "complete PDF", libraryIDs: [library.id]).isEmpty)
    }

    @Test func stagingAndQueryResourceLimitsAreEnforced() async throws {
        let folder = temporaryFolder("resource-limits")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Limits")
        let input = folder.appendingPathComponent("Input")

        let tooMany = try (0...KnowledgeStore.maximumStageFiles).map { index in
            try write("file \(index)", named: "count-\(index).txt", in: input)
        }
        do {
            _ = try await store.stage(id: library.id, files: tooMany)
            Issue.record("Staging more than the file-count limit must fail")
        } catch {
            #expect(error as? KnowledgeError == .limitExceeded("A single staging operation accepts at most \(KnowledgeStore.maximumStageFiles) files."))
        }
        #expect(try await store.get(id: library.id).sources.isEmpty)

        let chunkSize = KnowledgeStore.maximumTextBytes
        let byteLimited = try (0...25).map { index in
            let contents = String(repeating: "x", count: chunkSize - 8) + String(format: "%08d", index)
            return try write(contents, named: "bytes-\(index).txt", in: input)
        }
        let results = try await store.stage(id: library.id, files: byteLimited)
        #expect(results.count == 26)
        #expect(results.filter(\.isSuccess).count == 25)
        #expect(results.last?.error?.contains("\(KnowledgeStore.maximumStageBytes) bytes") == true)
        #expect(try await store.get(id: library.id).sources.count == 25)

        do {
            _ = try await store.search(query: String(repeating: "q", count: KnowledgeStore.maximumQueryCharacters + 1), libraryIDs: [library.id])
            Issue.record("An overlong query must fail")
        } catch {
            #expect(error as? KnowledgeError == .limitExceeded("A knowledge search accepts at most \(KnowledgeStore.maximumQueryCharacters) characters."))
        }
        do {
            _ = try await store.search(query: "query", libraryIDs: (0...KnowledgeStore.maximumActiveLibraries).map { _ in UUID() })
            Issue.record("Searching more than the active-library limit must fail")
        } catch {
            #expect(error as? KnowledgeError == .limitExceeded("A knowledge search accepts at most \(KnowledgeStore.maximumActiveLibraries) active libraries."))
        }
    }

    @Test func searchResultLimitIsCappedWithoutCollectingEveryHit() async throws {
        let folder = temporaryFolder("result-limit")
        defer { cleanup(folder) }
        let store = KnowledgeStore(root: folder.appendingPathComponent("Global"))
        let library = try await store.create(name: "Top K")
        let text = String(repeating: "sharedtoken 0123456789. ", count: 65_000)
        let file = try write(text, named: "many-chunks.txt", in: folder.appendingPathComponent("Input"))
        _ = try await store.stage(id: library.id, files: [file])
        let report = try await store.build(id: library.id)
        #expect(report.failedSources == 0 && report.addedChunks > 100)
        let hits = try await store.search(query: "sharedtoken", libraryIDs: [library.id], limit: 500)
        #expect(hits.count == 100)
        #expect(hits.map(\.score) == hits.map(\.score).sorted(by: >))
    }

    @Test func symbolicLinkRootIsRejected() async throws {
        let folder = temporaryFolder("root-symlink")
        defer { cleanup(folder) }
        let actual = folder.appendingPathComponent("Actual", isDirectory: true)
        let link = folder.appendingPathComponent("LinkedRoot", isDirectory: true)
        try fileManager.createDirectory(at: actual, withIntermediateDirectories: true)
        try fileManager.createSymbolicLink(at: link, withDestinationURL: actual)
        let store = KnowledgeStore(root: link)

        do {
            _ = try await store.create(name: "Unsafe")
            Issue.record("A symbolic-link root must be rejected")
        } catch {
            #expect(error as? KnowledgeError == .unsafePath(link.path))
        }
        #expect(try fileManager.contentsOfDirectory(atPath: actual.path).isEmpty)
    }
}
