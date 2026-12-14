import Testing
import Foundation
import PDFKit
@testable import PaperApp

private func sample() throws -> Workspace {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("示例 文稿-"+UUID().uuidString)
    let w = Workspace(url:dir)
    try w.create(sample:true)
    return w
}
@Test @MainActor func terminalAndConflict() throws {
    let w = try sample()
    defer {try? FileManager.default.removeItem(at:w.url)}
    let desk = Desk(workspace:w)
    desk.trusted = false
    let original = desk.base
    desk.receive()
    #expect(desk.phase == .listening)
    let binary = URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(".build/release/PaperDraft")
    func send(_ line:String) throws {
        let p = Process()
        p.executableURL = binary
        p.arguments = [line]
        p.environment = ["PAPER_DRAFT_INBOX":desk.inbox.path]
        try p.run();p.waitUntilExit()
        #expect(p.terminationStatus == 0)
    }
    try send("这里是第一句。")
    desk.pulse()
    #expect(desk.draft == "这里是第一句。")
    #expect(try w.load(desk.path) == original)
    try send("这是第二句。")
    try send("--finish")
    desk.pulse()
    #expect(desk.phase == .review)
    #expect(desk.draft == "这里是第一句。这是第二句。")
    #expect(try w.load(desk.path) == original)
    desk.save(accept:true)
    #expect(try w.load(desk.path).hasSuffix("第二句。"))
    desk.undo()
    #expect(try w.load(desk.path) == original)
    desk.receive()
    try send("保留草稿")
    try send("--finish")
    desk.pulse()
    try w.write(desk.path,"手动修改")
    desk.save(accept:true)
    #expect(desk.message != nil)
    #expect(try w.load(desk.path) == "手动修改")
    #expect(desk.draft == "保留草稿")
}
@Test @MainActor func compileDraft() async throws {
    let w = try sample()
    defer {try? FileManager.default.removeItem(at:w.url)}
    let desk = Desk(workspace:w)
    desk.schedule()
    await desk.buildTask?.value
    #expect(desk.pdf?.pageCount == 3)
    let old = desk.source
    desk.begin()
    desk.draft = desk.offlineText().joined()
    desk.finish()
    await desk.buildTask?.value
    #expect(desk.pdfCurrent)
    #expect(desk.pdf?.string?.contains("16%") == true)
    #expect(try w.load(desk.path) == old)
    let good = desk.pdf
    desk.draft = "\\unknownTestFailure"
    desk.schedule()
    await desk.buildTask?.value
    #expect(desk.buildError)
    #expect(good === desk.pdf)
}
@Test @MainActor func importAndSafePaths() throws {
    let w = try sample()
    defer {try? FileManager.default.removeItem(at:w.url)}
    let d = Desk(workspace:w);d.trusted = false
    try w.write("example.csv","x,y\n0,1\n1,4")
    try d.importFiles([w.file("example.csv")],template:false)
    #expect(try w.load("data/raw/example.csv") == w.load("example.csv"))
    #expect(throws:Issue.self){try d.importFiles([w.file("example.csv")],template:false)}
    d.undo()
    #expect(!w.list().contains("data/raw/example.csv"))
    #expect(w.list().contains("example.csv"))
    #expect(throws:Issue.self){try w.write("../no.txt","test")}
    try FileManager.default.createSymbolicLink(at:w.file("link"),withDestinationURL:w.file("paper"))
    #expect(throws:Issue.self){try w.write("link/main.tex","test")}
}
@Test func responses() throws {
    var p = Profile(base:"https://example.com/v1",model:"model",key:"test")
    #expect(p.url?.path == "/v1/chat/completions")
    #expect(try p.parse(#"data: {"choices":[{"delta":{"content":"正文"}}]}"#).text == "正文")
    p.base = "http://example.com"
    #expect(!p.valid)
    p.provider = .openAI
    #expect(try p.parse(#"data: {"type":"response.output_text.delta","delta":"新增"}"#).text == "新增")
    #expect(try p.parse(#"data: {"type":"response.completed"}"#).done)
    #expect(try p.parse(#"data: {"type":"other","delta":"不可见"}"#).text.isEmpty)
    p.provider = .anthropic
    #expect(try p.parse(#"data: {"delta":{"type":"text_delta","text":"正文"}}"#).text == "正文")
    #expect(try p.parse(#"data: {"type":"message_stop"}"#).done)
    #expect(throws:Issue.self){ try p.parse(#"data: {"type":"error"}"#) }
}

@Test @MainActor func exportAndTemplate() async throws {
    let w = try sample()
    defer {try? FileManager.default.removeItem(at:w.url)}
    let desk = Desk(workspace:w)
    desk.schedule()
    await desk.buildTask?.value
    desk.export(pdfOnly:true,reveal:false)
    desk.export(pdfOnly:false,reveal:false)
    let list = w.list("exports")
    let pdf = try #require(list.first{$0.hasSuffix(".pdf")})
    #expect(PDFDocument(url:w.file(pdf))?.pageCount == 3)
    let zip = try #require(list.first{$0.hasSuffix(".zip")})
    let target = w.file("unpacked")
    let task = Process()
    task.executableURL = URL(fileURLWithPath:"/usr/bin/unzip")
    task.arguments = ["-q",w.file(zip).path,"-d",target.path]
    try task.run()
    task.waitUntilExit()
    #expect(task.terminationStatus == 0)
    let unpacked = Workspace(url:target)
    #expect(unpacked.list() == w.list("paper"))
    let output = try await Typesetter().run(unpacked,entry:Workspace.main,path:desk.path,source:try unpacked.load(desk.path),engine:"XeLaTeX")
    let content = try #require(output.output)
    #expect(PDFDocument(data:content)?.pageCount == 3)
    try w.write("template.tex","\\documentclass{article}\n\\begin{document}\nTemplate test.\n\\end{document}")
    try desk.importFiles([w.file("template.tex")],template:true)
    desk.begin()
    desk.draft = "Inserted draft."
    desk.finish()
    await desk.buildTask?.value
    #expect(desk.pdf?.string?.contains("Inserted draft.") == true)
    #expect(try w.load(desk.entry).contains("Inserted draft.") == false)
}

@Test func existingWorkspace() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let src = Workspace(url:root.appendingPathComponent("原始文件"))
    defer {try? FileManager.default.removeItem(at:root)}
    try src.write("main.tex","\\documentclass{article}\\begin{document}\\input{sections/part}\\end{document}")
    try src.write("sections/part.tex","Original chapter.")
    try src.write("result.csv","x,y\n0,1")
    try src.write("script.py","print('demo')")
    try src.write("ideas.md","A note")
    let prior = src.list()
    let target = root.appendingPathComponent("整理结果")
    let result = try Workspace.organize(from:src.url,to:target)
    #expect(try result.load("data/raw/imported/result.csv") == src.load("result.csv"))
    #expect(try result.load("projects/imported/script.py") == src.load("script.py"))
    #expect(try result.load("research/ideas/imported/ideas.md") == src.load("ideas.md"))
    #expect(src.list() == prior)
    let entry = try result.load(".aipaper/entry")
    let output = try await Typesetter().run(result,entry:entry,path:entry,source:try result.load(entry),engine:"XeLaTeX")
    #expect(output.output != nil)
    #expect(throws:Issue.self){try Workspace.organize(from:src.url,to:target)}
}
