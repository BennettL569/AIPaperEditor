import Foundation
import KnowledgeCore

private let usage = """
Usage:
  paper-knowledge list [--active] [--json]
  paper-knowledge status <libraryUUID> [--json]
  paper-knowledge create <name...> [--json]
  paper-knowledge stage <libraryUUID> <file...> [--json]
  paper-knowledge search <libraryUUID> <query...> [--json]
  paper-knowledge search --active <query...> [--json]
  paper-knowledge build <libraryUUID> [--json]
  paper-knowledge help

Environment:
  PAPER_KNOWLEDGE_HOME  Global knowledge-store root (defaults to KnowledgeStore.defaultRoot).
  PAPER_WORKSPACE       Current project path; required for active-library operations and build.

Build authorization:
  build requires an application-written .aipaper/knowledge-build.json grant in PAPER_WORKSPACE.
  The grant must name the requested library and its current pending fingerprint. It is consumed
  only after every pending source builds successfully. No command-line option bypasses this check.
"""

private enum CommandError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let message): message
        }
    }
}

private struct LibraryJSON: Encodable {
    let id: UUID
    let name: String
    let createdAt: Date
    let updatedAt: Date
    let sourceCount: Int
    let pendingCount: Int
    let indexedCount: Int

    init(_ library: KnowledgeLibrary) {
        id = library.id
        name = library.name
        createdAt = library.createdAt
        updatedAt = library.updatedAt
        sourceCount = library.sources.count
        pendingCount = library.sources.filter { $0.status == .pending }.count
        indexedCount = library.sources.filter { $0.status == .indexed }.count
    }
}

private struct ListJSON: Encodable {
    let activeOnly: Bool
    let workspace: String?
    let libraries: [LibraryJSON]
}

private struct SourceStatusJSON: Encodable {
    let id: UUID
    let originalName: String
    let originalPath: String
    let hash: String
    let size: Int64
    let addedAt: Date
    let status: KnowledgeSourceStatus
    let error: String?

    init(_ source: KnowledgeSource) {
        id = source.id
        originalName = source.originalName
        originalPath = source.originalPath
        hash = source.hash
        size = source.size
        addedAt = source.addedAt
        status = source.status
        error = source.error
    }
}

private struct StatusJSON: Encodable {
    let id: UUID
    let name: String
    let pendingFingerprint: String
    let sourceCount: Int
    let pendingCount: Int
    let indexedCount: Int
    let sources: [SourceStatusJSON]
}

private struct StageItemJSON: Encodable {
    let file: String
    let success: Bool
    let sourceID: UUID?
    let sourceName: String?
    let status: KnowledgeSourceStatus?
    let error: String?

    init(_ result: KnowledgeStageResult) {
        file = result.file.path
        success = result.isSuccess
        sourceID = result.source?.id
        sourceName = result.source?.originalName
        status = result.source?.status
        error = result.error
    }
}

private struct StageJSON: Encodable {
    let libraryID: UUID
    let succeeded: Int
    let failed: Int
    let results: [StageItemJSON]
}

private struct SearchJSON: Encodable {
    let query: String
    let libraryIDs: [UUID]
    let hits: [KnowledgeHit]
}

private struct BuildJSON: Encodable {
    let libraryID: UUID
    let pendingFingerprint: String
    let addedSources: Int
    let skippedSources: Int
    let failedSources: Int
    let failedSourceIDs: [UUID]
    let addedChunks: Int
    let builtAt: Date
    let grantConsumed: Bool

    init(_ report: KnowledgeBuildReport, grantConsumed: Bool) {
        libraryID = report.libraryID
        pendingFingerprint = report.pendingFingerprint
        addedSources = report.addedSources
        skippedSources = report.skippedSources
        failedSources = report.failedSources
        failedSourceIDs = report.failedSourceIDs
        addedChunks = report.addedChunks
        builtAt = report.builtAt
        self.grantConsumed = grantConsumed
    }
}

private struct BuildGrant: Decodable {
    let formatVersion: Int
    let libraryID: String
    let pendingFingerprint: String
    let createdAt: String
}

