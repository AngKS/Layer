import SwiftUI
import UIKit

@MainActor
enum SettingsButton {
    static let identifier = "layer.settings"

    static func install() async {
        for _ in 0..<50 {
            let browsers = DocumentBrowser.all()
            if !browsers.isEmpty {
                browsers.forEach(add(to:))
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    private static func add(to browser: UIDocumentBrowserViewController) {
        if browser.additionalTrailingNavigationBarButtonItems.contains(where: { $0.accessibilityIdentifier == identifier }) { return }
        let button = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"),
            primaryAction: UIAction { [weak browser] _ in
                if let browser { present(from: browser) }
            }
        )
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = "Settings"
        browser.additionalTrailingNavigationBarButtonItems.append(button)
    }

    private static func present(from browser: UIDocumentBrowserViewController) {
        let presenter = browser.presentedViewController ?? browser
        weak var shown: UIViewController?
        let host = UIHostingController(rootView: ModelSettingsView(onDone: { shown?.dismiss(animated: true) }))
        shown = host
        host.modalPresentationStyle = .pageSheet
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        presenter.present(host, animated: true)
    }
}
