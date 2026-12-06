import SwiftUI

struct ScreenEditField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    let screen: TreeScreen.ID

    @State private var isTyping = false
    @FocusState private var isFocused: Bool
    @GestureState private var isHeld = false
    @State private var holdIsOpen = false
    @State private var whyUnavailable: String?
    @State private var middle = CGPoint.zero

    static let narrowest: CGFloat = 96

    static let label = "Describe a change"
    static let placeholder = "Describe a change…"

    var body: some View {
        let shown = shown
        Group {
            if isTyping {
                typing
            } else if case .unavailable(let reason) = shown {
                Self.text(reason, style: .secondary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.label)
                    .accessibilityValue(reason)
            } else {
                line(shown)
            }
        }
        .frame(minWidth: Self.narrowest, maxWidth: model.isCompactWidth ? 150 : 240)
        .frame(height: 44)
        .background {
            Capsule()
                .fill(Color(uiColor: .secondarySystemBackground))
                .padding(.vertical, 4)
        }
        .onGeometryChange(for: CGPoint.self) { proxy in
            let frame = proxy.frame(in: .global)
            return CGPoint(x: frame.midX, y: frame.midY)
        } action: { middle = $0 }
        .gesture(TapGesture().onEnded { startTyping() }, isEnabled: !isTyping && canType(shown))
        .gesture(hold, isEnabled: canHold(shown))
        .onChange(of: isHeld) { _, held in held ? beginHold() : endHold() }
        .disabled(shown.isUnavailable)
        .onAppear {
            whyUnavailable = model.screenEditor.whyUnavailable()
        }
        .onDisappear(perform: loseHold)
        .onReceive(NotificationCenter.default.publisher(for: ModelPreferences.changed)) { _ in askAgain() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { askAgain() } }
    }

    private func askAgain() {
        whyUnavailable = model.screenEditor.whyUnavailable()
        if whyUnavailable != nil { isTyping = false }
    }

    private enum Shown: Equatable {
        case idle
        case draft(String)
        case working(String)
        case reply(String)
        case problem(String)
        case unavailable(String)

        var isUnavailable: Bool {
            if case .unavailable = self { return true }
            return false
        }

        var isWorking: Bool {
            if case .working = self { return true }
            return false
        }
    }

    private var shown: Shown {
        let editor = model.screenEditor
        let draft = editor.draft(for: screen)
        let line = editor.line(for: screen) ?? (draft.isSending ? .working(ScreenEditor.noStepYet) : nil)
        if case .working(let step)? = line { return .working(step) }
        if let whyUnavailable { return .unavailable(whyUnavailable) }
        if !draft.isBlank { return .draft(draft.text) }
        switch line {
        case .reply(let text): return .reply(text)
        case .problem(let text): return .problem(text)
        case .working, nil: return .idle
        }
    }

    private func line(_ shown: Shown) -> some View {
        let typable = canType(shown)
        let text: String
        let style: Style
        switch shown {
        case .idle: (text, style) = (Self.placeholder, .placeholder)
        case .draft(let words): (text, style) = (words, .typed)
        case .working(let words), .reply(let words): (text, style) = (words, .primary)
        case .problem(let words), .unavailable(let words): (text, style) = (words, .secondary)
        }
        return Self.text(text, style: style)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.label)
            .accessibilityValue(shown == .idle ? "" : text)
            .accessibilityAddTraits(typable ? .isButton : [])
            .accessibilityAction { if typable { startTyping() } }
            .accessibilityActions {
                if canHold(shown) || model.pencilVoice.isListening {
                    Button("Speak a change", action: speakForVoiceOver)
                }
            }
    }

    private enum Style {
        case primary, secondary, placeholder
        case typed
    }

    private static func text(_ text: String, style: Style) -> some View {
        Text(text)
            .font(.system(size: 15))
            .foregroundStyle(style == .secondary ? Color.secondary : style == .placeholder ? Color(uiColor: .placeholderText) : Color.primary)
            .lineLimit(style == .placeholder || style == .typed ? 1 : 2)
            .truncationMode(.tail)
            .minimumScaleFactor(style == .placeholder ? 0.7 : style == .typed ? 1 : 0.8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .contentShape(.rect)
    }

    private var typed: Binding<String> {
        let editor = model.screenEditor
        let screen = screen
        return Binding(get: { editor.draft(for: screen).text }, set: { editor.setDraft($0, for: screen) })
    }

    private var typing: some View {
        let draft = model.screenEditor.draft(for: screen)
        return HStack(spacing: 0) {
            TextField("", text: typed)
                .font(.system(size: 15))
                .textFieldStyle(.plain)
                .submitLabel(.send)
                .focused($isFocused)
                .onSubmit(send)
                .padding(.leading, 10)
                .accessibilityLabel(Self.label)
                .task {
                    try? await Task.sleep(for: .milliseconds(50))
                    isFocused = true
                }
                .onChange(of: isFocused) { _, focused in if !focused { isTyping = false } }
            if !draft.isBlank {
                ToolButton(symbol: "arrow.up.circle.fill", label: "Send change", action: send)
            }
        }
        .background(alignment: .leading) {
            if draft.text.isEmpty {
                Self.text(Self.placeholder, style: .placeholder)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private func canType(_ shown: Shown) -> Bool {
        !shown.isWorking && !shown.isUnavailable
    }

    private func startTyping() {
        model.pencilVoice.prepare()
        isTyping = true
    }

    private func send() {
        let editor = model.screenEditor
        let sending = editor.sendDraft(for: screen)
        isFocused = false
        isTyping = false
        guard let sending else { return }
        Task {
            if await !sending.value { whyUnavailable = editor.whyUnavailable() }
        }
    }

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: PencilVoice.holdThreshold / .seconds(1))
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($isHeld) { value, isHeld, _ in
                if case .second(true, _) = value { isHeld = true }
            }
    }

    private func canHold(_ shown: Shown) -> Bool {
        !isTyping && !shown.isWorking && !shown.isUnavailable
    }

    private func beginHold() {
        model.pencilVoice.holdBegan(about: screen, at: middle)
        holdIsOpen = true
    }

    private func endHold() {
        guard holdIsOpen else { return }
        holdIsOpen = false
        model.pencilVoice.holdEnded()
    }

    private func loseHold() {
        guard holdIsOpen else { return }
        holdIsOpen = false
        model.pencilVoice.holdLost()
    }

    private func speakForVoiceOver() {
        if model.pencilVoice.isListening {
            holdIsOpen = false
            model.pencilVoice.holdEnded()
        } else if canHold(shown) {
            beginHold()
        }
    }
}
