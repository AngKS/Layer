import PencilKit
import SwiftUI

struct InkPicture: View {
    let ink: Data?
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        if let ink, let drawing = try? PKDrawing(data: ink), !drawing.strokes.isEmpty {
            Image(uiImage: drawing.image(from: drawing.bounds, scale: displayScale))
                .resizable()
                .accessibilityHidden(true)
        }
    }
}
