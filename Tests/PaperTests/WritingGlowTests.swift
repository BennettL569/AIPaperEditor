import Foundation
import Testing
@testable import PaperApp

@Suite @MainActor
struct WritingGlowTests {
    @Test func glowFollowsOnlyActiveProseDrafting() {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("WritingGlow-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let desk = Desk(workspace: Workspace(url: folder))
        desk.trusted = false

        desk.flow = "write"
        desk.phase = .writing
        #expect(desk.writingGlowActive)
        desk.phase = .listening
        #expect(desk.writingGlowActive)

        for inactivePhase in [Phase.paused, .review, .idle] {
            desk.phase = inactivePhase
            #expect(!desk.writingGlowActive)
        }

        for nonWritingFlow in ["ask", "research", "knowledgeDiscover"] {
            desk.flow = nonWritingFlow
            desk.phase = .writing
            #expect(!desk.writingGlowActive)
        }
    }
}
