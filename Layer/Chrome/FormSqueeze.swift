import SwiftUI

extension View {
    func numberFieldsOfAForm(_ model: AppModel) -> some View {
        modifier(FormFields(model: model))
    }
}

private struct FormFields: ViewModifier {
    let model: AppModel

    func body(content: Content) -> some View {
        let scrubber = model.scrubber
        content
            .overlay { ScrubberOverlay(owner: .form) }
            .coordinateSpace(.named(Scrubber.space))
            .reportsFormOrigin(to: scrubber)
            .background { FormSqueeze(model: model) }
            .environment(scrubber)
            .environment(\.scrubberOwner, .form)
            .onDisappear {
                scrubber.end(.form)
                scrubber.forgetHovered(.form)
            }
    }
}

private struct FormSqueeze: View {
    let model: AppModel

    var body: some View {
        let router = model.squeezeRouter
        let isOn = router.formHandlerIsOn
        ZStack {
            WindowFrameReporter(name: SqueezeRouter.formChrome, model: model)
            Color.black.opacity(0.001)
                .modifier(Squeezable(router: router, isOn: isOn, offset: { router.formOrigin }))
        }
        .onAppear { router.formCameUp() }
        .onChange(of: isOn) { _, isOn in
            VoiceLog.log.info("pencil: a form's squeeze handler is \(isOn ? "on" : "off", privacy: .public)")
            if !isOn { router.failed() }
        }
        .onDisappear {
            if isOn { router.failed() }
            router.formWent()
        }
    }
}
