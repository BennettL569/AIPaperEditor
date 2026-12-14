import Foundation

struct Compilation: Sendable {
    let output: Data?
    let log: String
}
actor Typesetter {
    func run(_ ws: Workspace, entry: String, path: String, source: String, engine: String) throws -> Compilation {
        try Task.checkCancellation()
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at:temp) }
        let copy = Workspace(url:temp)
        for name in ws.list("paper") {
            try Task.checkCancellation()
            let dest = try copy.safe(name)
            try fm.createDirectory(at:dest.deletingLastPathComponent(),withIntermediateDirectories:true)
            try fm.copyItem(at:ws.safe(name),to:dest)
        }
        try copy.write(path,source)
        let main = try copy.safe(entry)
        guard fm.fileExists(atPath:main.path), !main.lastPathComponent.hasPrefix("-") else { throw Issue(tr("找不到有效的主文件", "A valid main file is required.")) }
        let p = Process()
        let exe = "/Library/TeX/texbin/latexmk"
        guard fm.isExecutableFile(atPath:exe) else { throw Issue(tr("未找到 latexmk，请安装 MacTeX。", "Install MacTeX to use latexmk.")) }
        p.executableURL = URL(fileURLWithPath:exe)
        p.arguments = ["-norc",engine == "pdfLaTeX" ? "-pdf" : engine == "LuaLaTeX" ? "-lualatex" : "-xelatex","-no-shell-escape","-interaction=nonstopmode","-file-line-error","-halt-on-error","-outdir=build","./"+main.lastPathComponent]
        p.currentDirectoryURL = main.deletingLastPathComponent()
        p.environment = ["PATH":"/Library/TeX/texbin:/usr/bin:/bin:/usr/sbin:/sbin","HOME":temp.path,"LANG":"en_US.UTF-8","openin_any":"p","openout_any":"p"]
        let log = temp.appendingPathComponent("output.txt")
        fm.createFile(atPath:log.path,contents:nil)
        let handle = try FileHandle(forWritingTo:log)
        p.standardOutput = handle
        p.standardError = handle
        p.standardInput = FileHandle.nullDevice
        try p.run()
        let deadline = Date().addingTimeInterval(35)
        while p.isRunning && Date() < deadline && !Task.isCancelled { Thread.sleep(forTimeInterval:0.04) }
        if p.isRunning { p.terminate(); throw Issue(tr("排版已取消或超过 35 秒", "Typesetting was canceled or exceeded 35 seconds.")) }
        try handle.close()
        let summary = String(decoding:try Data(contentsOf:log).suffix(18000),as:UTF8.self)
        let pdf = main.deletingLastPathComponent().appendingPathComponent("build").appendingPathComponent(main.deletingPathExtension().lastPathComponent+".pdf")
        let bytes = p.terminationStatus == 0 ? try? Data(contentsOf:pdf) : nil
        return Compilation(output:bytes,log:summary)
    }
}

