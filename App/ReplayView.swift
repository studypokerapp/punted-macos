import PuntedCore
import PuntedStore
import SwiftUI

struct ReplayView: View {
    @Environment(AppModel.self) private var model
    let detail: HandDetail
    private let replay: Replay

    @State private var step: Int
    @State private var playing = false
    @State private var notes: String
    @State private var newTag = ""
    @AppStorage("inBB") private var inBB = true
    @FocusState private var focused: Bool

    init(detail: HandDetail) {
        self.detail = detail
        replay = Replay(detail.hand)
        #if DEBUG
        let start = ProcessInfo.processInfo.environment["PUNTED_STEP"].flatMap(Int.init) ?? 0
        #else
        let start = 0
        #endif
        _step = State(initialValue: min(start, replay.count - 1))
        _notes = State(initialValue: detail.notes)
    }

    private var amounts: Amounts { Amounts(detail.hand, inBB: inBB) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack {
                    Text("\(detail.hand.gameType.label) · \(detail.hand.gameLabel)").font(.headline)
                    Text(detail.shared ? "Shared with you" : detail.hand.dateTime).foregroundStyle(Theme.muted)
                    Spacer()
                    Button { model.setStar(detail.row, !detail.starred) } label: {
                        Image(systemName: detail.starred ? "star.fill" : "star").foregroundStyle(Theme.accent)
                    }
                    ShareMenu(detail: detail, step: step, replay: replay, amounts: amounts)
                }
                PokerTableView(replay: replay, step: step, amounts: amounts)
                controls
            }
            .padding(12)
            Divider()
            side.frame(width: 290)
        }
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.rightArrow) { go(step + 1); return .handled }
        .onKeyPress(.leftArrow) { go(step - 1); return .handled }
        .onKeyPress(.upArrow) { model.step(-1); return .handled }
        .onKeyPress(.downArrow) { model.step(1); return .handled }
        .onKeyPress(.space) { playing.toggle(); return .handled }
        .task(id: playing) {
            while playing && step < replay.count - 1 {
                try? await Task.sleep(for: .seconds(1.1))
                if Task.isCancelled { return }
                go(step + 1)
            }
            playing = false
        }
        .onDisappear(perform: saveNotes)
    }

    private func go(_ to: Int) { step = max(0, min(replay.count - 1, to)) }

    private func saveNotes() {
        if notes != detail.notes { model.attempt { try $0.setNotes(detail.row, notes) } }
    }

    private var controls: some View {
        HStack {
            Button("Start", systemImage: "backward.end.fill") { go(0) }
            Button("Back", systemImage: "backward.fill") { go(step - 1) }
            Button(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill") { playing.toggle() }
                .buttonStyle(.borderedProminent)
            Button("Next", systemImage: "forward.fill") { go(step + 1) }
            Spacer()
            Text("Step \(step + 1) / \(replay.count)").monospacedDigit().foregroundStyle(Theme.muted)
            Toggle("BB", isOn: $inBB).toggleStyle(.switch)
        }
    }

    private var side: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(replay.steps.enumerated()), id: \.offset) { i, item in
                            Button { go(i) } label: {
                                Text(replay.describe(item, amounts))
                                    .font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(i == step ? Theme.raised : .clear, in: RoundedRectangle(cornerRadius: 5))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).id(i)
                        }
                    }
                }
                .onChange(of: step) { _, new in proxy.scrollTo(new) }
            }
            Divider()
            HStack {
                ForEach(detail.tags, id: \.self) { tag in
                    Button("\(tag) ✕") { model.attempt { try $0.removeTag(detail.row, tag) }; model.refreshOpen() }
                        .buttonStyle(.bordered).controlSize(.small)
                }
            }
            TextField("Add tag, then Return", text: $newTag).onSubmit {
                model.attempt { try $0.addTag(detail.row, newTag) }
                newTag = ""
                model.refreshOpen()
            }
            Text("Notes").font(.caption).foregroundStyle(Theme.muted)
            TextEditor(text: $notes).frame(height: 80).scrollContentBackground(.hidden)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6))
                .onChange(of: notes) { _, new in model.attempt { try $0.setNotes(detail.row, new) } }
        }
        .padding(10)
    }
}
