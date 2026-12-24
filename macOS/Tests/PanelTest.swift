import AppKit

@main enum PanelTest {
    static func main() {
        let screen = CGRect(x: -1512, y: 40, width: 1512, height: 982)
        let layout = IslandLayout(screen: screen, cutout: 196, top: 32)
        let small = layout.frame(expanded: false, asking: false)
        let large = layout.frame(expanded: true, asking: true)
        assert(small.midX == screen.midX && large.midX == small.midX)
        assert(large.maxY == screen.maxY && small.maxY == screen.maxY)
        assert(large.width > small.width && small.width >= 196 + 120)
        assert(small.minY == screen.maxY - 32 && large.height > 300)
        assert(CodexMark.degrees(at: 0.6) == 0)
        assert(abs(CodexMark.degrees(at: 1.55) - 180) < 0.01)
        assert(CodexMark.degrees(at: 2.5) == 360)
        assert(CodexMark.degrees(at: 9.3) == 0)
        let m = IslandModel()
        m.preview(0)
        assert(m.cards.count == 5)
        m.draft = "draft"
        m.step(1)
        assert(m.draft.isEmpty && m.current?.questions.isEmpty == false)
        m.submit()
        assert(m.feedback != "" && !m.busy)
        m.preview(0)
        m.stop()
        assert(m.armed)
        m.step(1)
        assert(!m.armed)
        m.preview(0)
        m.stop()
        m.stop()
        assert(!m.armed && m.feedback != "")
        print("PASS • panel geometry, demo isolation, stop confirmation and chat switching")
    }
}
