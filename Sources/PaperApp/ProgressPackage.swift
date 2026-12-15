import CryptoKit
import Foundation

extension Area: Codable {}
extension Layout: Codable {}
extension Route: Codable {}

// Only user-authored material and view state cross workspace boundaries.
// A running task, a trust decision and API configuration are never resumable.
struct ProgressState: Codable, Equatable, Sendable {
    let entry, engine, path: String
    let base, source, seed, draft: String
    let prompt, reply: String
    private(set) var contextPath, context, selecting, answer: String
    let asking: Bool
    let area: Area
    let mode: Layout
    let route: Route
    let page: Int
    let showSidebar, showAgent: Bool

    @MainActor init(_ desk: Desk) {
        entry = desk.entry
        engine = desk.engine
        path = desk.path
        base = desk.base
        source = desk.source
        draft = desk.draft
        seed = draft.isEmpty ? "" : desk.seed
        prompt = desk.prompt
        contextPath = desk.contextPath
        context = desk.context
        selecting = desk.selecting
        answer = desk.answer
        asking = desk.asking
        reply = desk.reply
        area = desk.area
        mode = desk.mode
        route = desk.route
        page = desk.page
        showSidebar = desk.showSidebar
        showAgent = desk.showAgent
    }

    // A reference or selection whose file is not packaged (excluded or deleted since) is dropped
    // with the text derived from it, so the export neither fails nor carries excluded content.
    fileprivate func limited(to files: Set<String>) -> ProgressState {
        var state = self
        if !files.contains(contextPath) { state.contextPath = ""; state.context = "" }
        if !selecting.isEmpty && !files.contains(selecting) { state.selecting = ""; state.answer = "" }
        return state
    }
}

// One UTF-8 JSON line, the files in manifest order, then SHA-256 over both.
// Uncompressed payloads allow us to cap the total size before decoding.
struct ProgressPackage: Codable, Sendable {
    struct File: Codable, Sendable {
        let path: String
        let size: Int
    }

    let format: String
    let version: Int
    let state: ProgressState
    let files: [File]

    private static let identifier = "AIPaperEditor.Progress"
    private static let fileLimit = 50_000_000
    private static let headerLimit = 12_000_000
    private static let checksumSize = SHA256.byteCount
    private static var invalid: Issue {
        Issue(tr("进度文件损坏，或包含无效路径和配置。", "The progress file is damaged or contains invalid paths or settings."))
    }
    private static var tooLarge: Issue {
        Issue(tr("进度最多包含 1000 个文件，共 50 MB，单份编辑文本上限 2 MB。",
                 "Progress supports up to 1,000 files totaling 50 MB and 2 MB per editor text."))
    }
    static var occupied: Issue {
        Issue(tr("请选择尚不存在的新名称，已有文件或目录不会被覆盖。",
                 "Choose a new name. Existing files and folders will be left intact."))
    }

    private static let folders: Set<String> = ["paper", "templates", "references", "data", "research", "projects"]
    private static let ignored: Set<String> = [
        "build", "node_modules", "__pycache__", "deriveddata", "cache", "caches", "venv",
        "id_rsa", "id_ed25519", "id_dsa", "id_ecdsa", "auth.json", "keychain"
    ]
    private static let privateNames: Set<String> = [
        "credentials", "secret", "secrets", "token", "tokens", "api_key", "api-key", "apikey", "api-keys", "apikeys"
    ]
    private static let ignoredExtensions: Set<String> = [
        "aiprogress", "key", "pem", "p12", "pfx", "keychain", "keychain-db", "env", "log",
        "pyc", "aux", "fls", "fdb_latexmk", "synctex", "blg"
    ]

    private static func allowed(_ path: String, directory: Bool = false) -> Bool {
        guard path.utf8.count <= 800, !path.contains("\\"), !path.contains(":"),
              path.rangeOfCharacter(from: .controlCharacters) == nil else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard let root = parts.first, parts.count <= 32 else { return false }
        if !directory && parts.count == 1 { return path == "README.md" || path == "AGENTS.md" }
        guard folders.contains(String(root)), directory || parts.count > 1 else { return false }
        return parts.allSatisfy { part in
            guard !part.isEmpty, !part.hasPrefix("."), part.utf8.count <= 255 else { return false }
            let name = part.lowercased()
            return !ignored.contains(name) && !privateNames.contains((name as NSString).deletingPathExtension)
                && !ignoredExtensions.contains((name as NSString).pathExtension)
                && !name.hasSuffix(".synctex.gz") && !name.hasPrefix("client_secret")
        }
    }

