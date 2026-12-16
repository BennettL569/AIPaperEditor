import Darwin
import Foundation
import KnowledgeCore
import Testing

@Suite("KnowledgeCLI")
struct KnowledgeCLITests {
    private struct Fixture {
        let folder: URL
        let root: URL
        let workspace: URL
    }

    private struct CLIResult {
        let status: Int32
        let stdout: String
        let stderr: String
    }

    private final class RunningCLI {
        let process: Process
        let standardOutput: Pipe
        let standardError: Pipe

        init(process: Process, standardOutput: Pipe, standardError: Pipe) {
            self.process = process
            self.standardOutput = standardOutput
            self.standardError = standardError
        }

        var isRunning: Bool { process.isRunning }

        func finish(timeout: TimeInterval = 120) throws -> CLIResult {
            let deadline = Date().addingTimeInterval(timeout)
            while process.isRunning {
                guard Date() < deadline else {
                    process.terminate()
                    process.waitUntilExit()
                    throw NSError(
                        domain: "KnowledgeCLITests",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "PaperKnowledge did not exit within \(timeout) seconds."]
                    )
                }
                Thread.sleep(forTimeInterval: 0.01)
            }
            let output = standardOutput.fileHandleForReading.readDataToEndOfFile()
            let error = standardError.fileHandleForReading.readDataToEndOfFile()
            return CLIResult(
                status: process.terminationStatus,
                stdout: String(decoding: output, as: UTF8.self),
                stderr: String(decoding: error, as: UTF8.self)
            )
        }