private func errorLine(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func emitJSON<T: Encodable>(_ value: T) throws {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(value)
    print(String(decoding: data, as: UTF8.self))
}

private func workspaceURL() throws -> URL {
    guard let path = ProcessInfo.processInfo.environment["PAPER_WORKSPACE"], !path.isEmpty else {
        throw CommandError.message("PAPER_WORKSPACE is required for this command.")
    }
    return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
}

private func libraryID(_ value: String) throws -> UUID {
    guard let id = UUID(uuidString: value) else {
        throw CommandError.message("Invalid library UUID: \(value)")
    }
    return id
}

private func listCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws {
    var activeOnly = false
    for argument in arguments {
        guard argument == "--active", !activeOnly else {
            throw CommandError.message("Usage: paper-knowledge list [--active] [--json]")
        }
        activeOnly = true
    }

    let workspace = activeOnly ? try workspaceURL() : nil
    var libraries = try await store.list()
    if activeOnly, let workspace {
        let active = Set(try await store.activeIDs(workspace: workspace))
        libraries = libraries.filter { active.contains($0.id) }
    }
    let summaries = libraries.map(LibraryJSON.init)
    if json {
        try emitJSON(ListJSON(
            activeOnly: activeOnly,
            workspace: workspace?.path,
            libraries: summaries
        ))
        return
    }

    if let workspace {
        print("Active knowledge libraries in \(workspace.path):")
    } else {
        print("Knowledge libraries:")
    }
    if summaries.isEmpty {
        print("  (none)")
        return
    }
    for library in summaries {
        print("\(library.id.uuidString)  \(library.name)  pending=\(library.pendingCount) indexed=\(library.indexedCount)")
    }
}

private func statusCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws {
    guard arguments.count == 1 else {
        throw CommandError.message("Usage: paper-knowledge status <libraryUUID> [--json]")
    }
    let id = try libraryID(arguments[0])
    let library = try await store.get(id: id)
    let fingerprint = try await store.pendingFingerprint(id: id)
    let summary = LibraryJSON(library)
    if json {
        try emitJSON(StatusJSON(
            id: library.id,
            name: library.name,
            pendingFingerprint: fingerprint,
            sourceCount: summary.sourceCount,
            pendingCount: summary.pendingCount,
            indexedCount: summary.indexedCount,
            sources: library.sources.map(SourceStatusJSON.init)
        ))
        return
    }

    print("Library: \(library.name)")
    print("ID: \(library.id.uuidString)")
    print("Pending fingerprint: \(fingerprint)")
    print("Sources: total=\(summary.sourceCount) pending=\(summary.pendingCount) indexed=\(summary.indexedCount)")
    if library.sources.isEmpty {
        print("  (none)")
    }
    for source in library.sources {
        print("  \(source.id.uuidString)  \(source.status.rawValue)  \(source.originalName)")
        print("    Path: \(source.originalPath)")
        if let error = source.error, !error.isEmpty {
            print("    Error: \(error)")
        }
    }
}

private func createCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws {
    guard !arguments.isEmpty else {
        throw CommandError.message("Usage: paper-knowledge create <name...> [--json]")
    }
    let library = try await store.create(name: arguments.joined(separator: " "))
    if json {
        try emitJSON(LibraryJSON(library))
    } else {
        print("Created knowledge library (not built):")
        print("  Name: \(library.name)")
        print("  ID: \(library.id.uuidString)")
    }
}

private func stageCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws -> Int32 {
    guard arguments.count >= 2 else {
        throw CommandError.message("Usage: paper-knowledge stage <libraryUUID> <file...> [--json]")
    }
    let id = try libraryID(arguments[0])
    let files = arguments.dropFirst().map { URL(fileURLWithPath: $0).standardizedFileURL }
    let results = try await store.stage(id: id, files: files)
    let failures = results.filter { !$0.isSuccess }.count
    if json {
        try emitJSON(StageJSON(
            libraryID: id,
            succeeded: results.count - failures,
            failed: failures,
            results: results.map(StageItemJSON.init)
        ))
    } else {
        for result in results {
            if let source = result.source, result.isSuccess {
                print("OK  \(result.file.path)  source=\(source.id.uuidString) status=pending")
            } else {
                print("FAILED  \(result.file.path): \(result.error ?? "Unknown staging error")")
            }
        }
        print("Staged \(results.count - failures); failed \(failures). No sources were built.")
    }
    if failures > 0 {
        errorLine("One or more files could not be staged; successful items were retained.")
        return 1
    }
    return 0
}

private func printHits(_ hits: [KnowledgeHit]) {
    if hits.isEmpty {
        print("No hits.")
        return
    }
    print("\(hits.count) hit(s):")
    for hit in hits {
        print("[score \(String(format: "%.3f", hit.score))] \(hit.libraryName) / \(hit.sourceName)")
        print("  Library ID: \(hit.libraryID.uuidString)")
        print("  Source ID: \(hit.sourceID.uuidString)  chunk=\(hit.chunkIndex) range=\(hit.start)-\(hit.end)")
        for line in hit.snippet.split(separator: "\n", omittingEmptySubsequences: false) {
            print("  \(line)")
        }
    }
}

private func searchCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws {
    guard !arguments.isEmpty else {
        throw CommandError.message("Usage: paper-knowledge search <libraryUUID|--active> <query...> [--json]")
    }
    let workspace = try workspaceURL()
    let active = try await store.activeIDs(workspace: workspace)
    let ids: [UUID]
    let queryParts: ArraySlice<String>
    if arguments[0] == "--active" {
        ids = active
        queryParts = arguments.dropFirst()
    } else {
        let id = try libraryID(arguments[0])
        guard active.contains(id) else {
            throw CommandError.message("Knowledge library \(id.uuidString) is not active in PAPER_WORKSPACE; search refused.")
        }
        ids = [id]
        queryParts = arguments.dropFirst()
    }
    let query = queryParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else {
        throw CommandError.message("A non-empty search query is required.")
    }
    let hits = try await store.search(query: query, libraryIDs: ids)
    if json {
        try emitJSON(SearchJSON(query: query, libraryIDs: ids, hits: hits))
    } else {
        printHits(hits)
    }
}

private func validISO8601(_ value: String) -> Bool {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    if formatter.date(from: value) != nil { return true }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: value) != nil
}

