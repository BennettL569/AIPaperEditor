import CryptoKit
import Darwin
import Foundation
import PDFKit

public enum KnowledgeSourceStatus: String, Codable, Sendable {
    case pending
    case indexed
}

public struct KnowledgeSource: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var originalName: String
    public var originalPath: String
    public var hash: String
    public var size: Int64
    public var addedAt: Date
    public var status: KnowledgeSourceStatus
    public var error: String?

    public init(
        id: UUID = UUID(),
        originalName: String,
        originalPath: String,
        hash: String,
        size: Int64,
        addedAt: Date = Date(),
        status: KnowledgeSourceStatus = .pending,
        error: String? = nil
    ) {
        self.id = id
        self.originalName = originalName
        self.originalPath = originalPath
        self.hash = hash
        self.size = size
        self.addedAt = addedAt
        self.status = status
        self.error = error
    }
}

public struct KnowledgeLibrary: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var createdAt: Date
    public var updatedAt: Date
    public var sources: [KnowledgeSource]

    public init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        sources: [KnowledgeSource] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sources = sources
    }
}

public struct KnowledgeChunk: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var sourceID: UUID
    public var index: Int
    public var start: Int
    public var end: Int
    public var text: String

    public init(
        id: UUID = UUID(),
        sourceID: UUID,
        index: Int,
        start: Int,
        end: Int,
        text: String
    ) {
        self.id = id
        self.sourceID = sourceID
        self.index = index
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct KnowledgeHit: Codable, Sendable, Equatable {
    public var libraryID: UUID
    public var libraryName: String
    public var sourceID: UUID
    public var sourceName: String
    public var chunkID: UUID
    public var chunkIndex: Int
    public var start: Int
    public var end: Int
    public var snippet: String
    public var score: Double
    public var matchedTerms: [String]

    /// Convenience alias for clients that render the located chunk directly.
    public var text: String { snippet }

    public init(
        libraryID: UUID,
        libraryName: String,
        sourceID: UUID,
        sourceName: String,
        chunkID: UUID,
        chunkIndex: Int,
        start: Int,
        end: Int,
        snippet: String,
        score: Double,
        matchedTerms: [String]
    ) {
        self.libraryID = libraryID
        self.libraryName = libraryName
        self.sourceID = sourceID
        self.sourceName = sourceName
        self.chunkID = chunkID
        self.chunkIndex = chunkIndex
        self.start = start
        self.end = end
        self.snippet = snippet
        self.score = score
        self.matchedTerms = matchedTerms
    }
}

public struct KnowledgeBuildReport: Codable, Sendable, Equatable {
    public var libraryID: UUID
    public var pendingFingerprint: String
    public var addedSources: Int
    public var skippedSources: Int
    public var failedSources: Int
    public var failedSourceIDs: [UUID]
    public var addedChunks: Int
    public var builtAt: Date

    public init(
        libraryID: UUID,
        pendingFingerprint: String,
        addedSources: Int,
        skippedSources: Int,
        failedSources: Int,
        failedSourceIDs: [UUID],
        addedChunks: Int,
        builtAt: Date = Date()
    ) {
        self.libraryID = libraryID
        self.pendingFingerprint = pendingFingerprint
        self.addedSources = addedSources
        self.skippedSources = skippedSources
        self.failedSources = failedSources
        self.failedSourceIDs = failedSourceIDs
        self.addedChunks = addedChunks
        self.builtAt = builtAt
    }
}

public struct KnowledgeStageResult: Codable, Sendable, Equatable {
    public var file: URL
    public var source: KnowledgeSource?
    public var error: String?

    public var isSuccess: Bool { source != nil && error == nil }

    public init(file: URL, source: KnowledgeSource?, error: String?) {
        self.file = file
        self.source = source
        self.error = error
    }
}

public enum KnowledgeError: Error, Equatable, Sendable {
    case emptyLibraryName
    case libraryNotFound(UUID)
    case sourceNotFound(UUID)
    case invalidFile(String)
    case unsupportedExtension(String)
    case notRegularFile
    case emptyFile
    case fileTooLarge(limit: Int)
    case textTooLarge(limit: Int)
    case duplicateSource(UUID)
    case invalidText
    case emptyDocument
    case fingerprintMismatch(expected: String, actual: String)
    case unsafePath(String)
    case limitExceeded(String)
    case io(String)
}

extension KnowledgeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .emptyLibraryName:
            "The knowledge library name cannot be empty."
        case .libraryNotFound(let id):
            "Knowledge library \(id.uuidString) was not found."
        case .sourceNotFound(let id):
            "Knowledge source \(id.uuidString) was not found."
        case .invalidFile(let message):
            message
        case .unsupportedExtension(let extensionName):
            "The file extension ‘\(extensionName)’ is not supported."
        case .notRegularFile:
            "Directories, symbolic links, and non-regular files are not supported."
        case .emptyFile:
            "Empty files cannot be added to a knowledge library."
        case .fileTooLarge(let limit):
            "The file exceeds the \(limit)-byte size limit."
        case .textTooLarge(let limit):
            "The text file exceeds the \(limit)-byte size limit."
        case .duplicateSource(let id):
            "The same content is already present as source \(id.uuidString)."
        case .invalidText:
            "The text file is not valid UTF-8."
        case .emptyDocument:
            "The document contains no extractable text."
        case .fingerprintMismatch(let expected, let actual):
            "Pending sources changed after authorization (expected \(expected), actual \(actual))."
        case .unsafePath(let path):
            "The path is unsafe or contains a symbolic link: \(path)"
        case .limitExceeded(let message):
            message
        case .io(let message):
            message
        }
    }
}

