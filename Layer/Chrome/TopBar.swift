import ImagePlayground
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ToolbarPill<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 4) { content }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .glassEffect(.regular, in: .capsule)
    }
}

struct ToolIcon: View {
    let symbol: String
    var isActive = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .regular))
            .foregroundStyle(.primary)
            .frame(width: 52, height: 44)
            .background(isActive ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .capsule)
            .contentShape(.capsule)
            .contentShape(.hoverEffect, .capsule)
            .hoverEffect(.highlight)
    }
}

struct ToolButton: View {
    let symbol: String
    let label: String
    var isActive = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolIcon(symbol: symbol, isActive: isActive)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

struct TopBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                TitleBar()
                    .frame(maxWidth: .infinity, alignment: .leading)
                ToolsBar()
                ActionsBar()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .onAppear { model.isCompactWidth = false }
            HStack(spacing: 8) {
                TitleBar(isCutToFit: true)
                Spacer(minLength: 0)
                ActionsBar(holdsTools: true)
            }
            .onAppear { model.isCompactWidth = true }
        }
        .containerCornerOffset(.leading, sizeToFit: true)
    }
}

private struct TitleBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var isCutToFit = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    if await model.prepareToClose() { dismiss() }
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(.circle)
                    .contentShape(.hoverEffect, .circle)
                    .hoverEffect(.highlight)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular, in: .circle)
            .accessibilityLabel("Designs")
            ToolbarPill { title }
        }
    }

    private var title: some View {
        @Bindable var model = model
        return Group {
            Button {
                model.openBoardMenu()
            } label: {
                HStack(spacing: 6) {
                    Text(model.boardName)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .frame(maxWidth: 220, alignment: .leading)
                        .fixedSize(horizontal: !isCutToFit, vertical: false)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(model.isBoardMenuOpen ? 180 : 0))
                        .animation(.snappy(duration: 0.2), value: model.isBoardMenuOpen)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Board title")
            .accessibilityValue(model.boardName)
            .accessibilityHint("Board settings")
            .popover(isPresented: $model.isBoardMenuOpen, arrowEdge: .top) {
                BoardMenu(isSheet: model.isCompactSizeClass)
                    .environment(model)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }
}

private struct ToolsBar: View {
    @Environment(AppModel.self) private var model
    @State private var isLibraryOpen = false
    @State private var files = FilesPicker()
    @State private var isPickingPhoto = false
    @State private var report: A2UIImportReport?

    var body: some View {
        HStack(spacing: 10) {
            ToolbarPill {
                ToolButton(symbol: "square.3.layers.3d", label: "Layers", isActive: model.isLayersOpen) {
                    withAnimation(.smooth(duration: 0.3)) { model.isLayersOpen.toggle() }
                }
            }
            ToolbarPill {
                ToolButton(symbol: "pencil.tip.crop.circle", label: "Draw", isActive: model.tool == .draw) {
                    model.tool = model.tool == .draw ? .select : .draw
                }
                .disabled(model.isInVoiceCall)
                ToolButton(symbol: "arrow.up.left", label: "Select", isActive: model.tool == .select) {
                    model.tool = .select
                }
                ToolButton(symbol: "hand.raised", label: "Hand", isActive: model.tool == .hand) {
                    model.tool = .hand
                }
                ToolButton(symbol: "character.textbox", label: "Text") {
                    withAnimation(.smooth(duration: 0.3)) { model.addText() }
                }
                ToolButton(symbol: "note.text", label: "Sticky note") {
                    withAnimation(.smooth(duration: 0.3)) { model.addStickyNote() }
                }
                ToolButton(symbol: "square.on.circle", label: "Library", isActive: isLibraryOpen) {
                    isLibraryOpen = true
                }
                .popover(isPresented: $isLibraryOpen) {
                    LibraryPopover(isPresented: $isLibraryOpen)
                }
                Menu {
                    ImageSources(files: $files, isPickingPhoto: $isPickingPhoto)
                    A2UISources(files: $files, report: $report)
                } label: {
                    ToolIcon(symbol: "paperclip")
                }
                .accessibilityLabel("Add Image or A2UI")
            }
        }
        .buttonStyle(.plain)
        .modifier(ImageAttaching(files: $files, isPickingPhoto: $isPickingPhoto, report: $report))
        .a2uiImportSheet($report)
    }
}

private struct ToolsMenu: View {
    @Environment(AppModel.self) private var model
    @State private var isLibraryOpen = false
    @State private var files = FilesPicker()
    @State private var isPickingPhoto = false
    @State private var report: A2UIImportReport?

    var body: some View {
        @Bindable var model = model
        Menu {
            Toggle("Layers", systemImage: "square.3.layers.3d", isOn: $model.isLayersOpen)
            Toggle("Draw", systemImage: "pencil.tip.crop.circle", isOn: Binding(
                get: { model.tool == .draw },
                set: { model.tool = $0 ? .draw : .select }
            ))
            .disabled(model.isInVoiceCall)
            Toggle("Select", systemImage: "arrow.up.left", isOn: Binding(
                get: { model.tool == .select },
                set: { if $0 { model.tool = .select } }
            ))
            Toggle("Hand", systemImage: "hand.raised", isOn: Binding(
                get: { model.tool == .hand },
                set: { if $0 { model.tool = .hand } }
            ))
            Divider()
            Button("Text", systemImage: "character.textbox") {
                withAnimation(.smooth(duration: 0.3)) { model.addText() }
            }
            Button("Sticky Note", systemImage: "note.text") {
                withAnimation(.smooth(duration: 0.3)) { model.addStickyNote() }
            }
            Button("Library", systemImage: "square.on.circle") { isLibraryOpen = true }
            Menu("Add Image or A2UI", systemImage: "paperclip") {
                ImageSources(files: $files, isPickingPhoto: $isPickingPhoto)
                A2UISources(files: $files, report: $report)
            }
        } label: {
            ToolIcon(symbol: "ellipsis")
        }
        .accessibilityLabel("Tools")
        .popover(isPresented: $isLibraryOpen) {
            LibraryPopover(isPresented: $isLibraryOpen)
        }
        .modifier(ImageAttaching(files: $files, isPickingPhoto: $isPickingPhoto, report: $report))
        .a2uiImportSheet($report)
    }
}

private struct LibraryPopover: View {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool

    var body: some View {
        AssetLibraryView { asset in
            isPresented = false
            withAnimation(.smooth(duration: 0.3)) { model.addAsset(asset) }
        } onDragStart: {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                isPresented = false
            }
        } onGenerate: { description in
            isPresented = false
            model.generateScreen(from: description)
        }
        .environment(model)
        .environment(model.images)
    }
}

private struct ImageSources: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @Binding var files: FilesPicker
    @Binding var isPickingPhoto: Bool

    var body: some View {
        if supportsImagePlayground {
            Button("Image Playground", systemImage: "apple.image.playground") {
                model.makeImageWithPlayground()
            }
        }
        Button("Photos", systemImage: "photo.on.rectangle") { isPickingPhoto = true }
        Button("Files", systemImage: "folder") { files.open(for: .image) }
    }
}