private struct ClaimedGrant {
    let grant: BuildGrant
    let claimURL: URL
    let originalURL: URL
}

private func restoreGrant(claimURL: URL, originalURL: URL) {
    let fm = FileManager.default
    // A hard link is atomic and fails if the app or another project task created a new grant.
    // Never overwrite or remove that newer authorization; leave the claim for diagnosis instead.
    guard !fm.fileExists(atPath: originalURL.path) else { return }
    do {
        try fm.linkItem(at: claimURL, to: originalURL)
        try fm.removeItem(at: claimURL)
    } catch {
        errorLine("Could not restore the claimed authorization; its claim remains at \(claimURL.path): \(error.localizedDescription)")
    }
}

private func restoreGrant(_ claim: ClaimedGrant) {
    restoreGrant(claimURL: claim.claimURL, originalURL: claim.originalURL)
}

private func claimGrant(id: UUID, workspace: URL) throws -> ClaimedGrant {
    // A grant records approval for one pending snapshot; it is not a sandbox or a security
    // boundary against another process that already has ordinary shell access.
    let original = workspace.appendingPathComponent(".aipaper/knowledge-build.json", isDirectory: false)
    let claim = original.deletingLastPathComponent()
        .appendingPathComponent(".knowledge-build-claim-\(UUID().uuidString).json", isDirectory: false)
    guard FileManager.default.fileExists(atPath: original.path) else {
        throw CommandError.message("Build authorization is missing: \(original.path). The application must create this grant.")
    }
    do {
        // Rename within one directory: exactly one concurrent CLI can claim the grant.
        try FileManager.default.moveItem(at: original, to: claim)
    } catch {
        throw CommandError.message("Build authorization could not be claimed; another process may already be using it: \(error.localizedDescription)")
    }
    do {
        let values = try claim.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= 65_536 else {
            throw CommandError.message("Build authorization must be a regular, non-symbolic-link file no larger than 64 KB.")
        }
        let data = try Data(contentsOf: claim)
        guard data.count <= 65_536 else { throw CommandError.message("Build authorization exceeds 64 KB.") }
        let grant = try JSONDecoder().decode(BuildGrant.self, from: data)
        guard grant.formatVersion == 1 else {
            throw CommandError.message("Unsupported build authorization formatVersion \(grant.formatVersion); expected 1.")
        }
        guard let grantedID = UUID(uuidString: grant.libraryID) else {
            throw CommandError.message("Build authorization contains an invalid libraryID.")
        }
        guard grantedID == id else {
            throw CommandError.message("Build authorization is for library \(grantedID.uuidString), not \(id.uuidString).")
        }
        guard validISO8601(grant.createdAt) else {
            throw CommandError.message("Build authorization createdAt is not a valid ISO8601 timestamp.")
        }
        guard !grant.pendingFingerprint.isEmpty else {
            throw CommandError.message("Build authorization pendingFingerprint is empty.")
        }
        return ClaimedGrant(grant: grant, claimURL: claim, originalURL: original)
    } catch {
        if let values = try? claim.resourceValues(forKeys: [.isRegularFileKey]), values.isRegularFile == true {
            restoreGrant(claimURL: claim, originalURL: original)
        }
        throw error
    }
}

