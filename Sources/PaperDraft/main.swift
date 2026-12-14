import Foundation
func stop(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message+"\n").utf8))
    exit(1)
}
let args = CommandLine.arguments.dropFirst()
guard let directory = ProcessInfo.processInfo.environment["PAPER_DRAFT_INBOX"],
      let arg = args.first, args.count == 1, (1...2400).contains(arg.utf8.count) else {
    stop("请在应用终端中输入 paper-draft '一句正文'，最后输入 paper-draft --finish")
}
let box = URL(fileURLWithPath:directory)
guard let id = try? String(contentsOf:box.appendingPathComponent("active"),encoding:.utf8),
      UUID(uuidString:id) != nil else {stop("请在编辑器中启用「接收终端草稿」")}
let key = String(DispatchTime.now().uptimeNanoseconds) + "-" + UUID().uuidString
let dest = box.appendingPathComponent(id).appendingPathComponent(key)
do {
    try arg.write(to:dest,atomically:true,encoding:.utf8)
    print(arg == "--finish" ? "已提交结束标记" : "已发送草稿片段")
} catch {stop("写入失败，接收可能已结束")}