enum Provider: String, CaseIterable, Codable, Sendable {
    case custom = "自定义兼容接口", openAI = "OpenAI", anthropic = "Anthropic"
    var title: String { self == .custom ? tr("自定义兼容接口", "Custom (Chat Completions)") : rawValue }
}
struct Profile: Sendable {
    var provider = Provider.custom
    var base = ""
    var model = ""
    var key = ""
    var savedKey: (id: UUID, storage: any APISecretStorage)?
    var url: URL? {
        switch provider {
        case .custom:
            guard var url = URL(string:base, encodingInvalidCharacters: false), let host = url.host, !host.isEmpty, (1...65535).contains(url.port ?? 443), url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
                  url.scheme == "https" || (url.scheme == "http" && ["127.0.0.1","localhost","::1","[::1]"].contains(host)) else { return nil }
            if !url.path.hasSuffix("/chat/completions") {url.appendPathComponent("chat/completions")}
            return url
        case .openAI: return URL(string:"https://api.openai.com/v1/responses")
        case .anthropic: return URL(string:"https://api.anthropic.com/v1/messages")
        }
    }
    static func validKey(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { (33...126).contains($0) }
    }
    var valid: Bool {
        url != nil && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            (savedKey != nil || Self.validKey(key))
    }
    func request(_ prompt: String) async throws -> URLRequest {
        guard valid, let url else {
            throw Issue(tr("请先填写模型、API 密钥和有效地址。", "Enter a model, API key and a valid URL in Settings."))
        }
        var key = self.key
        if let savedKey {
            let secret = try await savedKey.storage.read(savedKey.id)
            guard secret.endpoint == url, secret.provider == provider, Self.validKey(secret.key) else {
                throw Issue(tr("密钥与当前地址不匹配。请在设置中重新输入密钥。", "The key does not match this endpoint. Re-enter it in Settings."))
            }
            key = secret.key
        }
        try Task.checkCancellation()
        var req = URLRequest(url:url,timeoutInterval:65)
        req.httpMethod = "POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        var data: [String:Any] = ["stream":true,"model":model]
        if provider == .anthropic {
            req.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
            req.setValue(key,forHTTPHeaderField:"x-api-key")
            data["max_tokens"] = 2048
        } else { req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization") }
        if provider == .openAI {data["input"] = prompt;data["store"] = false}
        else {data["messages"] = [["role":"user","content":prompt]]}
        req.httpBody = try JSONSerialization.data(withJSONObject:data)
        return req
    }
    func parse(_ line: String) throws -> (text:String, done:Bool) {
        guard line.hasPrefix("data:") else { return ("",false) }
        let payload = line.dropFirst(5).trimmingCharacters(in:.whitespaces)
        if payload == "[DONE]" { return ("",true) }
        guard let json = try JSONSerialization.jsonObject(with:Data(payload.utf8)) as? [String:Any] else { throw Issue(tr("响应格式不正确", "Unexpected response format.")) }
        let type = json["type"] as? String ?? ""
        if json["error"] != nil || ["error","response.failed","response.incomplete"].contains(type) {throw Issue(tr("服务返回错误或输出不完整", "The service returned an error or an incomplete response."))}
        switch provider {
        case .custom:
            let choice = (json["choices"] as? [[String:Any]])?.first
            if let reason = choice?["finish_reason"] as? String, reason != "stop" {throw Issue(tr("模型提前结束，请检查长度或接口协议。", "The model stopped early. Check the output limit and API protocol."))}
            return ((choice?["delta"] as? [String:Any])?["content"] as? String ?? "",false)
        case .openAI:
            return (type == "response.output_text.delta" ? json["delta"] as? String ?? "" : "", type == "response.completed")
        case .anthropic:
            let d = json["delta"] as? [String:Any]
            if let reason = d?["stop_reason"] as? String, reason != "end_turn" {throw Issue(tr("模型提前结束。", "The model stopped early."))}
            return (d?["type"] as? String == "text_delta" ? d?["text"] as? String ?? "" : "",type == "message_stop")
        }
    }
    @MainActor func stream(_ prompt:String, receive: (String) -> Void) async throws {
        let session = URLSession(configuration:.ephemeral,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:request(prompt))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {throw Issue(tr("请求失败，HTTP \(status)。请检查地址、权限及额度。", "HTTP \(status). Check the API URL, permissions and quota."))}
        var count = 0
        for try await line in bytes.lines {
            try Task.checkCancellation()
            let chunk = try parse(line)
            if !chunk.text.isEmpty {
                count += chunk.text.utf8.count
                guard count <= 100_000 else {throw Issue(tr("响应过长，已停止", "The response exceeded the size limit."))}
                receive(chunk.text)
            }
            if chunk.done && count > 0 {return}
        }
        throw Issue(tr("未收到完整的流式结束事件。请检查接口是否支持 SSE。", "The stream ended unexpectedly. Check whether the endpoint supports SSE."))
    }
}
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