    private func validate(payload: Data) throws {
        guard format == Self.identifier else { throw Self.invalid }
        guard version == 1 else {
            throw Issue(tr("此版本的进度文件暂不受支持。", "This progress file version is unsupported."))
        }
        let texts = [state.source, state.base, state.seed, state.draft, state.prompt, state.context, state.answer, state.reply]
        guard files.count <= 1_000, payload.count <= Self.fileLimit,
              texts.allSatisfy({ $0.utf8.count <= 2_000_000 }) else { throw Self.tooLarge }
        guard ["XeLaTeX", "LuaLaTeX", "pdfLaTeX"].contains(state.engine),
              (0...1_000_000).contains(state.page),
              [state.entry, state.path].allSatisfy({
                  $0.hasPrefix("paper/") && $0.hasSuffix(".tex") && !($0 as NSString).lastPathComponent.hasPrefix("-")
              }) else { throw Self.invalid }

        var paths = Set<String>(), unique = Set<String>()
        var offset = payload.startIndex
        for file in files {
            guard Self.allowed(file.path), unique.insert(file.path.lowercased()).inserted,
                  file.size >= 0, file.size <= payload.endIndex - offset else { throw Self.invalid }
            let end = offset + file.size
            if file.path == state.entry || file.path == state.path {
                guard file.size <= 2_000_000, String(data: payload[offset..<end], encoding: .utf8) != nil
                else { throw Self.invalid }
            }
            paths.insert(file.path)
            offset = end
        }
        guard offset == payload.endIndex, paths.contains(state.entry), paths.contains(state.path),
              state.contextPath.isEmpty || paths.contains(state.contextPath),
              state.selecting.isEmpty || paths.contains(state.selecting) else { throw Self.invalid }
    }

    private static func read(_ url: URL, limit: Int) throws -> Data {
        let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attributes.isRegularFile == true, attributes.isSymbolicLink != true,
              let count = attributes.fileSize, count >= 0 else { throw invalid }
        guard count <= limit else { throw tooLarge }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let chunk = try file.read(upToCount: min(1_048_576, count + 1 - data.count)), !chunk.isEmpty {
            try Task.checkCancellation()
            data.append(chunk)
            guard data.count <= count else { throw invalid }
        }
        guard data.count == count else { throw invalid }
        return data
    }

    private static func encode(_ state: ProgressState, from space: Workspace) throws -> Data {
        let fm = FileManager.default
        var failure: Error?
        guard let items = fm.enumerator(at: space.url, includingPropertiesForKeys: [
            .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey
        ], options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, error in
            failure = error
            return false
        }) else { throw invalid }
        var files = [File](), payload = Data()
        for case let url as URL in items {
            try Task.checkCancellation()
            let path = url.pathComponents.suffix(items.level).joined(separator: "/")
            let info = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey])
            let directory = info.isDirectory == true
            guard info.isSymbolicLink != true, allowed(path, directory: directory) else {
                if directory { items.skipDescendants() }
                continue
            }
            guard info.isRegularFile == true else { continue }
            guard files.count < 1_000 else { throw tooLarge }
            let data = try read(space.safe(path), limit: fileLimit - payload.count)
            files.append(File(path: path, size: data.count))
            payload.append(data)
        }
        if let failure { throw failure }
        let package = Self(format: identifier, version: 1, state: state.limited(to: Set(files.map(\.path))), files: files)
        try package.validate(payload: payload)
        var data = try JSONEncoder().encode(package)
        guard data.count <= headerLimit else { throw tooLarge }
        data.append(0x0A)
        data.append(payload)
        data.append(contentsOf: SHA256.hash(data: data))
        return data
    }

    @concurrent static func export(_ state: ProgressState, from space: Workspace, to target: URL) async throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: target.path) else { throw occupied }
        let data = try encode(state, from: space)
        let temp = target.deletingLastPathComponent().appendingPathComponent(".aiprogress-\(UUID().uuidString)")
        try data.write(to: temp, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: temp) }
        try Task.checkCancellation()
        try fm.moveItem(at: temp, to: target)
    }

    @concurrent static func unpack(_ input: URL, to stage: Workspace) async throws -> ProgressState {
        let bytes = try read(input, limit: fileLimit + headerLimit + 1 + checksumSize)
        let content = bytes.dropLast(checksumSize)
        guard let split = content.prefix(headerLimit + 1).firstIndex(of: 0x0A),
              SHA256.hash(data: content).elementsEqual(bytes.suffix(checksumSize)),
              let package = try? JSONDecoder().decode(Self.self, from: content[..<split]) else { throw invalid }
        let payload = content[(split + 1)...]
        try package.validate(payload: payload)

        let fm = FileManager.default
        for folder in Workspace.folders {
            try fm.createDirectory(at: stage.safe(folder), withIntermediateDirectories: true)
        }
        var offset = payload.startIndex
        for item in package.files {
            try Task.checkCancellation()
            let target = try stage.safe(item.path)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let end = offset + item.size
            try payload[offset..<end].write(to: target, options: .withoutOverwriting)
            offset = end
        }
        try stage.write(".aipaper/version", "1")
        try stage.write(".aipaper/entry", package.state.entry)
        try stage.write(".aipaper/engine", package.state.engine)
        return package.state
    }
}