private struct A2UISources: View {
    @Environment(AppModel.self) private var model
    @Binding var files: FilesPicker
    @Binding var report: A2UIImportReport?

    var body: some View {
        Section("A2UI") {
            Button("Import A2UI…", systemImage: "square.and.arrow.down") { files.open(for: .a2ui) }
            PasteButton(payloadType: String.self) { strings in
                let data = Data(strings.joined(separator: "\n").utf8)
                Task { @MainActor in report = await model.importA2UI(data) }
            }
        }
    }
}

private struct FilesPicker {
    enum Pick {
        case image, a2ui
    }

    var isOpen = false
    var pick = Pick.image

    var contentTypes: [UTType] {
        switch pick {
        case .image: [.png, .jpeg, .heic]
        case .a2ui: [.json, .plainText]
        }
    }

    mutating func open(for pick: Pick) {
        self.pick = pick
        isOpen = true
    }
}

private struct ImageAttaching: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var files: FilesPicker
    @Binding var isPickingPhoto: Bool
    @Binding var report: A2UIImportReport?
    @State private var photo: PhotosPickerItem?
    @State private var hasFailed = false

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $files.isOpen, allowedContentTypes: files.contentTypes) { result in
                switch files.pick {
                case .image: attach(result)
                case .a2ui: importA2UI(result)
                }
            }
            .photosPicker(isPresented: $isPickingPhoto, selection: $photo, matching: .images, preferredItemEncoding: .compatible)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                photo = nil
                Task { await attach(item) }
            }
            .alert("Couldn't Add Image", isPresented: $hasFailed) {
                Button("OK", role: .cancel) {}
            }
    }

    private func attach(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let prepared = ImageImport.prepare(data) else {
            hasFailed = true
            return
        }
        withAnimation(.smooth(duration: 0.3)) { _ = model.addImage(prepared) }
    }

    private func importA2UI(_ result: Result<URL, any Error>) {
        guard case .success(let url) = result else { return }
        Task { report = await model.importA2UI(contentsOf: url) }
    }

    private func attach(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self), let prepared = ImageImport.prepare(data) else {
            hasFailed = true
            return
        }
        withAnimation(.smooth(duration: 0.3)) { _ = model.addImage(prepared) }
    }
}

private struct ActionsBar: View {
    @Environment(AppModel.self) private var model
    var holdsTools = false

    var body: some View {
        ToolbarPill {
            if holdsTools { ToolsMenu() }
            ShareMenu()
            CanvasModeToggle()
            if model.canvasMode == .flow || model.isPreviewing {
                ToolButton(symbol: "qrcode", label: "Share Flow") {
                    model.openFlowShare()
                }
            }
            ToolButton(symbol: model.isPreviewing ? "stop.fill" : "play.fill", label: model.isPreviewing ? "Stop preview" : "Preview",
                       isActive: model.isPreviewing) {
                if model.isPreviewing { model.stopPreview() } else { model.startPreview() }
            }
            if model.selection != nil || model.canvasMode == .flow {
                ToolButton(symbol: "paintbrush", label: "Format", isActive: model.isInspectorOpen) {
                    withAnimation(.smooth(duration: 0.3)) { model.isInspectorOpen.toggle() }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }
        }
        .animation(.smooth(duration: 0.25), value: model.selection != nil)
        .animation(.smooth(duration: 0.25), value: model.canvasMode)
    }
}

private struct CanvasModeToggle: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            modeButton("Design", mode: .design)
            modeButton("Flow", mode: .flow)
        }
        .padding(2)
        .background(.quaternary, in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Canvas mode")
    }

    private func modeButton(_ title: String, mode: AppModel.CanvasMode) -> some View {
        let isOn = model.canvasMode == mode
        return Button(title) {
            withAnimation(.smooth(duration: 0.25)) { model.setCanvasMode(mode) }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(isOn ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(isOn ? AnyShapeStyle(.background) : AnyShapeStyle(.clear), in: .capsule)
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
