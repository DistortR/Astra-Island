import SwiftUI

extension Card {
    var tint: Color {
        if !questions.isEmpty { return Color(red: 1, green: 0.78, blue: 0.34) }
        if stopped { return .pink }
        return end == nil ? Color(red: 0.35, green: 0.86, blue: 1) : .mint
    }
    var progress: String {
        if end != nil && questions.isEmpty { return stopped ? "STOP" : "DONE" }
        if !questions.isEmpty { return "ASK" }
        if total > 0 { return "\(Int(Double(count)/Double(total)*100))%" }
        return "LIVE"
    }
}

struct CodexMark: NSViewRepresentable {
    let operations: Int
    @Environment(\.accessibilityReduceMotion) private var reduce

    static let icon: NSImage = {
        let path =
            Bundle.main.url(forResource: "codex", withExtension: "svg")
            ?? Bundle.main.bundleURL.appendingPathComponent("codex.svg")
        let image =
            NSImage(contentsOf: path) ?? NSImage(systemSymbolName: "terminal", accessibilityDescription: "Codex")!
        image.isTemplate = true
        image.size = NSSize(width: 18, height: 18)
        return image
    }()

    // Match Spark.qml: wait 700 ms, turn over 1.7 s, then rest for 6.6 s.
    static func spin() -> CAKeyframeAnimation {
        let spin = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        spin.duration = 9
        spin.keyTimes = [0, NSNumber(value: 0.7 / 9), NSNumber(value: 2.4 / 9), 1]
        spin.values = [0.0, 0.0, Double.pi * 2, Double.pi * 2]
        spin.timingFunctions = [
            .init(name: .linear), .init(controlPoints: 0.65, 0, 0.35, 1), .init(name: .linear),
        ]
        spin.repeatCount = .infinity
        return spin
    }

    final class Glyph: NSView {
        let color = CAGradientLayer()
        var previous: Int?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Glyph {
        let view = Glyph(frame: CGRect(x: 0, y: 0, width: 26, height: 26))
        view.wantsLayer = true
        let glyph = view.color
        glyph.frame = view.bounds
        glyph.colors = [
            NSColor(srgbRed: 0.70, green: 0.57, blue: 1, alpha: 1).cgColor,
            NSColor(srgbRed: 0.44, green: 0.9, blue: 1, alpha: 1).cgColor, NSColor.white.cgColor,
        ]
        glyph.locations = [0, 0.68, 1]
        glyph.startPoint = CGPoint(x: 0, y: 0)
        glyph.endPoint = CGPoint(x: 1, y: 1)
        let mask = CALayer()
        mask.frame = glyph.bounds
        var rect = NSRect(x: 0, y: 0, width: 96, height: 96)
        mask.contents = Self.icon.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        glyph.mask = mask
        view.layer?.addSublayer(glyph)
        return view
    }
    func updateNSView(_ view: Glyph, context: Context) {
        let glyph = view.color
        defer { view.previous = operations }
        if reduce {
            glyph.removeAllAnimations()
            return
        }
        if glyph.animation(forKey: "spin") == nil {
            glyph.add(Self.spin(), forKey: "spin")
            let breathe = CAKeyframeAnimation(keyPath: "transform.scale")
            breathe.values = [1, 0.89, 1, 1]
            breathe.keyTimes = [0, NSNumber(value: 1.2 / 4.5), NSNumber(value: 2.4 / 4.5), 1]
            breathe.duration = 4.5
            breathe.timingFunctions = Array(repeating: .init(name: .easeInEaseOut), count: 3)
            breathe.repeatCount = .infinity
            glyph.add(breathe, forKey: "breathe")
        }
        if let previous = view.previous, operations > previous {
            let tilt = CAKeyframeAnimation(keyPath: "transform.rotation.z")
            tilt.isAdditive = true
            tilt.duration = 0.55
            tilt.keyTimes = [0, 0.28, 0.82, 1]
            tilt.values = [0, -Double.pi / 15, 0.02, 0]
            glyph.add(tilt, forKey: "tilt")
        }
    }
}

private struct Mark: View {
    let card: Card
    var body: some View {
        if card.questions.isEmpty && card.end == nil {
            CodexMark(operations: card.operations).frame(width: 26, height: 26).accessibilityLabel("Codex working")
        } else {
            Image(
                systemName: !card.questions.isEmpty
                    ? "questionmark.bubble.fill" : card.stopped ? "stop.circle.fill" : "checkmark.circle.fill"
            )
            .font(.system(size: 18, weight: .semibold)).foregroundStyle(card.tint)
            .frame(width: 26, height: 26)
        }
    }
}

private struct Pulse: View {
    let card: Card
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { i in
                let n = card.recent.filter { t in
                    let age = (card.end ?? Date()).timeIntervalSince(t)
                    return age >= 0 && Int(age / 5) == 6 - i
                }.count
                Capsule().fill(i < 3 ? Color.purple : card.tint).opacity(n == 0 ? 0.45 : 1)
                    .frame(width: 2.5, height: CGFloat(3 + min(n, 4) * 3))
            }
        }.frame(height: 18).accessibilityHidden(true)
    }
}

