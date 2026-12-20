import Observation
import SwiftUI

@Observable
@MainActor
final class SqueezeRouter {
    enum Taker: Equatable { case ruler, voice, palette, nobody }

    private(set) var taker: Taker?

    static let longestSqueeze: Duration = PencilVoice.maximumHold

    @ObservationIgnored var clock: () -> ContinuousClock.Instant = { .now }

    @ObservationIgnored private var lastActive: ContinuousClock.Instant?

    private(set) var formsUp = 0

    nonisolated static let formChrome = "form"

    @ObservationIgnored private weak var model: AppModel?

    init(model: AppModel) {
        self.model = model
    }

    var talks: Bool { model?.squeezesToTalk ?? false }

    var hearsSqueezes: Bool {
        guard let model else { return false }
        return Self.wantsHandler(
            drawIsOn: model.tool == .draw, talks: talks,
            rulerWantsSqueeze: model.scrubber.wantsSqueeze, squeezeUnderWay: taker != nil,
            palette: true
        )
    }

    var windowHandlerIsOn: Bool { hearsSqueezes && model?.panelIsASheet == false && formsUp == 0 }

    var sheetHandlerIsOn: Bool { hearsSqueezes && model?.panelIsASheet == true && formsUp == 0 }

    var formHandlerIsOn: Bool { hearsSqueezes && formsUp > 0 }

    var sheetOrigin: CGPoint { model?.chromeFrames[AppModel.panelSheetChrome]?.origin ?? .zero }

    var formOrigin: CGPoint { model?.chromeFrames[Self.formChrome]?.origin ?? .zero }

    func formCameUp() { formsUp += 1 }

    func formWent() { formsUp = max(0, formsUp - 1) }

    nonisolated static func windowPoint(_ point: CGPoint?, offsetBy origin: CGPoint) -> CGPoint? {
        point.map { CGPoint(x: $0.x + origin.x, y: $0.y + origin.y) }
    }

    nonisolated static func wantsHandler(
        drawIsOn: Bool, talks: Bool, rulerWantsSqueeze: Bool, squeezeUnderWay: Bool = false, palette: Bool = false
    ) -> Bool {
        if palette { return true }
        return !drawIsOn && (talks || rulerWantsSqueeze || squeezeUnderWay)
    }

    func began(at viewPoint: CGPoint?, azimuth: Angle?, roll: Angle?) {
        guard let model else { return }
        let now = clock()
        if taker != nil {
            if let lastActive, now - lastActive < Self.longestSqueeze {
                self.lastActive = now
                return
            }
            VoiceLog.log.info("pencil: a squeeze's end never came, so this one is new")
            failed()
        }
        lastActive = now
        let scrubber = model.scrubber
        let pencil = model.pencilVoice
        let rulerIsUp = scrubber.target != nil
        if pencil.ownsSqueeze, !rulerIsUp {
            taker = .voice
            pencil.squeezeBegan(at: viewPoint, azimuth: azimuth)
        } else {
            if !rulerIsUp, let hovered = scrubber.hovered, Self.isLeftBehind(hovered, at: viewPoint, in: model) {
                scrubber.hovered = nil
            }
            if pencil.squeezeIsOff() {
                taker = .nobody
            } else if scrubber.squeezeBegan(roll: roll) {
                taker = .ruler
            } else if talks, model.tool != .draw {
                taker = .voice
                pencil.squeezeBegan(at: viewPoint, azimuth: azimuth)
            } else {
                taker = .palette
                model.toggleSqueezePalette(at: viewPoint)
            }
        }
        VoiceLog.log.info("pencil: squeeze began at \(String(describing: viewPoint), privacy: .public), taken by \(String(describing: self.taker), privacy: .public)")
    }

    func ended() {
        if taker == .voice { model?.pencilVoice.squeezeEnded() }
        finish()
    }

    func failed() {
        if taker == .voice { model?.pencilVoice.squeezeFailed() }
        finish()
    }

    func drawTurnedOn() {
        finish()
        model?.scrubber.end()
    }

    private func finish() {
        lastActive = nil
        if taker != nil { taker = nil }
    }

    private static func isLeftBehind(_ hovered: Scrubber.Target, at viewPoint: CGPoint?, in model: AppModel) -> Bool {
        guard let viewPoint else { return true }
        switch hovered.owner {
        case .panel: return !model.isOverFormatPanel(viewPoint)
        case .form: return model.chromeFrames[formChrome]?.contains(viewPoint) != true
        case .zoom: return !model.isOverChrome(viewPoint)
        }
    }
}
