import Foundation

enum ReleaseCheck: Equatable, Sendable {
    static let releases = URL(string: "https://github.com/BennettL569/AIPaperEditor/releases")!
    private static let endpoint = URL(string: "https://api.github.com/repos/BennettL569/AIPaperEditor/releases")!
    static let installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    case newer(String), current(String), unversioned, noRelease, inaccessible, networkError, failed(Int), cliFailed

    var message: String {
        switch self {
        case .newer(let tag): tr("有新版本 \(tag)，请前往 GitHub 查看。", "Version \(tag) is available on GitHub.")
        case .current(let tag): tr("未发现更新的正式版。GitHub 最新版本为 \(tag)。", "No newer stable release found. GitHub lists \(tag).")
        case .unversioned: tr("无法比较版本号，请前往 GitHub 核对。", "Unable to compare versions. Check releases on GitHub.")
        case .noRelease: tr("未找到正式版本。", "No stable release found.")
        case .cliFailed: tr("本机 gh 检查失败，请用已登录 GitHub 的浏览器查看版本。", "The gh check failed. Open Releases in a browser signed in to GitHub.")
        case .inaccessible: tr("无法公开访问版本信息。若仓库为私有，请用已登录 GitHub 的浏览器查看。", "Release information isn’t public. For a private repository, open Releases in a browser signed in to GitHub.")
        case .networkError: tr("无法连接 GitHub，请检查网络后重试。", "Can’t connect to GitHub. Check your connection and try again.")
        case .failed(let status): tr("检查失败（HTTP \(status)）。请稍后重试。", "Check failed (HTTP \(status)). Try again later.")
        }
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    private static func numbers(_ version: String) -> [Int]? {
        let raw = version.hasPrefix("v") || version.hasPrefix("V") ? version.dropFirst() : version[...]
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var result = [0, 0, 0]
        for (index, part) in parts.enumerated() {
            guard part.utf8.allSatisfy({ (48...57).contains($0) }), let number = Int(part) else { return nil }
            result[index] = number
        }
        return result
    }

    static func evaluate(status: Int, data: Data, installed: String?) -> Self {
        switch status {
        case 401, 403, 404: return .inaccessible
        case 200: break
        default: return .failed(status)
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: data) else { return .unversioned }
        return compare(release, installed: installed)
    }

    private static func compare(_ release: Release, installed: String?) -> Self {
        guard !release.draft, !release.prerelease,
              let installed, let local = numbers(installed), let remote = numbers(release.tag_name) else {
            return .unversioned
        }
        return local.lexicographicallyPrecedes(remote) ? .newer(release.tag_name) : .current(release.tag_name)
    }

    static func check() async -> Self {
        let session = URLSession(configuration: .ephemeral, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        @Sendable func get(_ url: URL) async throws -> (Int, Data) {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("AIPaperEditor", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
        }
        return await check(installed: installed, get: get)
    }

    static func check(installed: String?, get: @Sendable (URL) async throws -> (Int, Data)) async -> Self {
        do {
            let (status, data) = try await get(endpoint.appendingPathComponent("latest"))
            // GitHub returns 404 for both private repositories and missing releases.
            if status == 404 {
                let (probe, list) = try await get(endpoint.appending(queryItems: [
                    URLQueryItem(name: "per_page", value: "1")
                ]))
                if probe == 200, let rows = try? JSONDecoder().decode([Release].self, from: list),
                   rows.allSatisfy({ $0.prerelease || $0.draft }) {
                    return .noRelease
                }
            }
            return evaluate(status: status, data: data, installed: installed)
        } catch { return .networkError }
    }
}

extension ReleaseCheck {
    static var ghPath: String? {
        ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/opt/local/bin/gh"]
            .first(where: FileManager.default.isExecutableFile(atPath:))
    }

    static func cliResult(_ data: Data, installed: String?) -> Self {
        guard let releases = try? JSONDecoder().decode([Release].self, from: data) else { return .cliFailed }
        guard let release = releases.first(where: { !$0.draft && !$0.prerelease }) else { return .noRelease }
        return compare(release, installed: installed)
    }

    // Only the explicit “Check with gh” action reaches the authenticated CLI.
    static func checkWithCLI() async -> Self {
        guard let executable = ghPath else { return .cliFailed }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["api", "repos/BennettL569/AIPaperEditor/releases?per_page=100",
                             "--hostname", "github.com", "--jq",
                             "[.[] | select(.draft == false and .prerelease == false) | {tag_name, draft, prerelease}][0:1]"]
        let home = FileManager.default.homeDirectoryForCurrentUser
        process.currentDirectoryURL = home
        process.environment = ["HOME": home.path, "PATH": "/usr/bin:/bin", "GH_PROMPT_DISABLED": "1",
                               "GH_NO_UPDATE_NOTIFIER": "1", "GH_PAGER": "", "NO_COLOR": "1"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try Task.checkCancellation()
            try process.run()
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(15))
            while process.isRunning {
                guard clock.now < deadline else { process.terminate(); return .cliFailed }
                try await Task.sleep(for: .milliseconds(100))
            }
            guard process.terminationStatus == 0 else { return .cliFailed }
            return cliResult(pipe.fileHandleForReading.readDataToEndOfFile(), installed: installed)
        } catch {
            if process.isRunning { process.terminate() }
            return .cliFailed
        }
    }
}