        deinit {
            if process.isRunning {
                process.terminate()
            }
        }
    }

    private final class ExclusiveStoreLock {
        private var descriptor: Int32 = -1

        init(root: URL) throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let url = root.appendingPathComponent(".knowledge.lock", isDirectory: false)
            let descriptor = url.path.withCString {
                Darwin.open($0, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
            }
            guard descriptor >= 0 else {
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(errno),
                    userInfo: [NSLocalizedDescriptionKey: "Could not open \(url.path)."]
                )
            }
            guard flock(descriptor, LOCK_EX) == 0 else {
                let code = errno
                _ = Darwin.close(descriptor)
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(code),
                    userInfo: [NSLocalizedDescriptionKey: "Could not lock \(url.path)."]
                )
            }
            self.descriptor = descriptor
        }

        func unlock() {
            guard descriptor >= 0 else { return }
            let descriptor = self.descriptor
            self.descriptor = -1
            _ = flock(descriptor, LOCK_UN)
            _ = Darwin.close(descriptor)
        }

        deinit {
            unlock()
        }
    }

    private struct LibraryPayload: Decodable {
        let id: UUID
        let name: String
        let pendingCount: Int
        let indexedCount: Int
    }

    private struct ListPayload: Decodable {
        let activeOnly: Bool
        let libraries: [LibraryPayload]
    }

    private struct StatusPayload: Decodable {
        let id: UUID
        let pendingFingerprint: String
        let pendingCount: Int
        let indexedCount: Int
    }

    private struct StagePayload: Decodable {
        struct Item: Decodable {
            let success: Bool
            let sourceID: UUID?
            let sourceName: String?
            let error: String?
        }
        let succeeded: Int
        let failed: Int
        let results: [Item]
    }

    private struct HitPayload: Decodable {
        let libraryID: UUID
        let libraryName: String
        let sourceName: String
        let snippet: String
        let score: Double
    }

    private struct SearchPayload: Decodable {
        let libraryIDs: [UUID]
        let hits: [HitPayload]
    }

    private struct BuildPayload: Decodable {
        let pendingFingerprint: String
        let addedSources: Int
        let skippedSources: Int
        let failedSources: Int
        let addedChunks: Int
        let grantConsumed: Bool
    }

    private struct GrantPayload: Encodable {
        let formatVersion: Int
        let libraryID: String
        let pendingFingerprint: String
        let createdAt: String
    }

    private let fileManager = FileManager.default

    private func fixture(_ label: String) throws -> Fixture {
        let folder = fileManager.temporaryDirectory.appendingPathComponent(
            "KnowledgeCLITests-\(label)-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        return Fixture(
            folder: folder,
            root: folder.appendingPathComponent("Global", isDirectory: true),
            workspace: folder.appendingPathComponent("Workspace", isDirectory: true)
        )
    }

    private func cleanup(_ fixture: Fixture) {
        try? fileManager.removeItem(at: fixture.folder)
    }

    private func write(_ contents: String, named name: String, in fixture: Fixture) throws -> URL {
        let input = fixture.folder.appendingPathComponent("Input", isDirectory: true)
        try fileManager.createDirectory(at: input, withIntermediateDirectories: true)
        let url = input.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func start(
        _ arguments: [String],
        in fixture: Fixture
    ) throws -> RunningCLI {
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let binary = packageRoot.appendingPathComponent(".build/release/PaperKnowledge")
        try #require(
            fileManager.fileExists(atPath: binary.path),
            "Build the release PaperKnowledge target before running KnowledgeCLITests."
        )

        let process = Process()
        process.executableURL = binary
        process.arguments = arguments
        process.currentDirectoryURL = fixture.folder
        var environment = ProcessInfo.processInfo.environment
        environment["PAPER_KNOWLEDGE_HOME"] = fixture.root.path
        environment["PAPER_WORKSPACE"] = fixture.workspace.path
        process.environment = environment
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.standardOutput = standardOutput
        process.standardError = standardError
        try process.run()
        return RunningCLI(
            process: process,
            standardOutput: standardOutput,
            standardError: standardError
        )
    }

    private func run(
        _ arguments: [String],
        in fixture: Fixture
    ) throws -> CLIResult {
        try start(arguments, in: fixture).finish()
    }

    private func buildClaimURLs(in fixture: Fixture) throws -> [URL] {
        let directory = fixture.workspace.appendingPathComponent(".aipaper", isDirectory: true)
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        return try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter {
                $0.lastPathComponent.hasPrefix(".knowledge-build-claim-") &&
                    $0.pathExtension == "json"
            }
            .sorted { $0.path < $1.path }
    }

    private func waitForBuildClaim(
        in fixture: Fixture,
        timeout: TimeInterval = 30
    ) throws -> URL {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let claim = try buildClaimURLs(in: fixture).first {
                return claim
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        throw NSError(
            domain: "KnowledgeCLITests",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "PaperKnowledge did not claim its grant within \(timeout) seconds."]
        )
    }

    private func largeDocument(token: String, targetBytes: Int = 1_500_000) -> String {
        let paragraph = """
        Knowledge CLI concurrency regression text with unique token \(token). \
        The authorized snapshot must remain consistent across independent processes.

        """
        return String(
            repeating: paragraph,
            count: max(1, targetBytes / paragraph.utf8.count)
        )
    }

    private func decode<T: Decodable>(_ type: T.Type, from result: CLIResult) throws -> T {
        try JSONDecoder().decode(type, from: Data(result.stdout.utf8))
    }

    private func createLibrary(_ name: String, in fixture: Fixture) throws -> LibraryPayload {
        let result = try run(["create", name, "--json"], in: fixture)
        #expect(result.status == 0)
        return try decode(LibraryPayload.self, from: result)
    }

    @discardableResult
    private func writeGrant(
        in fixture: Fixture,
        requestedID: UUID,
        grantedID: UUID? = nil,
        fingerprint: String,
        formatVersion: Int = 1,
        createdAt: Date = Date()
    ) throws -> URL {
        let directory = fixture.workspace.appendingPathComponent(".aipaper", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("knowledge-build.json")
        let temporary = directory.appendingPathComponent(
            ".knowledge-build-test-\(UUID().uuidString).tmp",
            isDirectory: false
        )
        let grant = GrantPayload(
            formatVersion: formatVersion,
            libraryID: (grantedID ?? requestedID).uuidString,
            pendingFingerprint: fingerprint,
            createdAt: ISO8601DateFormatter().string(from: createdAt)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            try encoder.encode(grant).write(to: temporary)
            let renamed = temporary.path.withCString { source in
                url.path.withCString { destination in
                    Darwin.rename(source, destination)
                }
            }
            guard renamed == 0 else {
                throw NSError(
                    domain: NSPOSIXErrorDomain,
                    code: Int(errno),
                    userInfo: [NSLocalizedDescriptionKey: "Could not atomically replace \(url.path)."]
                )
            }
            return url
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    @discardableResult
    private func writeCurrentGrant(
        in fixture: Fixture,
        id: UUID,
        fingerprint: String? = nil,
        formatVersion: Int = 1
    ) async throws -> URL {
        let current = try await KnowledgeStore(root: fixture.root).pendingFingerprint(id: id)
        return try writeGrant(
            in: fixture,
            requestedID: id,
            fingerprint: fingerprint ?? current,
            formatVersion: formatVersion
        )
    }

    @Test func createListStatusHelpAndUnknownCommand() async throws {
        let fixture = try fixture("create-list")
        defer { cleanup(fixture) }
        let created = try createLibrary("CLI Research", in: fixture)
        #expect(created.name == "CLI Research")
        #expect(created.pendingCount == 0 && created.indexedCount == 0)

        let global = try run(["list", "--json"], in: fixture)
        #expect(global.status == 0)
        let globalList = try decode(ListPayload.self, from: global)
        #expect(globalList.activeOnly == false)
        #expect(globalList.libraries.map(\.id) == [created.id])

        let active = try run(["list", "--active", "--json"], in: fixture)
        #expect(active.status == 0)
        let activeList = try decode(ListPayload.self, from: active)
        #expect(activeList.activeOnly && activeList.libraries.isEmpty)

        let status = try run(["status", created.id.uuidString, "--json"], in: fixture)
        #expect(status.status == 0)
        let statusPayload = try decode(StatusPayload.self, from: status)
        #expect(statusPayload.id == created.id)
        #expect(statusPayload.pendingCount == 0 && statusPayload.indexedCount == 0)
        #expect(statusPayload.pendingFingerprint.isEmpty == false)

        let help = try run([], in: fixture)
        #expect(help.status == 0 && help.stdout.contains("paper-knowledge build"))
        let unknown = try run(["not-a-command"], in: fixture)
        #expect(unknown.status != 0 && unknown.stderr.contains("Unknown command"))
    }

    @Test func partialStagingKeepsSuccessesAndPendingSourcesStayInvisible() async throws {
        let fixture = try fixture("stage-pending")
        defer { cleanup(fixture) }
        let library = try createLibrary("Staging", in: fixture)
        let good = try write(
            "A pending document contains the unique term quixoticneedle.",
            named: "pending.md",
            in: fixture
        )
        let unsupported = try write("not empty", named: "unsupported.exe", in: fixture)

        let staged = try run([
            "stage", library.id.uuidString, good.path, unsupported.path, "--json"
        ], in: fixture)
        #expect(staged.status != 0)
        let stagedPayload = try decode(StagePayload.self, from: staged)
        #expect(stagedPayload.succeeded == 1 && stagedPayload.failed == 1)
        #expect(stagedPayload.results.count == 2)
        #expect(stagedPayload.results[0].success && stagedPayload.results[0].error == nil)
        #expect(stagedPayload.results[1].success == false && stagedPayload.results[1].error != nil)

        let status = try run(["status", library.id.uuidString, "--json"], in: fixture)
        let statusPayload = try decode(StatusPayload.self, from: status)
        #expect(statusPayload.pendingCount == 1 && statusPayload.indexedCount == 0)

        let store = KnowledgeStore(root: fixture.root)
        try await store.setActive(ids: [library.id], workspace: fixture.workspace)
        let direct = try run([
            "search", library.id.uuidString, "quixoticneedle", "--json"
        ], in: fixture)
        #expect(direct.status == 0)
        #expect(try decode(SearchPayload.self, from: direct).hits.isEmpty)
        let active = try run(["search", "--active", "quixoticneedle", "--json"], in: fixture)
        #expect(active.status == 0)
        #expect(try decode(SearchPayload.self, from: active).hits.isEmpty)

        let activeList = try run(["list", "--active", "--json"], in: fixture)
        let listed = try decode(ListPayload.self, from: activeList)
        #expect(listed.libraries.count == 1)
        #expect(listed.libraries[0].pendingCount == 1 && listed.libraries[0].indexedCount == 0)
    }

    @Test func buildRejectsMissingForgedAndMismatchedGrantsThenConsumesValidGrant() async throws {
        let fixture = try fixture("grant-validation")
        defer { cleanup(fixture) }
        let library = try createLibrary("Authorized", in: fixture)
        let source = try write(
            "An authorized source mentions aardvarkauthorization.",
            named: "authorized.txt",
            in: fixture
        )
        let staged = try run(["stage", library.id.uuidString, source.path], in: fixture)
        #expect(staged.status == 0)
        let grantURL = fixture.workspace.appendingPathComponent(".aipaper/knowledge-build.json")

        let missing = try run(["build", library.id.uuidString], in: fixture)
        #expect(missing.status != 0 && missing.stderr.contains("authorization is missing"))

        _ = try await writeCurrentGrant(in: fixture, id: library.id, formatVersion: 2)
        let wrongVersion = try run(["build", library.id.uuidString], in: fixture)
        #expect(wrongVersion.status != 0 && fileManager.fileExists(atPath: grantURL.path))

        let current = try await KnowledgeStore(root: fixture.root).pendingFingerprint(id: library.id)
        _ = try writeGrant(
            in: fixture,
            requestedID: library.id,
            grantedID: UUID(),
            fingerprint: current
        )
        let wrongLibrary = try run(["build", library.id.uuidString], in: fixture)
        #expect(wrongLibrary.status != 0 && fileManager.fileExists(atPath: grantURL.path))

        _ = try writeGrant(
            in: fixture,
            requestedID: library.id,
            fingerprint: String(repeating: "0", count: 64)
        )
        let wrongFingerprint = try run(["build", library.id.uuidString], in: fixture)
        #expect(wrongFingerprint.status != 0 && fileManager.fileExists(atPath: grantURL.path))

        _ = try writeGrant(in: fixture, requestedID: library.id, fingerprint: current)
        let bypass = try run(["build", library.id.uuidString, "--yes"], in: fixture)
        #expect(bypass.status != 0 && fileManager.fileExists(atPath: grantURL.path))

        let built = try run(["build", library.id.uuidString, "--json"], in: fixture)
        #expect(built.status == 0)
        let report = try decode(BuildPayload.self, from: built)
        #expect(report.addedSources == 1 && report.failedSources == 0 && report.grantConsumed)
        #expect(fileManager.fileExists(atPath: grantURL.path) == false)

        _ = try writeGrant(in: fixture, requestedID: library.id, fingerprint: current)
        let noPending = try run(["build", library.id.uuidString], in: fixture)
        #expect(noPending.status != 0 && noPending.stderr.contains("no pending sources"))
        #expect(fileManager.fileExists(atPath: grantURL.path))
    }

    @Test func failedSourceBuildRetainsGrantForDiagnosis() async throws {
        let fixture = try fixture("failed-build")
        defer { cleanup(fixture) }
        let library = try createLibrary("Broken PDF", in: fixture)
        let input = fixture.folder.appendingPathComponent("Input", isDirectory: true)
        try fileManager.createDirectory(at: input, withIntermediateDirectories: true)
        let pdf = input.appendingPathComponent("broken.pdf")
        try Data("%PDF-1.4\nnot a complete PDF".utf8).write(to: pdf)
        let staged = try run(["stage", library.id.uuidString, pdf.path], in: fixture)
        #expect(staged.status == 0)
        let grant = try await writeCurrentGrant(in: fixture, id: library.id)

        let built = try run(["build", library.id.uuidString, "--json"], in: fixture)
        #expect(built.status != 0)
        let report = try decode(BuildPayload.self, from: built)
        #expect(report.failedSources == 1 && report.grantConsumed == false)
        #expect(fileManager.fileExists(atPath: grant.path))
        let source = try await KnowledgeStore(root: fixture.root).get(id: library.id).sources[0]
        #expect(source.status == .pending && source.error != nil)
    }

    @Test func activationControlsDirectAndActiveSearchScope() async throws {
        let fixture = try fixture("activation")
        defer { cleanup(fixture) }
        let first = try createLibrary("First Active", in: fixture)
        let second = try createLibrary("Second Inactive", in: fixture)
        let firstFile = try write(
            "Shared activationterm and firstonlytoken.",
            named: "first.txt",
            in: fixture
        )
        let secondFile = try write(
            "Shared activationterm and secondonlytoken.",
            named: "second.txt",
            in: fixture
        )
        let store = KnowledgeStore(root: fixture.root)
        _ = try await store.stage(id: first.id, files: [firstFile])
        _ = try await store.stage(id: second.id, files: [secondFile])
        _ = try await store.build(id: first.id)
        _ = try await store.build(id: second.id)

        let refused = try run([
            "search", first.id.uuidString, "activationterm", "--json"
        ], in: fixture)
        #expect(refused.status != 0 && refused.stderr.contains("not active"))
        let noneActive = try run(["search", "--active", "activationterm", "--json"], in: fixture)
        #expect(noneActive.status == 0)
        #expect(try decode(SearchPayload.self, from: noneActive).hits.isEmpty)

        try await store.setActive(ids: [first.id], workspace: fixture.workspace)
        let direct = try run([
            "search", first.id.uuidString, "activationterm", "--json"
        ], in: fixture)
        #expect(direct.status == 0)
        let directHits = try decode(SearchPayload.self, from: direct).hits
        #expect(directHits.count == 1 && directHits[0].libraryID == first.id)
        #expect(directHits[0].libraryName == first.name)
        #expect(directHits[0].sourceName == "first.txt")
        #expect(directHits[0].snippet.contains("activationterm") && directHits[0].score > 0)

        let stillRefused = try run([
            "search", second.id.uuidString, "activationterm"
        ], in: fixture)
        #expect(stillRefused.status != 0)
        let active = try run(["search", "--active", "activationterm", "--json"], in: fixture)
        let activePayload = try decode(SearchPayload.self, from: active)
        #expect(activePayload.libraryIDs == [first.id])
        #expect(activePayload.hits.map(\.libraryID) == [first.id])

        try await store.setActive(ids: [first.id, second.id], workspace: fixture.workspace)
        let both = try run(["search", "--active", "activationterm", "--json"], in: fixture)
        let bothHits = try decode(SearchPayload.self, from: both).hits
        #expect(Set(bothHits.map(\.libraryID)) == Set([first.id, second.id]))
        let secondAllowed = try run([
            "search", second.id.uuidString, "secondonlytoken", "--json"
        ], in: fixture)
        #expect(secondAllowed.status == 0)
        #expect(try decode(SearchPayload.self, from: secondAllowed).hits.count == 1)
    }

    @Test func incrementalStageNeedsFreshGrantAndPreservesExistingHits() async throws {
        let fixture = try fixture("incremental")
        defer { cleanup(fixture) }
        let library = try createLibrary("Incremental", in: fixture)
        let store = KnowledgeStore(root: fixture.root)
        try await store.setActive(ids: [library.id], workspace: fixture.workspace)
        let first = try write(
            "The first indexed source contains photosynthesiscli.",
            named: "first.md",
            in: fixture
        )
        #expect(try run(["stage", library.id.uuidString, first.path], in: fixture).status == 0)
        let firstFingerprint = try await store.pendingFingerprint(id: library.id)
        _ = try writeGrant(in: fixture, requestedID: library.id, fingerprint: firstFingerprint)
        #expect(try run(["build", library.id.uuidString], in: fixture).status == 0)

        let second = try write(
            "The incremental source contains granularclitoken.",
            named: "second.md",
            in: fixture
        )
        #expect(try run(["stage", library.id.uuidString, second.path], in: fixture).status == 0)
        let staleGrant = try writeGrant(
            in: fixture,
            requestedID: library.id,
            fingerprint: firstFingerprint
        )
        let stale = try run(["build", library.id.uuidString], in: fixture)
        #expect(stale.status != 0 && fileManager.fileExists(atPath: staleGrant.path))

        let pending = try run([
            "search", library.id.uuidString, "granularclitoken", "--json"
        ], in: fixture)
        #expect(try decode(SearchPayload.self, from: pending).hits.isEmpty)
        let old = try run([
            "search", library.id.uuidString, "photosynthesiscli", "--json"
        ], in: fixture)
        #expect(try decode(SearchPayload.self, from: old).hits.count == 1)

        _ = try await writeCurrentGrant(in: fixture, id: library.id)
        let rebuilt = try run(["build", library.id.uuidString, "--json"], in: fixture)
        #expect(rebuilt.status == 0)
        let report = try decode(BuildPayload.self, from: rebuilt)
        #expect(report.addedSources == 1 && report.skippedSources == 1)
        #expect(report.failedSources == 0 && report.grantConsumed)
        #expect(fileManager.fileExists(atPath: staleGrant.path) == false)

        let updated = try run([
            "search", "--active", "granularclitoken", "--json"
        ], in: fixture)
        #expect(try decode(SearchPayload.self, from: updated).hits.count == 1)
        let preserved = try run([
            "search", library.id.uuidString, "photosynthesiscli", "--json"
        ], in: fixture)
        #expect(try decode(SearchPayload.self, from: preserved).hits.count == 1)
        let status = try run(["status", library.id.uuidString, "--json"], in: fixture)
        let statusPayload = try decode(StatusPayload.self, from: status)
        #expect(statusPayload.pendingCount == 0 && statusPayload.indexedCount == 2)
    }

    @Test func KnowledgeCLIConcurrentStagesPreserveBothSources() async throws {
        let fixture = try fixture("concurrent-stages")
        defer { cleanup(fixture) }
        let library = try createLibrary("Concurrent Staging", in: fixture)
        let firstFile = try write(
            largeDocument(token: "firstconcurrentstagetoken", targetBytes: 600_000),
            named: "first-concurrent.md",
            in: fixture
        )
        let secondFile = try write(
            largeDocument(token: "secondconcurrentstagetoken", targetBytes: 600_000),
            named: "second-concurrent.md",
            in: fixture
        )

        // Neither writer can finish before both independent processes have started.
        let storeLock = try ExclusiveStoreLock(root: fixture.root)
        defer { storeLock.unlock() }
        let first = try start([
            "stage", library.id.uuidString, firstFile.path, "--json"
        ], in: fixture)
        let second = try start([
            "stage", library.id.uuidString, secondFile.path, "--json"
        ], in: fixture)
        #expect(first.isRunning && second.isRunning)
        storeLock.unlock()

        let firstResult = try first.finish()
        let secondResult = try second.finish()
        #expect(firstResult.status == 0)
        #expect(secondResult.status == 0)
        let firstPayload = try decode(StagePayload.self, from: firstResult)
        let secondPayload = try decode(StagePayload.self, from: secondResult)
        #expect(firstPayload.succeeded == 1 && firstPayload.failed == 0)
        #expect(secondPayload.succeeded == 1 && secondPayload.failed == 0)

        let finalLibrary = try await KnowledgeStore(root: fixture.root).get(id: library.id)
        #expect(finalLibrary.sources.count == 2)
        #expect(Set(finalLibrary.sources.map(\.originalName)) == Set([
            "first-concurrent.md", "second-concurrent.md"
        ]))
        #expect(finalLibrary.sources.allSatisfy { $0.status == .pending })
        let stagedIDs = Set(
            (firstPayload.results + secondPayload.results).compactMap(\.sourceID)
        )
        #expect(stagedIDs == Set(finalLibrary.sources.map(\.id)))
    }

    @Test func KnowledgeCLIStageDuringBuildHonorsAuthorizedFingerprint() async throws {
        let fixture = try fixture("stage-during-build")
        defer { cleanup(fixture) }
        let library = try createLibrary("Authorized Concurrent Batch", in: fixture)
        let store = KnowledgeStore(root: fixture.root)
        let originalFile = try write(
            largeDocument(token: "authorizedbatchtoken"),
            named: "authorized-batch.md",
            in: fixture
        )
        #expect(try run([
            "stage", library.id.uuidString, originalFile.path
        ], in: fixture).status == 0)
        let originalLibrary = try await store.get(id: library.id)
        let originalSource = try #require(originalLibrary.sources.first)
        let authorizedFingerprint = try await store.pendingFingerprint(id: library.id)
        let grantURL = try writeGrant(
            in: fixture,
            requestedID: library.id,
            fingerprint: authorizedFingerprint
        )
        let authorizedGrantData = try Data(contentsOf: grantURL)
        let laterFile = try write(
            "This source arrived during the build and contains laterunauthorizedtoken.",
            named: "later-unauthorized.md",
            in: fixture
        )

        // The claimed build and the stage are both in flight before the store lock is released.
        let storeLock = try ExclusiveStoreLock(root: fixture.root)
        defer { storeLock.unlock() }
        let build = try start([
            "build", library.id.uuidString, "--json"
        ], in: fixture)
        _ = try waitForBuildClaim(in: fixture)
        let stage = try start([
            "stage", library.id.uuidString, laterFile.path, "--json"
        ], in: fixture)
        #expect(build.isRunning && stage.isRunning)
        storeLock.unlock()

        let buildResult = try build.finish()
        let stageResult = try stage.finish()
        #expect(stageResult.status == 0)
        let stagePayload = try decode(StagePayload.self, from: stageResult)
        #expect(stagePayload.succeeded == 1 && stagePayload.failed == 0)
        let laterSourceID = try #require(stagePayload.results.first?.sourceID)

        let finalLibrary = try await store.get(id: library.id)
        #expect(finalLibrary.sources.count == 2)
        #expect(Set(finalLibrary.sources.map(\.id)) == Set([
            originalSource.id, laterSourceID
        ]))
        let finalOriginal = try #require(finalLibrary.sources.first {
            $0.id == originalSource.id
        })
        let finalLater = try #require(finalLibrary.sources.first {
            $0.id == laterSourceID
        })
        #expect(finalOriginal.hash == originalSource.hash)
        #expect(finalLater.status == .pending)

        if buildResult.status == 0 {
            // The build captured the authorized old batch; staging committed afterwards.
            let report = try decode(BuildPayload.self, from: buildResult)
            #expect(report.pendingFingerprint == authorizedFingerprint)
            #expect(report.addedSources == 1 && report.skippedSources == 0)
            #expect(report.failedSources == 0 && report.grantConsumed)
            #expect(finalOriginal.status == .indexed)
            #expect(fileManager.fileExists(atPath: grantURL.path) == false)
        } else {
            // Staging won before validation/build; the old grant cannot authorize the new set.
            #expect(buildResult.stderr.localizedCaseInsensitiveContains("fingerprint") ||
                buildResult.stderr.contains("Pending sources changed"))
            #expect(fileManager.fileExists(atPath: grantURL.path))
            #expect(try Data(contentsOf: grantURL) == authorizedGrantData)
        }
        #expect(try buildClaimURLs(in: fixture).isEmpty)
        let laterHits = try await store.search(
            query: "laterunauthorizedtoken",
            libraryIDs: [library.id]
        )
        #expect(laterHits.isEmpty)
    }

    @Test func KnowledgeCLIConcurrentBuildsConsumeGrantOnlyOnce() async throws {
        let fixture = try fixture("single-grant-consumer")
        defer { cleanup(fixture) }
        let library = try createLibrary("Single Grant Consumer", in: fixture)
        let store = KnowledgeStore(root: fixture.root)
        let source = try write(
            "Only one authorized build may index singlegranttoken.",
            named: "single-grant.md",
            in: fixture
        )
        #expect(try run([
            "stage", library.id.uuidString, source.path
        ], in: fixture).status == 0)
        let authorizedFingerprint = try await store.pendingFingerprint(id: library.id)
        let grantURL = try writeGrant(
            in: fixture,
            requestedID: library.id,
            fingerprint: authorizedFingerprint
        )

        let storeLock = try ExclusiveStoreLock(root: fixture.root)
        defer { storeLock.unlock() }
        let first = try start([
            "build", library.id.uuidString, "--json"
        ], in: fixture)
        _ = try waitForBuildClaim(in: fixture)
        let second = try start([
            "build", library.id.uuidString, "--json"
        ], in: fixture)

        // The second process loses the claim while the first is still unable to build.
        let secondResult = try second.finish(timeout: 30)
        #expect(secondResult.status != 0)
        #expect(secondResult.stderr.localizedCaseInsensitiveContains("authorization"))
        #expect(first.isRunning)
        storeLock.unlock()
        let firstResult = try first.finish()
        #expect(firstResult.status == 0)

        let report = try decode(BuildPayload.self, from: firstResult)
        #expect(report.pendingFingerprint == authorizedFingerprint)
        #expect(report.addedSources == 1 && report.skippedSources == 0)
        #expect(report.failedSources == 0 && report.addedChunks > 0)
        #expect(report.grantConsumed)
        #expect(fileManager.fileExists(atPath: grantURL.path) == false)
        #expect(try buildClaimURLs(in: fixture).isEmpty)

        let finalLibrary = try await store.get(id: library.id)
        let onlySource = try #require(finalLibrary.sources.first)
        #expect(finalLibrary.sources.count == 1)
        #expect(onlySource.status == .indexed)
        let hits = try await store.search(
            query: "singlegranttoken",
            libraryIDs: [library.id]
        )
        #expect(hits.count == 1)
        #expect(hits.first?.sourceID == onlySource.id)
    }

    @Test func KnowledgeCLIClaimedBuildNeverDeletesOrOverwritesNewGrant() async throws {
        for shouldFail in [false, true] {
            let fixture = try fixture(shouldFail ? "new-grant-failed" : "new-grant-success")
            defer { cleanup(fixture) }
            let library = try createLibrary("Newer Grant Preservation", in: fixture)
            let source = try write(
                shouldFail
                    ? "%PDF-1.4\nnot a complete PDF"
                    : "A valid build must preserve a newer grant with newgranttoken.",
                named: shouldFail ? "broken.pdf" : "valid.md",
                in: fixture
            )
            #expect(try run([
                "stage", library.id.uuidString, source.path
            ], in: fixture).status == 0)
            let store = KnowledgeStore(root: fixture.root)
            let authorizedFingerprint = try await store.pendingFingerprint(id: library.id)
            _ = try writeGrant(
                in: fixture,
                requestedID: library.id,
                fingerprint: authorizedFingerprint
            )

            let storeLock = try ExclusiveStoreLock(root: fixture.root)
            defer { storeLock.unlock() }
            let build = try start([
                "build", library.id.uuidString, "--json"
            ], in: fixture)
            let claimURL = try waitForBuildClaim(in: fixture)
            let claimedGrantData = try Data(contentsOf: claimURL)
            #expect(build.isRunning)

            // Simulate the App atomically publishing a distinguishable newer authorization.
            let newGrantURL = try writeGrant(
                in: fixture,
                requestedID: library.id,
                fingerprint: authorizedFingerprint,
                createdAt: Date(timeIntervalSince1970: shouldFail ? 1_800_000_001 : 1_800_000_000)
            )
            let newGrantData = try Data(contentsOf: newGrantURL)
            #expect(newGrantData != claimedGrantData)
            #expect(build.isRunning)
            storeLock.unlock()

            let result = try build.finish()
            let report = try decode(BuildPayload.self, from: result)
            if shouldFail {
                // Failure restoration must not replace the newer original with the old claim.
                #expect(result.status != 0)
                #expect(report.failedSources == 1 && report.grantConsumed == false)
            } else {
                // Successful cleanup removes only its unique claim, never the newer original.
                #expect(result.status == 0)
                #expect(report.addedSources == 1 && report.failedSources == 0)
                #expect(report.grantConsumed)
                #expect(try buildClaimURLs(in: fixture).isEmpty)
            }
            #expect(try Data(contentsOf: newGrantURL) == newGrantData)
        }
    }
}
