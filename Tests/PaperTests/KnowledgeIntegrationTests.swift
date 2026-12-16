import Foundation
import KnowledgeCore
import Testing
@testable import PaperApp

@Suite("KnowledgeIntegration")
@MainActor
struct KnowledgeIntegrationTests {
    private struct Fixture {
        let root: URL
        let global: URL
        let workspaceA: URL
        let workspaceB: URL
    }

    private func fixture() -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("KnowledgeIntegration-\(UUID())")
        return Fixture(
            root: root,
            global: root.appendingPathComponent("Global"),
            workspaceA: root.appendingPathComponent("ProjectA"),
            workspaceB: root.appendingPathComponent("ProjectB")
        )
    }

    private func clean(_ fixture: Fixture) {
        try? FileManager.default.removeItem(at: fixture.root)
    }

    private func source(_ text: String, _ name: String, in fixture: Fixture) throws -> URL {
        let input = fixture.root.appendingPathComponent("Input")
        try FileManager.default.createDirectory(at: input, withIntermediateDirectories: true)
        let url = input.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    @Test func activeKnowledgeContextIsProjectScopedAndPendingInvisible() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "研究方法")
        let indexed = try source("量子校正是本研究的可复核方法。", "indexed.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [indexed])
        _ = try await store.build(id: library.id)
        try Workspace(url: fixture.workspaceA).create(sample: true)
        try Workspace(url: fixture.workspaceB).create(sample: true)
        try await store.setActive(ids: [library.id], workspace: fixture.workspaceA)

        let pending = try source("量子暂存内容不应该出现在检索中。", "pending.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [pending])
        let deskA = Desk(workspace: Workspace(url: fixture.workspaceA), knowledgeRoot: fixture.global)
        let deskB = Desk(workspace: Workspace(url: fixture.workspaceB), knowledgeRoot: fixture.global)
        deskA.trusted = false
        deskB.trusted = false
        defer { deskA.knowledgeTask?.cancel(); deskB.knowledgeTask?.cancel() }

        let contextA = try await deskA.knowledgeContext(for: "量子", workspace: fixture.workspaceA)
        #expect(contextA.contains("indexed.md"))
        #expect(contextA.contains("量子校正"))
        #expect(!contextA.contains("量子暂存内容"))
        #expect(deskA.activeKnowledgeIDs == [library.id])
        let contextB = try await deskB.knowledgeContext(for: "量子", workspace: fixture.workspaceB)
        #expect(contextB.isEmpty && deskB.activeKnowledgeIDs.isEmpty)
    }

    @Test func apiReviewIncludesOnlyIndexedActiveKnowledgeBeforeSending() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "论文资料")
        let file = try source("残差校正窗口需要独立验证。", "method.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [file])
        _ = try await store.build(id: library.id)
        try Workspace(url: fixture.workspaceA).create(sample: true)
        try await store.setActive(ids: [library.id], workspace: fixture.workspaceA)

        let suite = "KnowledgeIntegration.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = APISettings(defaults: defaults)
        var profile = APIConfiguration()
        profile.model = "review-only"
        profile.base = "https://example.test/v1"
        try await settings.save(profile, key: "session-only", activate: true)
        let desk = Desk(workspace: Workspace(url: fixture.workspaceA), apiSettings: settings, knowledgeRoot: fixture.global)
        desk.trusted = false
        defer { desk.knowledgeTask?.cancel(); desk.writing?.cancel() }
        desk.route = .api
        desk.asking = true
        desk.prompt = "残差校正"
        desk.start()
        while desk.knowledgePreparing { await Task.yield() }

        #expect(desk.sheet == .api && desk.flow == "ask")
        #expect(desk.pending.contains("method.md"))
        #expect(desk.pending.contains("残差校正窗口"))
        #expect(desk.writing == nil && desk.phase == .idle)
        desk.sheet = nil
        desk.pending = ""
    }

    @Test func deskStagingRequiresExplicitBuildAndUpdatesIncrementally() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "增量资料")
        let first = try source("第一份资料包含 photosynthesisapp。", "first.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [first])
        let desk = Desk(workspace: Workspace(url: fixture.workspaceA), knowledgeRoot: fixture.global)
        desk.trusted = false
        defer { desk.knowledgeTask?.cancel() }
        desk.knowledgeLibraries = [try await store.get(id: library.id)]
        desk.selectedKnowledgeID = library.id

        desk.buildKnowledge()
        await desk.knowledgeTask?.value
        #expect(desk.knowledgeStatus.contains("1"))
        #expect(try await store.search(query: "photosynthesisapp", libraryIDs: [library.id]).count == 1)

        let second = try source("第二份资料包含 granularapp。", "second.md", in: fixture)
        desk.stageKnowledgeFiles([second])
        await desk.knowledgeTask?.value
        #expect(try await store.search(query: "granularapp", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.search(query: "photosynthesisapp", libraryIDs: [library.id]).count == 1)

        desk.buildKnowledge()
        await desk.knowledgeTask?.value
        #expect(try await store.search(query: "granularapp", libraryIDs: [library.id]).count == 1)
        #expect(try await store.search(query: "photosynthesisapp", libraryIDs: [library.id]).count == 1)
        #expect(try await store.get(id: library.id).sources.allSatisfy { $0.status == .indexed })
    }

    @Test func terminalGrantDoesNotBuildAndCapturesPendingBatch() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "终端授权")
        let file = try source("授权资料包含 authorizationapp。", "grant.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [file])
        let desk = Desk(workspace: Workspace(url: fixture.workspaceA), knowledgeRoot: fixture.global)
        desk.trusted = false
        defer { desk.knowledgeTask?.cancel() }
        desk.knowledgeLibraries = [try await store.get(id: library.id)]
        desk.selectedKnowledgeID = library.id

        desk.authorizeKnowledgeAgentBuild()
        await desk.knowledgeTask?.value
        #expect(desk.sheet == .task)
        #expect(desk.promptCopy.contains("paper-knowledge build \(library.id.uuidString)"))
        #expect(try await store.search(query: "authorizationapp", libraryIDs: [library.id]).isEmpty)
        let data = try Data(contentsOf: fixture.workspaceA.appendingPathComponent(".aipaper/knowledge-build.json"))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let grant = try decoder.decode(KnowledgeBuildGrant.self, from: data)
        #expect(grant.libraryID == library.id)
        #expect(grant.pendingFingerprint == (try await store.pendingFingerprint(id: library.id)))

        _ = try await store.build(id: library.id, expectedFingerprint: grant.pendingFingerprint)
        #expect(try await store.search(query: "authorizationapp", libraryIDs: [library.id]).count == 1)
    }

    @Test func displayedApprovalSnapshotRejectsLaterPendingFiles() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "授权快照")
        let first = try source("第一份已核对资料 reviewedfirst。", "first.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [first])
        let reviewed = try await store.get(id: library.id)
        let second = try source("确认后新增资料 lateunreviewed。", "second.md", in: fixture)
        _ = try await store.stage(id: library.id, files: [second])

        let desk = Desk(workspace: Workspace(url: fixture.workspaceA), knowledgeRoot: fixture.global)
        desk.trusted = false
        defer { desk.knowledgeTask?.cancel() }
        desk.knowledgeLibraries = [reviewed]
        desk.selectedKnowledgeID = library.id
        try desk.ws.write(".aipaper/knowledge-build.json", "unrelated terminal grant")
        desk.buildKnowledge()
        await desk.knowledgeTask?.value

        #expect(desk.knowledgeStatus.contains("Pending sources changed"))
        #expect(try await store.search(query: "reviewedfirst", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.search(query: "lateunreviewed", libraryIDs: [library.id]).isEmpty)
        #expect(try await store.get(id: library.id).sources.allSatisfy { $0.status == .pending })
        #expect(try desk.ws.load(".aipaper/knowledge-build.json") == "unrelated terminal grant")
    }

    @Test func recommendationsUseSnapshotAndCurrentSafeWorkspacePaths() async throws {
        let fixture = fixture()
        defer { clean(fixture) }
        let store = KnowledgeStore(root: fixture.global)
        let library = try await store.create(name: "推荐资料")
        let desk = Desk(workspace: Workspace(url: fixture.workspaceA), knowledgeRoot: fixture.global)
        desk.trusted = false
        defer { desk.knowledgeTask?.cancel() }
        desk.knowledgeLibraries = [try await store.get(id: library.id)]
        desk.selectedKnowledgeID = library.id
        try desk.ws.write("references/allowed.md", "允许暂存的资料 allowedrecommendation。")

        desk.knowledgeRecommendationCandidates = ["references/allowed.md"]
        desk.knowledgeRecommendations = ["references/allowed.md"]
        desk.stageRecommendedKnowledgeFiles()
        await desk.knowledgeTask?.value
        #expect(try await store.get(id: library.id).sources.map(\.originalName) == ["allowed.md"])
        #expect(try await store.search(query: "allowedrecommendation", libraryIDs: [library.id]).isEmpty)

        desk.knowledgeRecommendationCandidates = ["references/allowed.md"]
        desk.knowledgeRecommendations = [Workspace.target]
        desk.stageRecommendedKnowledgeFiles()
        #expect(desk.knowledgeTask == nil)
        #expect(try await store.get(id: library.id).sources.count == 1)

        desk.knowledgeRecommendationCandidates = []
        desk.knowledgeRecommendations = []
        desk.knowledgeBusy = true
        #expect(throws: (any Error).self) { try desk.guardSwitch() }
        desk.knowledgeBusy = false
        desk.knowledgePreparing = true
        #expect(throws: (any Error).self) { try desk.guardSwitch() }
    }

    @Test func recommendationParserOnlyAcceptsRealUniqueWorkspacePaths() {
        let candidates = ["research/a.md", "data/result.csv"]
        let valid = Desk.parseKnowledgeRecommendations(
            "```json\n{\"paths\":[\"research/a.md\",\"unknown.md\",\"research/a.md\",\"data/result.csv\"]}\n```",
            candidates: candidates
        )
        #expect(valid == candidates)
        #expect(Desk.parseKnowledgeRecommendations("not JSON", candidates: candidates).isEmpty)
        #expect(Desk.parseKnowledgeRecommendations("[\"../secret.md\"]", candidates: candidates).isEmpty)
    }
}
