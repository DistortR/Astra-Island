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

struct CodexMark: View {
    let operations: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var started = Date()
    @State private var tilt = 0.0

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
    static func degrees(at time: Double) -> Double {
        let t = min(1, max(0, (time.truncatingRemainder(dividingBy: 9) - 0.7) / 1.7))
        return 360 * (t < 0.5 ? 4 * t * t * t : 1 - 4 * pow(1 - t, 3))
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduce)) { context in
            let t = reduce ? 0 : context.date.timeIntervalSince(started)
            let phase = min(2.4, t.truncatingRemainder(dividingBy: 4.5))
            LinearGradient(
                stops: [
                    .init(color: Color(red: 0.70, green: 0.57, blue: 1), location: 0),
                    .init(color: Color(red: 0.44, green: 0.90, blue: 1), location: 0.68),
                    .init(color: .white, location: 1),
                ], startPoint: .bottomLeading, endPoint: .topTrailing
            )
            .mask(Image(nsImage: Self.icon).resizable().scaledToFit())
            .frame(width: 26, height: 26)
            .scaleEffect(0.945 + 0.055 * cos(phase * .pi / 1.2))
            .rotationEffect(.degrees(Self.degrees(at: t) + tilt))
        }
        .onChange(of: operations) { old, new in
            guard new > old, !reduce else { return }
            withAnimation(.easeOut(duration: 0.155)) { tilt = -12 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.155) {
                withAnimation(.spring(duration: 0.395, bounce: 0.3)) { tilt = 0 }
            }
        }
        .accessibilityLabel("Codex working")
    }
}

private struct Mark: View {
    let card: Card
    var body: some View {
        if card.questions.isEmpty && card.end == nil {
            CodexMark(operations: card.operations)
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
