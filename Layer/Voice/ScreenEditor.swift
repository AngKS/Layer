import Foundation
import Observation

@MainActor
@Observable
final class ScreenEditor {
    enum Line: Equatable {
        case working(String)
        case reply(String)
        case problem(String)
    }

    static let noStepYet = "Thinking…"

    private struct Sent {
        weak var call: VoiceCall?
        var number: Int
    }

    struct Draft: Equatable {
        var text: String
        private var sending: String?

        init(text: String = "") {
            self.text = text
        }

        var isSending: Bool { sending != nil }

        var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var isEmpty: Bool { text.isEmpty && sending == nil }

        mutating func takeForSending() -> String? {
            let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let typed = text
            text = ""
            guard !words.isEmpty else { return nil }
            sending = typed
            return words
        }

        mutating func sendEnded(_ wasSent: Bool) {
            guard let typed = sending else { return }
            sending = nil
            if !wasSent, isBlank { text = typed }
        }
    }

    @ObservationIgnored private weak var model: AppModel?
    private var sending: Set<TreeScreen.ID> = []
    private var sent: [TreeScreen.ID: Sent] = [:]
    private var drafts: [TreeScreen.ID: Draft] = [:]

    init(model: AppModel) {
        self.model = model
    }

    func draft(for screen: TreeScreen.ID) -> Draft {
        drafts[screen] ?? Draft()
    }

    func setDraft(_ text: String, for screen: TreeScreen.ID) {
        guard draft(for: screen).text != text else { return }
        changeDraft(for: screen) { $0.text = text }
    }

    func sendDraft(for screen: TreeScreen.ID) -> Task<Bool, Never>? {
        var taken: String?
        changeDraft(for: screen) { taken = $0.takeForSending() }
        guard let words = taken else { return nil }
        return Task {
            let wasSent = await send(words, to: screen)
            changeDraft(for: screen) { $0.sendEnded(wasSent) }
            return wasSent
        }
    }

    private func changeDraft(for screen: TreeScreen.ID, _ change: (inout Draft) -> Void) {
        var draft = draft(for: screen)
        change(&draft)
        drafts[screen] = draft.isEmpty ? nil : draft
    }

    func send(_ text: String, to screen: TreeScreen.ID) async -> Bool {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let model, !model.isClosed, model.store.treeScreen(screen) != nil,
              !isBusy(for: screen), whyUnavailable() == nil else { return false }
        sending.insert(screen)
        sent[screen] = nil
        defer { sending.remove(screen) }
        let pencil = model.pencilVoice
        let submitted = await Task { () -> (number: Int, call: VoiceCall?)? in
            guard let number = await pencil.submit(words, about: .screenEdit(screen)) else { return nil }
            return (number, pencil.call)
        }.value
        guard let submitted else { return false }
        sent[screen] = Sent(call: submitted.call, number: submitted.number)
        return true
    }

    func progress(for screen: TreeScreen.ID) -> VoiceCall.Progress {
        if sending.contains(screen) { return .working(nil) }
        guard let change = sent[screen], let call = change.call, call.phase != .ended,
              call === model?.pencilVoice.call else { return .over }
        return call.progress(of: change.number)
    }

    func isBusy(for screen: TreeScreen.ID) -> Bool {
        if case .working = progress(for: screen) { return true }
        return false
    }

    func line(for screen: TreeScreen.ID) -> Line? {
        switch progress(for: screen) {
        case .working(let step): .working(step ?? Self.noStepYet)
        case .done(let text), .said(let text): .reply(text)
        case .problem(let text): .problem(text)
        case .over: nil
        }
    }

    func whyUnavailable() -> String? {
        guard let model, case .unavailable(let reason) = model.pencilVoice.readiness() else { return nil }
        return reason
    }
}