struct IslandView: View {
    static var usesGlass: Bool {
        if #available(macOS 26, *) { return !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
        return false
    }
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @ObservedObject var model: IslandModel
    @FocusState private var typing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    private let mono = Font.system(size: 11, weight: .medium, design: .monospaced)
    var body: some View {
        VStack(spacing: 0) {
            if let card = model.current {
                HStack(spacing: 0) {
                    HStack(spacing: 5) {
                        Mark(card: card)
                        if model.expanded {
                            Text("ASTRA").tracking(2).font(.system(size: 10, weight: .bold))
                        } else {
                            Pulse(card: card)
                        }
                    }.frame(maxWidth: .infinity)
                    Color.clear.frame(width: model.cutout)
                    HStack(spacing: 6) {
                        if model.expanded && model.cards.count > 1 {
                            arrow("chevron.left", -1)
                            Text("\(model.selection+1)/\(model.cards.count)").font(mono)
                            arrow("chevron.right", 1)
                        } else {
                            if model.cards.count > 1 {
                                Text("\(model.cards.count)").foregroundColor(.white.opacity(0.7))
                            }
                            Text(card.progress).bold()
                        }
                    }.font(mono).frame(maxWidth: .infinity)
                }.frame(height: model.bar).foregroundStyle(card.tint)
                    .contentShape(Rectangle()).onTapGesture { model.toggle(true) }
                if model.expanded {
                    detail(card).transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            if let card = model.current {
                ZStack {
                    if #available(macOS 26, *), Self.usesGlass, !opaque, model.expanded {
                        Color.clear
                            .glassEffect(
                                .regular.tint(.black.opacity(0.42)),
                                in: UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26))
                        Color.black.opacity(0.34)
                        VStack(spacing: 0) {
                            Color.black.frame(height: model.bar)
                            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(
                                height: 36)
                            Spacer()
                        }
                    } else {
                        Color.black
                    }
                    if model.expanded {
                        LinearGradient(
                            colors: [Color.purple.opacity(0.13), .clear, card.tint.opacity(0.12)],
                            startPoint: .leading, endPoint: .trailing
                        )
                        .mask(
                            LinearGradient(colors: [.clear, .black, .black], startPoint: .top, endPoint: .bottom))
                    }
                }
            }
        }
        .clipShape(
            UnevenRoundedRectangle(
                bottomLeadingRadius: model.expanded ? 26 : 16, bottomTrailingRadius: model.expanded ? 26 : 16)
        )
        .foregroundStyle(.white).environment(\.colorScheme, .dark).preferredColorScheme(.dark)
        .animation(reduce ? nil : .easeOut(duration: 0.18), value: model.expanded)
        .onChange(of: model.current?.target) { _, _ in typing = false }
        .onExitCommand { model.close() }
    }

