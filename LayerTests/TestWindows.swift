import Testing
import UIKit

@MainActor
@Suite("In a window of their own")
enum HostedWindowSuites {}

@MainActor
func testWindow(frame: CGRect) async throws -> UIWindow {
    for _ in 0..<600 {
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let window = UIWindow(windowScene: scene)
            window.frame = frame
            return window
        }
        try await Task.sleep(for: .milliseconds(50))
    }
    throw NoScene()
}

private struct NoScene: Error {}

@MainActor
func quietTextField(frame: CGRect) -> UITextField {
    let field = UITextField(frame: frame)
    quiet(field)
    return field
}

@MainActor
func quiet(_ field: UITextField) {
    field.inputView = UIView()
    field.inputAssistantItem.leadingBarButtonGroups = []
    field.inputAssistantItem.trailingBarButtonGroups = []
}

@MainActor
func quietTextView(frame: CGRect) -> UITextView {
    let view = UITextView(frame: frame)
    view.inputView = UIView()
    view.inputAssistantItem.leadingBarButtonGroups = []
    view.inputAssistantItem.trailingBarButtonGroups = []
    return view
}
