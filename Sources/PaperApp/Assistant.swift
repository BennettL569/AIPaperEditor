import SwiftUI

struct AssistantView: View {
    @Bindable var d:Desk
    func quick(_ title:String,_ icon:String,_ task:String) -> some View {
        Button {
            d.prompt = task;d.start()
        }label:{
            HStack(spacing:10){Image(systemName:icon).frame(width:17).foregroundStyle(Color.pine)
                Text(title);Spacer();Image(systemName:"arrow.up.right").font(.caption).foregroundStyle(.secondary)
            }.padding(.horizontal,11).frame(height:38).background(Color.paper,in:RoundedRectangle(cornerRadius:9)).overlay(RoundedRectangle(cornerRadius:9).stroke(Color.secondary.opacity(0.18)))
        }.buttonStyle(.plain)
    }
    var explanation:String {
        switch d.route {
        case .offline: "预设文案逐字演示，不联网。可试用下方任务。"
        case .replay: "分句回放专用工具的写入过程，不会启动任何 CLI。"
        case .live: "真实本机终端。由你启动 CLI 并提交任务，应用只接收专用工具发送的草稿。"
        case .api: d.profile.valid ? "\(d.profile.provider.rawValue) · \(d.profile.model)":"需在设置中填写个人 API Key。"
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {Label("写作助手",systemImage:"sparkles").font(.headline).foregroundStyle(Color.pine)
                Spacer();IconAction("slider.horizontal.3","模型设置"){d.sheet = .settings}
            }.frame(height:38).padding(.horizontal,15)
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:14) {
                    Picker("来源",selection:$d.route) {
                        ForEach(Route.allCases,id:\.self){Text($0.rawValue).tag($0)}
                    }.labelsHidden().controlSize(.large).disabled(d.inProgress)
                    Text(explanation).font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Divider()
                    Text("写入位置").font(.caption).foregroundStyle(.secondary)
                    HStack {Image(systemName:"doc.text").foregroundStyle(Color.pine);Text(d.name).font(.system(size:12.5,design:.monospaced)).lineLimit(1);Spacer();Text(d.insertAt == d.source.endIndex ? "文末":"正文末尾").font(.caption).foregroundStyle(.secondary)}
                    if !d.contextPath.isEmpty {
                        HStack{
                            Label((d.contextPath as NSString).lastPathComponent,systemImage:"paperclip").lineLimit(1)
                            Spacer()
                            Button{d.context = "";d.contextPath = ""}label:{Image(systemName:"xmark")}.buttonStyle(.plain).disabled(d.inProgress)
                        }.padding(9).background(Color.pine.opacity(0.08),in:RoundedRectangle(cornerRadius:8))
                    } else if !d.inProgress {
                        Menu {
                            ForEach(d.paths.filter{$0.hasPrefix("data/") || $0.hasPrefix("projects/") || $0.hasPrefix("research/")},id:\.self){f in Button(f){d.reference(f)}}
                        }label:{Label("引用研究资料",systemImage:"plus.circle")}.menuStyle(.borderlessButton).foregroundStyle(Color.pine)
                    }
                    if !d.inProgress {
                        Divider()
                        Text("快捷任务").font(.caption).foregroundStyle(.secondary)
                        VStack(spacing:8) {
                            quick("分析实验结果","chart.bar","请根据文中已有结果续写讨论并核算相对变化。")
                            quick("补充研究局限","text.append","请补充研究局限，不要虚构结果。")
                            quick("讨论窗口长度","waveform.path.ecg","讨论窗口长度对预测的影响。")
                        }
                        if !d.progress.isEmpty {Text(d.progress).foregroundStyle(Color.pine)}
                        if !d.undoSteps.isEmpty {Button("撤销上次保存或导入"){d.undo()}}
                    } else {
                        VStack(alignment:.leading,spacing:12) {
                            HStack {
                                if d.phase == .writing {ProgressView().controlSize(.small)}
                                else {Image(systemName:d.phase == .review ? "checkmark.circle":"clock")}
                                Text(d.phase == .paused ? "已暂停":d.progress).fontWeight(.semibold)
                            }.foregroundStyle(Color.pine)
                            if !d.prompt.isEmpty {Text(d.prompt).font(.callout).lineLimit(3)}
                            Text("已收到 \(d.draft.count) 字 · 原稿未写入").font(.caption).foregroundStyle(.secondary)
                            if d.phase == .listening {
                                Button("发送一条工具测试指令"){
                                    d.perform {
                                        if let id = d.receiving {try d.ws.write(".aipaper/inbox/"+id+"/"+String(DispatchTime.now().uptimeNanoseconds),"这是一句来自草稿接收测试的文字。")}
                                    }
                                }
                            }
                            if d.phase == .review {Button("复制草稿"){d.copy(d.draft)}}
                        }.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(Color.pine.opacity(0.08),in:RoundedRectangle(cornerRadius:10))
                    }
                }.padding(16)
            }
            if d.inProgress {
                HStack {
                    Button("放弃"){d.discard()}
                    Spacer()
                    if d.phase == .review {Button("接受并保存"){d.save(accept:true)}.buttonStyle(Primary()).disabled(d.changed)}
                    else {
                        if d.route == .offline || d.route == .replay {
                            Button(d.phase == .paused ? "继续":"暂停"){d.phase = d.phase == .paused ? .writing:.paused}
                        }
                        Button("结束"){d.finish()}.buttonStyle(Primary())
                    }
                }.padding(14)
            } else {
                VStack(alignment:.leading,spacing:9) {
                    TextField(d.route == .offline || d.route == .replay ? "试试「补充研究局限」":"输入写作要求…",text:$d.prompt,axis:.vertical).lineLimit(3...6).textFieldStyle(.plain)
                    HStack {
                        Text(d.route == .api ? "发送前可核对内容":d.route == .live ? "手动提交":"离线演示").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button{d.start()} label:{Label(d.route == .live ? "准备任务":"开始写作",systemImage:d.route == .live ? "terminal":"arrow.up")}.buttonStyle(Primary())
                    }
                }.padding(13).background(Color.paper,in:RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).stroke(Color.secondary.opacity(0.26))).padding(13)
            }
        }.background(Color.panel.opacity(0.65))
    }
}