    private func arrow(_ icon: String, _ amount: Int) -> some View {
        Button {
            model.step(amount)
        } label: {
            Image(systemName: icon).frame(width: 22, height: 25).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(amount == 1 ? "Next chat" : "Previous chat")
    }

    private func detail(_ card: Card) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(card.project).lineLimit(1).truncationMode(.middle)
                Text("·  " + card.client).foregroundStyle(.secondary)
                Spacer()
                if let end = card.end {
                    Text(
                        Duration.seconds(max(0, end.timeIntervalSince(card.start))).formatted(
                            .time(pattern: .minuteSecond)))
                } else if card.menu == nil {
                    Text(card.start, style: .timer).fixedSize()
                }
                Text(card.progress).bold().foregroundStyle(card.tint)
            }.font(mono)
            Text(model.question?.title ?? card.heading).font(.system(size: 18, weight: .semibold))
                .lineLimit(model.question == nil ? 1 : 2).help(model.question?.title ?? card.heading)
            if let q = model.question {
                if card.menu != nil { Text(card.note).font(.caption).foregroundStyle(.secondary) }
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(q.options.indices, id: \.self) { i in
                            Button {
                                model.submit(q.options[i])
                            } label: {
                                HStack {
                                    Text("\(i+1)").font(mono).foregroundStyle(card.tint)
                                    Text(q.options[i]).lineLimit(2)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.caption)
                                }.padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(.white.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
                            }.buttonStyle(.plain).disabled(!model.writable)
                        }
                    }
                }
            } else {
                Text(
                    card.note.isEmpty
                        ? (card.activity.isEmpty ? "Waiting for activity…" : card.activity) : card.note
                )
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.8)).lineLimit(2).help(card.note)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .topLeading)
                if card.total > 0 {
                    GeometryReader { proxy in
                        Capsule().fill(.white.opacity(0.18)).overlay(alignment: .leading) {
                            Capsule().fill(
                                LinearGradient(
                                    colors: [.purple, card.tint], startPoint: .leading, endPoint: .trailing)
                            )
                            .frame(width: proxy.size.width * CGFloat(card.count) / CGFloat(card.total))
                        }
                    }.frame(height: 4).accessibilityLabel("\(card.count) of \(card.total) steps")
                } else {
                    Divider()
                }
                HStack {
                    Text(card.total > 0 ? "\(card.count) of \(card.total) steps" : card.activity).lineLimit(1)
                    Spacer()
                    if card.agents > 0 { Text("\(card.agents) agents") }
                    Text("\(card.files.count) files")
                    Pulse(card: card)
                    Text("\(card.operations) ops").foregroundStyle(card.tint)
                }.font(mono)
            }
            Spacer(minLength: 0)
            if card.end == nil && card.menu == nil {
                HStack {
                    TextField(model.question == nil ? "Message this chat…" : "Custom answer…", text: $model.draft)
                        .focused($typing).textFieldStyle(.plain).onSubmit { model.submit() }
                        .padding(.horizontal, 12).frame(height: 34).background(.black.opacity(0.28), in: Capsule())
                        .overlay(Capsule().stroke(.white.opacity(0.23), lineWidth: 0.6))
                        .disabled(!model.writable)
                    action(model.question == nil ? "Send" : "Answer", card.tint) { model.submit() }
                        .disabled(
                            !model.writable || model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    action(model.armed ? "Confirm stop" : "■  Stop", .pink) { model.stop() }.disabled(
                        !model.writable)
                }
            }
            Text(status(card)).foregroundStyle(.white.opacity(0.7)).font(.system(size: 11))
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.horizontal, 21).padding(.top, 7).padding(.bottom, 14)
    }

    private func status(_ card: Card) -> String {
        if !model.feedback.isEmpty { return model.feedback }
        if model.demo { return "Preview  ·  Actions are simulated" }
        if card.end != nil {
            return model.question == nil ? "Move away to dismiss" : "Turn ended  ·  Answer in Codex"
        }
        if !model.connected { return "Read-only  ·  No control connection for this turn. Retrying…" }
        return card.menu == nil ? "Connected  ·  Esc to close" : "Check the plan in tmux before choosing"
    }

    private func action(_ label: String, _ color: Color, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(label).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 11).frame(height: 33)
                .foregroundStyle(color).background(color.opacity(0.18), in: Capsule()).overlay(
                    Capsule().stroke(color.opacity(0.32), lineWidth: 0.6))
        }.buttonStyle(.plain)
    }
}
