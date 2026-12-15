import Foundation
import Testing
@testable import PaperApp

@Suite @MainActor
struct AssistantTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Ask-\(UUID())")

    @Test func submissionRequiresVisibleText() {
        for prompt in ["", " ", "\n\t  \n"] {
            #expect(!AssistantView.canSubmit(prompt))
        }
        for prompt in ["核对本章引用", "Draft the limitations", "  Outline this section\n"] {
            #expect(AssistantView.canSubmit(prompt))
        }
    }

    @Test func readOnlyQuestionsPreserveUnsavedSource() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false
        let paper = desk.source
        let edits = paper + "\n\\cite{dataset} \\ref{table:1}"
        desk.edit(edits)
        desk.asking = true
        desk.prompt = "核对引用"
        desk.start()
        #expect(desk.reply.contains("\\cite{dataset}"))
        #expect(desk.reply.contains("\\ref{table:1}"))
        desk.prompt = "Outline this section"
        desk.start()
        #expect(desk.reply.contains("\\section{实验与分析}"))
        #expect(desk.inProgress == false && desk.draft.isEmpty)
        #expect(desk.body == edits && desk.dirty)
        #expect(try desk.ws.load(desk.path) == paper)
        desk.attach("data/raw/window.csv")
        #expect(desk.prompt == "Outline this section" && desk.asking)
        #expect(desk.context.contains("MAE"))
    }

    @Test func selectedAPIRequiresReviewAndStaysOutOfProgress() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let suite = "AssistantTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = APISettings(defaults: defaults)
        let desk = Desk(workspace: Workspace(url: folder.appendingPathComponent("sample")), apiSettings: settings)
        desk.trusted = false
        desk.route = .api
        desk.asking = true
        desk.prompt = "Please check this."
        desk.start()
        #expect(desk.sheet == .apiSettings)
        desk.sheet = nil
        var item = APIConfiguration()
        item.model = "not-for-export"
        item.base = "https://example.test/v1"
        try await settings.save(item, key: "session-only-secret", activate: true)
        desk.start()
        #expect(desk.profile.model == item.model)
        #expect(desk.sheet == .api && desk.flow == "ask")
        #expect(desk.pending.contains(desk.prompt))
        #expect(desk.writing == nil && desk.phase == .idle)
        let archive = folder.appendingPathComponent("trial.aiprogress")
        try await ProgressPackage.export(ProgressState(desk), from: desk.ws, to: archive)
        let bytes = try Data(contentsOf: archive)
        for token in [item.base, item.model, "session-only-secret", desk.pending] {
            #expect(bytes.range(of: Data(token.utf8)) == nil)
        }
        desk.sheet = nil
        desk.approveAPI()
        #expect(desk.writing == nil)
        desk.asking = false
        desk.start()
        #expect(desk.sheet == .api && desk.flow == "write")
        #expect(desk.writing == nil)
    }

    @Test func assistantVisibilitySurvivesAreaChanges() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false
        #expect(desk.assistantPresented)
        desk.area = .data
        #expect(!desk.assistantPresented)
        // The inspector collapses for another area and writes `false` back.
        desk.assistantPresented = false
        desk.area = .write
        #expect(desk.showAgent && desk.assistantPresented)
        // Closing it while writing is the user's choice and survives a round trip.
        desk.assistantPresented = false
        desk.area = .files
        desk.area = .write
        #expect(!desk.showAgent && !desk.assistantPresented)
        desk.showAgent.toggle()
        #expect(desk.assistantPresented)
    }

    @Test func languageAndChapterSelection() throws {
        #expect(InterfaceLanguage.usesEnglish("system", preferred: "fr-FR"))
        #expect(!InterfaceLanguage.usesEnglish("system", preferred: "zh-Hans-CN"))
        #expect(!InterfaceLanguage.usesEnglish("zh-Hans", preferred: "en"))
        #expect(InterfaceLanguage.usesEnglish("en", preferred: "zh-Hans"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(workspace: Workspace(url: folder))
        desk.page = 0
        desk.open(Workspace.target)
        #expect(desk.page == 2)
    }
}