private struct LibraryState: Codable {
    var formatVersion: Int
    var library: KnowledgeLibrary
    var chunks: [KnowledgeChunk]
}

private struct WorkspaceSelection: Codable {
    var formatVersion: Int
    var activeLibraryIDs: [UUID]
}

private struct FingerprintSource: Codable {
    var id: UUID
    var originalName: String
    var hash: String
    var size: Int64
}

/// Actor-isolated, file-backed global knowledge libraries.
///
/// Source files are copied beneath `root`; workspaces contain only active UUIDs.
/// Every state update replaces one atomic metadata-and-index snapshot.
public actor KnowledgeStore {
    public static let maximumSourceBytes = 20 * 1024 * 1024
    public static let maximumTextBytes = 2 * 1024 * 1024
    public static let maximumStageFiles = 100
    public static let maximumStageBytes = 50 * 1024 * 1024
    public static let maximumLibrarySources = 1_000
    public static let maximumLibraryBytes = 200 * 1024 * 1024
    public static let maximumExtractedCharacters = 4_000_000
    public static let maximumLibraryChunks = 20_000
    public static let maximumStateBytes = 128 * 1024 * 1024
    public static let maximumActiveLibraries = 32
    public static let maximumQueryCharacters = 2_000

    public static let supportedExtensions: Set<String> = [
        "pdf", "txt", "md", "markdown", "tex", "latex", "bib", "csv", "tsv",
        "json", "jsonl", "xml", "html", "htm", "css", "scss", "yaml", "yml",
        "toml", "ini", "cfg", "conf", "swift", "c", "h", "cc", "cpp", "cxx",
        "hpp", "m", "mm", "py", "js", "jsx", "ts", "tsx", "java", "kt", "kts",
        "go", "rs", "rb", "php", "sh", "bash", "zsh", "pl", "lua", "r", "sql"
    ]

    public static var defaultRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/AIPaperEditor/KnowledgeLibraries", isDirectory: true)
    }

    private let root: URL
    private let fileManager = FileManager.default

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    public func list() throws -> [KnowledgeLibrary] {
        try ensureDirectory(root)
        let children = try fileManager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        )
        var libraries: [KnowledgeLibrary] = []
        for child in children {
            guard UUID(uuidString: child.lastPathComponent) != nil else { continue }
            let values = try child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { continue }
            guard fileExistsNoFollow(stateURL(for: child)) else { continue }
            libraries.append(try loadState(at: child).library)
        }
        return libraries.sorted {
            if $0.name.localizedStandardCompare($1.name) == .orderedSame {
                return $0.createdAt < $1.createdAt
            }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    public func create(name: String) throws -> KnowledgeLibrary {
        try withExclusiveLock { try createUnlocked(name: name) }
    }

    private func createUnlocked(name: String) throws -> KnowledgeLibrary {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw KnowledgeError.emptyLibraryName }
        let now = Date()
        let library = KnowledgeLibrary(name: trimmed, createdAt: now, updatedAt: now)
        try ensureDirectory(root)
        let directory = libraryDirectory(for: library.id)
        try ensureDirectory(directory)
        try ensureDirectory(directory.appendingPathComponent("Sources", isDirectory: true))
        try saveState(LibraryState(formatVersion: 1, library: library, chunks: []), at: directory)
        return library
    }

    public func get(id: UUID) throws -> KnowledgeLibrary {
        try loadState(id: id).library
    }

    /// Stages each file independently. A rejected item never prevents other valid items from staging.
    public func stage(id: UUID, files: [URL]) throws -> [KnowledgeStageResult] {
        try withExclusiveLock { try stageUnlocked(id: id, files: files) }
    }

    private func stageUnlocked(id: UUID, files: [URL]) throws -> [KnowledgeStageResult] {
        guard files.count <= Self.maximumStageFiles else {
            throw KnowledgeError.limitExceeded("A single staging operation accepts at most \(Self.maximumStageFiles) files.")
        }
        var state = try loadState(id: id)
        let sourcesDirectory = stateDirectory(id: id).appendingPathComponent("Sources", isDirectory: true)
        try ensureDirectory(sourcesDirectory)
        var results: [KnowledgeStageResult] = []
        var changed = false
        var stagedBytes = 0
        var libraryBytes = state.library.sources.reduce(Int64(0)) { $0 + $1.size }

        for file in files {
            do {
                guard file.isFileURL else {
                    throw KnowledgeError.invalidFile("Only local file URLs can be staged.")
                }
                let extensionName = file.pathExtension.lowercased()
                guard Self.supportedExtensions.contains(extensionName) else {
                    throw KnowledgeError.unsupportedExtension(extensionName)
                }
                let isPDF = extensionName == "pdf"
                let limit = isPDF ? Self.maximumSourceBytes : Self.maximumTextBytes
                let data = try readRegularFile(
                    at: file,
                    maximumBytes: limit,
                    tooLargeError: isPDF ? nil : .textTooLarge(limit: limit)
                )
                guard stagedBytes + data.count <= Self.maximumStageBytes else {
                    throw KnowledgeError.limitExceeded("A single staging operation accepts at most \(Self.maximumStageBytes) bytes of files.")
                }
                guard state.library.sources.count < Self.maximumLibrarySources else {
                    throw KnowledgeError.limitExceeded("A knowledge library accepts at most \(Self.maximumLibrarySources) sources.")
                }
                guard libraryBytes + Int64(data.count) <= Self.maximumLibraryBytes else {
                    throw KnowledgeError.limitExceeded("A knowledge library accepts at most \(Self.maximumLibraryBytes) bytes of source files.")
                }
                let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if let duplicate = state.library.sources.first(where: { $0.hash == digest }) {
                    throw KnowledgeError.duplicateSource(duplicate.id)
                }

                let source = KnowledgeSource(
                    originalName: file.lastPathComponent,
                    originalPath: file.standardizedFileURL.path,
                    hash: digest,
                    size: Int64(data.count)
                )
                let destination = sourcesDirectory.appendingPathComponent(
                    "\(source.id.uuidString).\(extensionName)",
                    isDirectory: false
                )
                try writeNewFile(data, to: destination)
                state.library.sources.append(source)
                stagedBytes += data.count
                libraryBytes += Int64(data.count)
                changed = true
                results.append(KnowledgeStageResult(file: file, source: source, error: nil))
            } catch {
                results.append(KnowledgeStageResult(file: file, source: nil, error: errorMessage(error)))
            }
        }

        if changed {
            state.library.updatedAt = Date()
            try saveState(state, at: stateDirectory(id: id))
        }
        return results
    }

    /// Returns the managed global copy, never the caller's original path.
    public func sourceURL(libraryID: UUID, sourceID: UUID) throws -> URL {
        let state = try loadState(id: libraryID)
        guard let source = state.library.sources.first(where: { $0.id == sourceID }) else {
            throw KnowledgeError.sourceNotFound(sourceID)
        }
        return storedURL(for: source, libraryID: libraryID)
    }

    public func removeSource(libraryID: UUID, sourceID: UUID) throws {
        try withExclusiveLock { try removeSourceUnlocked(libraryID: libraryID, sourceID: sourceID) }
    }

    private func removeSourceUnlocked(libraryID: UUID, sourceID: UUID) throws {
        var state = try loadState(id: libraryID)
        guard let index = state.library.sources.firstIndex(where: { $0.id == sourceID }) else {
            throw KnowledgeError.sourceNotFound(sourceID)
        }
        let source = state.library.sources[index]
        let file = storedURL(for: source, libraryID: libraryID)
        if fileExistsNoFollow(file) {
            try ensureDirectory(file.deletingLastPathComponent())
        }
        state.library.sources.remove(at: index)
        state.chunks.removeAll { $0.sourceID == sourceID }
        state.library.updatedAt = Date()
        try saveState(state, at: stateDirectory(id: libraryID))

        if fileExistsNoFollow(file) {
            try fileManager.removeItem(at: file)
        }
    }

    public func deleteLibrary(id: UUID) throws {
        try withExclusiveLock { try deleteLibraryUnlocked(id: id) }
    }

    private func deleteLibraryUnlocked(id: UUID) throws {
        _ = try loadState(id: id)
        try fileManager.removeItem(at: libraryDirectory(for: id))
    }

    /// Builds only pending sources and preserves every existing indexed chunk.
    public func build(id: UUID, expectedFingerprint: String? = nil) throws -> KnowledgeBuildReport {
        try withExclusiveLock { try buildUnlocked(id: id, expectedFingerprint: expectedFingerprint) }
    }

    private func buildUnlocked(id: UUID, expectedFingerprint: String?) throws -> KnowledgeBuildReport {
        var state = try loadState(id: id)
        let fingerprint = try makePendingFingerprint(state.library)
        if let expectedFingerprint, expectedFingerprint.lowercased() != fingerprint.lowercased() {
            throw KnowledgeError.fingerprintMismatch(expected: expectedFingerprint, actual: fingerprint)
        }

        let skipped = state.library.sources.filter { $0.status == .indexed }.count
        let pendingCount = state.library.sources.filter { $0.status == .pending }.count
        var added = 0
        var addedChunks = 0
        var failedIDs: [UUID] = []

        if pendingCount > 0 {
            try ensureDirectory(stateDirectory(id: id).appendingPathComponent("Sources", isDirectory: true))
            for index in state.library.sources.indices where state.library.sources[index].status == .pending {
                let source = state.library.sources[index]
                do {
                    let data = try readRegularFile(
                        at: storedURL(for: source, libraryID: id),
                        maximumBytes: Self.maximumSourceBytes
                    )
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    guard digest == source.hash, data.count == source.size else {
                        throw KnowledgeError.io("The staged source changed after it was added.")
                    }
                    let text = try extractText(from: data, source: source)
                    let chunks = makeChunks(text: text, sourceID: source.id)
                    guard !chunks.isEmpty else { throw KnowledgeError.emptyDocument }
                    guard state.chunks.count + chunks.count <= Self.maximumLibraryChunks else {
                        throw KnowledgeError.limitExceeded("A knowledge library accepts at most \(Self.maximumLibraryChunks) indexed chunks.")
                    }
                    state.chunks.append(contentsOf: chunks)
                    state.library.sources[index].status = .indexed
                    state.library.sources[index].error = nil
                    added += 1
                    addedChunks += chunks.count
                } catch {
                    state.library.sources[index].status = .pending
                    state.library.sources[index].error = errorMessage(error)
                    failedIDs.append(source.id)
                }
            }
            state.library.updatedAt = Date()
            try saveState(state, at: stateDirectory(id: id))
        }

        return KnowledgeBuildReport(
            libraryID: id,
            pendingFingerprint: fingerprint,
            addedSources: added,
            skippedSources: skipped,
            failedSources: failedIDs.count,
            failedSourceIDs: failedIDs,
            addedChunks: addedChunks
        )
    }

    public func pendingFingerprint(id: UUID) throws -> String {
        try makePendingFingerprint(loadState(id: id).library)
    }

    /// Searches only the explicitly supplied libraries using deterministic lexical matching.
    public func search(query: String, libraryIDs: [UUID], limit: Int = 20) throws -> [KnowledgeHit] {
        guard query.count <= Self.maximumQueryCharacters else {
            throw KnowledgeError.limitExceeded("A knowledge search accepts at most \(Self.maximumQueryCharacters) characters.")
        }
        let scopedIDs = Array(Set(libraryIDs))
        guard scopedIDs.count <= Self.maximumActiveLibraries else {
            throw KnowledgeError.limitExceeded("A knowledge search accepts at most \(Self.maximumActiveLibraries) active libraries.")
        }
        let resultLimit = min(limit, 100)
        guard resultLimit > 0 else { return [] }
        let queryCounts = termCounts(query)
        guard !queryCounts.isEmpty, !scopedIDs.isEmpty else { return [] }
        let hasChineseBigram = queryCounts.keys.contains { isHanToken($0) && $0.count == 2 }
        var queryWeights: [String: Double] = [:]
        for term in queryCounts.keys {
            if isHanToken(term) {
                queryWeights[term] = term.count == 1 ? (hasChineseBigram ? 0.2 : 1.0) : 3.0
            } else {
                queryWeights[term] = 1.0
            }
        }
        let totalWeight = queryWeights.values.reduce(0, +)
        guard totalWeight > 0 else { return [] }

        var hits: [KnowledgeHit] = []
        for libraryID in scopedIDs {
            let state: LibraryState
            do {
                state = try loadState(id: libraryID)
            } catch KnowledgeError.libraryNotFound {
                continue
            }
            let sources = state.library.sources.reduce(into: [UUID: KnowledgeSource]()) { result, source in
                if result[source.id] == nil { result[source.id] = source }
            }
            for chunk in state.chunks {
                guard let source = sources[chunk.sourceID], source.status == .indexed else { continue }
                let documentCounts = termCounts(chunk.text)
                var matchedWeight = 0.0
                var frequency = 0.0
                var matched: [String] = []
                for (term, weight) in queryWeights {
                    guard let count = documentCounts[term], count > 0 else { continue }
                    matchedWeight += weight
                    frequency += weight * min(Double(count), 3.0) / 3.0
                    matched.append(term)
                }
                guard matchedWeight > 0 else { continue }
                let coverage = matchedWeight / totalWeight
                let score = coverage * 100 + (frequency / totalWeight) * 10
                let hit = KnowledgeHit(
                    libraryID: state.library.id,
                    libraryName: state.library.name,
                    sourceID: source.id,
                    sourceName: source.originalName,
                    chunkID: chunk.id,
                    chunkIndex: chunk.index,
                    start: chunk.start,
                    end: chunk.end,
                    snippet: chunk.text,
                    score: score,
                    matchedTerms: matched.sorted()
                )
                if hits.count < resultLimit {
                    hits.append(hit)
                } else if let worst = hits.indices.min(by: { ranksBefore(hits[$0], hits[$1]) }),
                          ranksBefore(hit, hits[worst]) {
                    hits[worst] = hit
                }
            }
        }

        hits.sort(by: ranksBefore)
        return hits
    }

    public func activeIDs(workspace: URL) throws -> [UUID] {
        let url = selectionURL(workspace: workspace)
        guard fileExistsNoFollow(url) else { return [] }
        let data = try readRegularFile(at: url, maximumBytes: 1024 * 1024, allowEmpty: true)
        let selection = try decoder.decode(WorkspaceSelection.self, from: data)
        let existing = Set(try list().map(\.id))
        var seen: Set<UUID> = []
        return selection.activeLibraryIDs.filter { existing.contains($0) && seen.insert($0).inserted }
    }

    /// Writes a workspace-local selection, filtering missing libraries and duplicate IDs.
    public func setActive(ids: [UUID], workspace: URL) throws {
        try withExclusiveLock { try setActiveUnlocked(ids: ids, workspace: workspace) }
    }

    private func setActiveUnlocked(ids: [UUID], workspace: URL) throws {
        let existing = Set(try list().map(\.id))
        var seen: Set<UUID> = []
        let filtered = ids.filter { existing.contains($0) && seen.insert($0).inserted }
        guard filtered.count <= Self.maximumActiveLibraries else {
            throw KnowledgeError.limitExceeded("A project can activate at most \(Self.maximumActiveLibraries) knowledge libraries.")
        }
        let directory = workspace.standardizedFileURL.appendingPathComponent(".aipaper", isDirectory: true)
        try ensureDirectory(directory)
        let selection = WorkspaceSelection(formatVersion: 1, activeLibraryIDs: filtered)
        try atomicWrite(try encoder.encode(selection), to: selectionURL(workspace: workspace))
    }

    // MARK: - Persistence

    /// Serializes mutations across the app and every PaperKnowledge process. Reads remain
    /// lock-free because each state snapshot is replaced atomically.
    private func withExclusiveLock<T>(_ body: () throws -> T) throws -> T {
        try ensureDirectory(root)
        let lockURL = root.appendingPathComponent(".knowledge.lock", isDirectory: false)
        let descriptor = lockURL.path.withCString {
            Darwin.open($0, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        }
        guard descriptor >= 0 else { throw KnowledgeError.io(systemError()) }
        defer { _ = Darwin.close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw KnowledgeError.unsafePath(lockURL.path)
        }
        guard flock(descriptor, LOCK_EX) == 0 else { throw KnowledgeError.io(systemError()) }
        defer { _ = flock(descriptor, LOCK_UN) }
        return try body()
    }

    private var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func libraryDirectory(for id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func stateDirectory(id: UUID) -> URL {
        libraryDirectory(for: id)
    }

    private func stateURL(for directory: URL) -> URL {
        directory.appendingPathComponent("knowledge.json", isDirectory: false)
    }

    private func selectionURL(workspace: URL) -> URL {
        workspace.standardizedFileURL
            .appendingPathComponent(".aipaper", isDirectory: true)
            .appendingPathComponent("knowledge.json", isDirectory: false)
    }

    private func storedURL(for source: KnowledgeSource, libraryID: UUID) -> URL {
        let extensionName = URL(fileURLWithPath: source.originalName).pathExtension.lowercased()
        return libraryDirectory(for: libraryID)
            .appendingPathComponent("Sources", isDirectory: true)
            .appendingPathComponent("\(source.id.uuidString).\(extensionName)", isDirectory: false)
    }

    private func loadState(id: UUID) throws -> LibraryState {
        try ensureDirectory(root)
        let directory = libraryDirectory(for: id)
        guard fileExistsNoFollow(directory) else { throw KnowledgeError.libraryNotFound(id) }
        return try loadState(at: directory)
    }

    private func loadState(at directory: URL) throws -> LibraryState {
        try ensureDirectory(directory)
        let url = stateURL(for: directory)
        guard fileExistsNoFollow(url) else {
            if let id = UUID(uuidString: directory.lastPathComponent) {
                throw KnowledgeError.libraryNotFound(id)
            }
            throw KnowledgeError.io("Knowledge library state is missing.")
        }
        let data = try readRegularFile(at: url, maximumBytes: Self.maximumStateBytes, allowEmpty: true)
        let state = try decoder.decode(LibraryState.self, from: data)
        try validateState(state)
        return state
    }

    private func saveState(_ state: LibraryState, at directory: URL) throws {
        try validateState(state)
        let data = try encoder.encode(state)
        guard data.count <= Self.maximumStateBytes else {
            throw KnowledgeError.limitExceeded("Knowledge library metadata exceeds the \(Self.maximumStateBytes)-byte limit.")
        }
        try ensureDirectory(directory)
        try atomicWrite(data, to: stateURL(for: directory))
    }

    private func validateState(_ state: LibraryState) throws {
        guard state.formatVersion == 1 else {
            throw KnowledgeError.io("Unsupported knowledge library format version \(state.formatVersion).")
        }
        guard state.library.sources.count <= Self.maximumLibrarySources,
              state.chunks.count <= Self.maximumLibraryChunks else {
            throw KnowledgeError.limitExceeded("The knowledge library state exceeds its source or chunk capacity.")
        }
        guard Set(state.library.sources.map(\.id)).count == state.library.sources.count,
              Set(state.chunks.map(\.id)).count == state.chunks.count else {
            throw KnowledgeError.io("The knowledge library state contains duplicate source or chunk identifiers.")
        }
    }

    private func ensureDirectory(_ url: URL) throws {
        var info = stat()
        if lstat(url.path, &info) == 0 {
            guard (info.st_mode & S_IFMT) == S_IFDIR else {
                throw KnowledgeError.unsafePath(url.path)
            }
            return
        }
        guard errno == ENOENT else { throw KnowledgeError.io(systemError()) }
        do {
            try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw KnowledgeError.io(error.localizedDescription)
        }
        if lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFDIR {
            throw KnowledgeError.unsafePath(url.path)
        }
    }

    private func atomicWrite(_ data: Data, to destination: URL) throws {
        let temporary = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).tmp", isDirectory: false)
        do {
            try writeNewFile(data, to: temporary)
            let result = temporary.path.withCString { source in
                destination.path.withCString { target in
                    Darwin.rename(source, target)
                }
            }
            guard result == 0 else { throw KnowledgeError.io(systemError()) }
        } catch {
            try? fileManager.removeItem(at: temporary)
            throw error
        }
    }

    private func makePendingFingerprint(_ library: KnowledgeLibrary) throws -> String {
        try Self.pendingFingerprint(for: library)
    }

    /// Computes approval from the exact immutable library snapshot shown to the user.
    public static func pendingFingerprint(for library: KnowledgeLibrary) throws -> String {
        let pending = library.sources
            .filter { $0.status == .pending }
            .map { FingerprintSource(id: $0.id, originalName: $0.originalName, hash: $0.hash, size: $0.size) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(pending)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func extractText(from data: Data, source: KnowledgeSource) throws -> String {
        let extensionName = URL(fileURLWithPath: source.originalName).pathExtension.lowercased()
        let text: String?
        if extensionName == "pdf" {
            text = PDFDocument(data: data)?.string
        } else {
            guard data.count <= Self.maximumTextBytes else {
                throw KnowledgeError.textTooLarge(limit: Self.maximumTextBytes)
            }
            text = String(data: data, encoding: .utf8)
            guard text != nil else { throw KnowledgeError.invalidText }
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KnowledgeError.emptyDocument
        }
        guard text.count <= Self.maximumExtractedCharacters else {
            throw KnowledgeError.limitExceeded("One source can contribute at most \(Self.maximumExtractedCharacters) extracted characters.")
        }
        return text
    }

    private func makeChunks(text: String, sourceID: UUID) -> [KnowledgeChunk] {
        var chunks: [KnowledgeChunk] = []
        var start = text.startIndex
        var startOffset = 0

        while start < text.endIndex {
            let remaining = text.distance(from: start, to: text.endIndex)
            var end = remaining <= 1_400 ? text.endIndex : text.index(start, offsetBy: 1_100)
            if remaining > 1_400 {
                let lowerBound = text.index(start, offsetBy: 900)
                var cursor = end
                while cursor > lowerBound {
                    let previous = text.index(before: cursor)
                    if isChunkBoundary(text[previous]) {
                        end = cursor
                        break
                    }
                    cursor = previous
                }
            }

            let endOffset = startOffset + text.distance(from: start, to: end)
            let piece = String(text[start..<end])
            if !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chunks.append(KnowledgeChunk(
                    sourceID: sourceID,
                    index: chunks.count,
                    start: startOffset,
                    end: endOffset,
                    text: piece
                ))
            }
            if end == text.endIndex { break }
            end = text.index(end, offsetBy: -100)
            start = end
            startOffset = endOffset - 100
        }
        return chunks
    }
}

// MARK: - Lexical search

private func ranksBefore(_ lhs: KnowledgeHit, _ rhs: KnowledgeHit) -> Bool {
    if lhs.score != rhs.score { return lhs.score > rhs.score }
    if lhs.libraryName != rhs.libraryName { return lhs.libraryName < rhs.libraryName }
    if lhs.sourceName != rhs.sourceName { return lhs.sourceName < rhs.sourceName }
    if lhs.chunkIndex != rhs.chunkIndex { return lhs.chunkIndex < rhs.chunkIndex }
    return lhs.chunkID.uuidString < rhs.chunkID.uuidString
}

private func termCounts(_ text: String) -> [String: Int] {
    var counts: [String: Int] = [:]
    var word = ""
    var han: [Character] = []

    func add(_ term: String) {
        guard !term.isEmpty else { return }
        counts[term, default: 0] += 1
    }

    func flushWord() {
        if !word.isEmpty {
            add(word.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
            word = ""
        }
    }

    func flushHan() {
        guard !han.isEmpty else { return }
        if han.count == 1 {
            add(String(han[0]))
        } else {
            for index in han.indices {
                add(String(han[index]))
                if index + 1 < han.count {
                    add(String(han[index]) + String(han[index + 1]))
                }
            }
        }
        han = []
    }

    for character in text {
        if isHan(character) {
            flushWord()
            han.append(character)
        } else if character.isLetter || character.isNumber {
            flushHan()
            word.append(contentsOf: character.lowercased())
        } else {
            flushWord()
            flushHan()
        }
    }
    flushWord()
    flushHan()
    return counts
}

private func isHanToken(_ term: String) -> Bool {
    !term.isEmpty && term.allSatisfy(isHan)
}

private func isHan(_ character: Character) -> Bool {
    character.unicodeScalars.contains { scalar in
        switch scalar.value {
        case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF,
             0x20000...0x2A6DF, 0x2A700...0x2B73F, 0x2B740...0x2B81F,
             0x2B820...0x2CEAF:
            true
        default:
            false
        }
    }
}

private func isChunkBoundary(_ character: Character) -> Bool {
    character == "\n" || character == "。" || character == "！" || character == "？" ||
        character == "!" || character == "?" || character == "；" || character == ";" || character == "."
}

// MARK: - No-follow file I/O

private func fileExistsNoFollow(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0
}

private func readRegularFile(
    at url: URL,
    maximumBytes: Int,
    allowEmpty: Bool = false,
    tooLargeError: KnowledgeError? = nil
) throws -> Data {
    guard url.isFileURL else { throw KnowledgeError.invalidFile("Only local file URLs are supported.") }
    var info = stat()
    guard lstat(url.path, &info) == 0 else { throw KnowledgeError.io(systemError()) }
    guard (info.st_mode & S_IFMT) == S_IFREG else { throw KnowledgeError.notRegularFile }
    guard info.st_size >= 0, info.st_size <= maximumBytes else {
        throw tooLargeError ?? KnowledgeError.fileTooLarge(limit: maximumBytes)
    }
    if info.st_size == 0, !allowEmpty { throw KnowledgeError.emptyFile }

    let descriptor = url.path.withCString {
        Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
    }
    guard descriptor >= 0 else {
        if errno == ELOOP { throw KnowledgeError.notRegularFile }
        throw KnowledgeError.io(systemError())
    }
    defer { _ = Darwin.close(descriptor) }
    guard fstat(descriptor, &info) == 0 else { throw KnowledgeError.io(systemError()) }
    guard (info.st_mode & S_IFMT) == S_IFREG else { throw KnowledgeError.notRegularFile }
    guard info.st_size >= 0, info.st_size <= maximumBytes else {
        throw tooLargeError ?? KnowledgeError.fileTooLarge(limit: maximumBytes)
    }

    var data = Data(count: Int(info.st_size))
    if !data.isEmpty {
        try data.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) throws in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.read(descriptor, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count > 0 {
                    offset += count
                } else if count == 0 {
                    throw KnowledgeError.io("The file changed while it was being read.")
                } else if errno != EINTR {
                    throw KnowledgeError.io(systemError())
                }
            }
        }
    }
    var extra: UInt8 = 0
    let extraCount = Darwin.read(descriptor, &extra, 1)
    if extraCount > 0 { throw KnowledgeError.io("The file changed while it was being read.") }
    if extraCount < 0, errno != EINTR { throw KnowledgeError.io(systemError()) }
    return data
}

private func writeNewFile(_ data: Data, to url: URL) throws {
    let descriptor = url.path.withCString {
        Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
    }
    guard descriptor >= 0 else { throw KnowledgeError.io(systemError()) }
    var closed = false
    defer { if !closed { _ = Darwin.close(descriptor) } }

    do {
        try data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) throws in
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if count > 0 {
                    offset += count
                } else if count < 0, errno == EINTR {
                    continue
                } else {
                    throw KnowledgeError.io(systemError())
                }
            }
        }
        guard Darwin.close(descriptor) == 0 else {
            closed = true
            throw KnowledgeError.io(systemError())
        }
        closed = true
    } catch {
        try? FileManager.default.removeItem(at: url)
        throw error
    }
}

private func systemError() -> String {
    String(cString: strerror(errno))
}

private func errorMessage(_ error: Error) -> String {
    if let knowledgeError = error as? KnowledgeError {
        return knowledgeError.errorDescription ?? "Knowledge library operation failed."
    }
    return error.localizedDescription
}
