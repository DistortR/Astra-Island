import AppKit
import SwiftUI

struct IslandLayout {
    var screen: CGRect
    var cutout: CGFloat
    var top: CGFloat
    var bar: CGFloat { top > 0 ? top : 32 }
    func frame(expanded: Bool, asking: Bool) -> CGRect {
        let width = min(screen.width, max(cutout + 156, expanded ? 460 : 280))
        let height = bar + (expanded ? (asking ? 302 : 208) : 0)
        return CGRect(x: screen.midX - width / 2, y: screen.maxY - height, width: width, height: height).integral
    }
}

final class IslandModel: ObservableObject {
    @Published var cards = [Card]()
    @Published var selection = 0
    @Published var expanded = false
    @Published var draft = ""
    @Published var feedback = ""
    @Published var armed = false
    @Published var busy = false
    @Published var connected = false
    @Published var demo = false
    @Published var paused = false
    @Published var cutout: CGFloat = 190
    @Published var bar: CGFloat = 32
    var resize: () -> Void = {}
    var close: () -> Void = {}
    var current: Card? { cards.indices.contains(selection) ? cards[selection] : nil }
    var question: Question? { current?.questions.first }
    var writable: Bool { current != nil && (connected || demo) && !busy && current?.end == nil && pending == nil }
    private let queue = DispatchQueue(label: "astra.sessions", qos: .utility)
    private let feed = Feed()
    private var scanning = false
    private var checked = Date.distantPast
    private var generation = 0
    private var confirmation = Date.distantPast
    private var pending: Question?
    private var dismissed = [Target]()

    func refresh() {
        guard !demo, !paused, !scanning else { return }
        scanning = true
        let check = Date().timeIntervalSince(checked) >= 4 && expanded
        let previous = current
        let revision = generation
        queue.async {
            let live = self.feed.scan()
            let eligible = check && previous.map(self.feed.canControl) == true
            DispatchQueue.main.async {
                self.scanning = false
                guard !self.demo, !self.paused, self.generation == revision else { return }
                self.receive(live)
                if check, self.generation == revision {
                    self.connected = eligible
                    self.checked = Date()
                }
            }
        }
    }

    private func receive(_ live: [Card]) {
        let old = current
        dismissed.removeAll { t in !live.contains { $0.target == t } }
        var next = live.filter { !dismissed.contains($0.target) }
        let order = cards.map(\.id)
        next.sort { (order.firstIndex(of: $0.id) ?? Int.max) < (order.firstIndex(of: $1.id) ?? Int.max) }
        if expanded, let old, old.end != nil, old.questions.isEmpty,
            !next.contains(where: { $0.id == old.id })
        {
            next.append(old)
        }
        let index = next.firstIndex { $0.id == old?.id } ?? 0
        if !expanded, let i = next.firstIndex(where: { !$0.questions.isEmpty }) {
            selection = i
        } else {
            selection = index
        }
        cards = next
        if old?.target != current?.target || old?.questions.first != question || old?.end != current?.end {
            reset()
        }
        if cards.isEmpty { expanded = false }
        resize()
    }

    private func reset() {
        generation += 1
        draft = ""
        feedback = ""
        busy = false
        pending = nil
        armed = false
        connected = false
        checked = .distantPast
        confirmation = .distantPast
    }

    func step(_ delta: Int) {
        guard cards.count > 1, !busy else { return }
        selection = (selection + delta + cards.count) % cards.count
        reset()
        resize()
        refresh()
    }
    func toggle(_ show: Bool) {
        guard !cards.isEmpty, expanded != show else { return }
        expanded = show
        if show {
            checked = .distantPast
            refresh()
        } else {
            armed = false
            if !demo, let card = current, card.end != nil, card.questions.isEmpty {
                dismissed.append(card.target)
                receive(cards)
            }
        }
        resize()
    }
    func stop() {
        guard writable, current?.menu == nil else { return }
        if armed && Date() < confirmation {
            armed = false
            send(.stop, answer: false)
            return
        }
        armed = true
        confirmation = Date().addingTimeInterval(3.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            if Date() >= self.confirmation { self.armed = false }
        }
    }
    func submit(_ choice: String? = nil) {
        let value = (choice ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            feedback = "Enter a reply first"
            return
        }
        guard value.count <= 8000 else {
            feedback = "Limit your reply to 8,000 characters"
            return
        }
        send(.message(value), answer: question != nil)
    }
    private func send(_ action: Action, answer: Bool) {
        guard writable, let card = current else { return }
        if demo {
            feedback = "Preview only · nothing sent"
            return
        }
        busy = true
        armed = false
        feedback = "Sending…"
        let revision = generation
        queue.async {
            let result = Result { try self.feed.send(action, card: card, answer: answer) }
            DispatchQueue.main.async {
                guard self.generation == revision else { return }
                self.busy = false
                switch result {
                case .success:
                    self.draft = ""
                    if answer { self.pending = self.question }
                    if case .stop = action {
                        self.feedback = "Stop requested"
                    } else {
                        self.feedback = answer ? "Answer sent · awaiting Codex" : "Message sent"
                    }
                case .failure(let error):
                    switch error {
                    case ControlError.uncertain: self.feedback = "Unconfirmed · check Codex before retrying"
                    case ControlError.changed: self.feedback = "Chat changed · nothing sent"
                    case ControlError.declined: self.feedback = "Codex declined · check the chat"
                    default: self.feedback = "Connection lost · retrying connection"
                    }
                    self.connected = false
                    self.checked = .distantPast
                }
                self.refresh()
            }
        }
    }

    func live(paused: Bool = false) {
        demo = false
        self.paused = paused
        expanded = false
        cards = []
        selection = 0
        reset()
        resize()
        refresh()
    }

    func preview(_ index: Int) {
        paused = false
        demo = true
        reset()
        let now = Date()
        cards = (0..<5).map { i in
            var card = Card(
                target: Target(thread: "demo-\(i)", turn: "preview"), project: "Astra Island",
                client: i % 2 == 0 ? "Desktop" : "CLI", start: now.addingTimeInterval(-76), updated: now)
            card.operations = 14
            card.files = ["A", "B", "C"]
            card.title = "Building the notch panel"
            card.note = "Checking that the panel stays aligned when you switch Spaces."
            card.activity = "Running checks"
            card.recent = [2, 4, 5, 6, 7, 11, 15, 16, 17, 19, 21, 27, 30, 32].map {
                now.addingTimeInterval(-Double($0))
            }
            card.total = 5
            card.count = 3
            if i == 1 {
                card.questions = [
                    Question(
                        message: "demo", index: 0, title: "Which accent should we use?",
                        options: ["Ocean blue", "Mint green", "Amber"])
                ]
            } else if i == 2 {
                card.total = 0
                card.title = "Reading the project"
            } else if i >= 3 {
                card.end = now
                card.stopped = i == 4
                card.count = i == 3 ? 5 : 3
                card.note =
                    i == 3 ? "The panel is ready. All five checks passed." : "Work stopped at your request."
            }
            return card
        }
        selection = index
        resize()
    }
}