private func printBuildReport(_ report: KnowledgeBuildReport, grantConsumed: Bool) {
    print("Build report for \(report.libraryID.uuidString):")
    print("  Added sources: \(report.addedSources)")
    print("  Skipped indexed sources: \(report.skippedSources)")
    print("  Failed sources: \(report.failedSources)")
    print("  Added chunks: \(report.addedChunks)")
    print("  Pending fingerprint: \(report.pendingFingerprint)")
    print("  Authorization grant consumed: \(grantConsumed ? "yes" : "no")")
}

private func buildCommand(arguments: [String], json: Bool, store: KnowledgeStore) async throws -> Int32 {
    guard arguments.count == 1 else {
        throw CommandError.message("Usage: paper-knowledge build <libraryUUID> [--json]")
    }
    let id = try libraryID(arguments[0])
    let workspace = try workspaceURL()
    let authorization = try claimGrant(id: id, workspace: workspace)
    var consumed = false
    do {
        let library = try await store.get(id: id)
        guard library.sources.contains(where: { $0.status == .pending }) else {
            throw CommandError.message("Library \(id.uuidString) has no pending sources; authorization was retained.")
        }
        let currentFingerprint = try await store.pendingFingerprint(id: id)
        guard authorization.grant.pendingFingerprint.caseInsensitiveCompare(currentFingerprint) == .orderedSame else {
            throw CommandError.message("Pending fingerprint does not match the authorization (expected \(authorization.grant.pendingFingerprint), actual \(currentFingerprint)); authorization was retained.")
        }

        let report = try await store.build(id: id, expectedFingerprint: authorization.grant.pendingFingerprint)
        guard report.failedSources == 0 else {
            restoreGrant(authorization)
            if json {
                try emitJSON(BuildJSON(report, grantConsumed: false))
            } else {
                printBuildReport(report, grantConsumed: false)
            }
            errorLine("Build finished with failed sources; authorization was retained for diagnosis.")
            return 1
        }

        // Only the unique claim is removed. A newer grant at the original path is untouched.
        try FileManager.default.removeItem(at: authorization.claimURL)
        consumed = true
        if json {
            try emitJSON(BuildJSON(report, grantConsumed: true))
        } else {
            printBuildReport(report, grantConsumed: true)
        }
        return 0
    } catch {
        if !consumed { restoreGrant(authorization) }
        throw error
    }
}

private func execute(command: String, arguments: [String], json: Bool) async throws -> Int32 {
    let environment = ProcessInfo.processInfo.environment
    let root = environment["PAPER_KNOWLEDGE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        .map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
        ?? KnowledgeStore.defaultRoot
    let store = KnowledgeStore(root: root)

    switch command {
    case "list":
        try await listCommand(arguments: arguments, json: json, store: store)
        return 0
    case "status":
        try await statusCommand(arguments: arguments, json: json, store: store)
        return 0
    case "create":
        try await createCommand(arguments: arguments, json: json, store: store)
        return 0
    case "stage":
        return try await stageCommand(arguments: arguments, json: json, store: store)
    case "search":
        try await searchCommand(arguments: arguments, json: json, store: store)
        return 0
    case "build":
        return try await buildCommand(arguments: arguments, json: json, store: store)
    default:
        throw CommandError.message("Unknown command: \(command)\n\(usage)")
    }
}

let rawArguments = Array(CommandLine.arguments.dropFirst())
if rawArguments.isEmpty || rawArguments[0] == "help" || rawArguments[0] == "--help" || rawArguments[0] == "-h" {
    print(usage)
    exit(0)
}

let command = rawArguments[0]
var arguments = Array(rawArguments.dropFirst())
let json = arguments.contains("--json")
arguments.removeAll { $0 == "--json" }

do {
    let code = try await execute(command: command, arguments: arguments, json: json)
    exit(code)
} catch {
    errorLine("Error: \(error.localizedDescription)")
    exit(1)
}
