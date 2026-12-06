import Observation
import os
import UIKit

@MainActor @Observable
final class OpenDesigns {
    static let shared = OpenDesigns()

    @ObservationIgnored private var models: [Weak] = []
    @ObservationIgnored private var renamed: [String: String] = [:]

    private struct Weak {
        weak var model: AppModel?
    }

    private init() {}

    func opened(_ model: AppModel) {
        models.removeAll { $0.model == nil || $0.model === model }
        models.append(Weak(model: model))
        if let id = model.designID { renamed[id] = nil }
    }

    func designMoved(from old: String, to new: String) {
        guard old != new else { return }
        renamed[old] = new
        renamed[new] = nil
    }

    func activated(_ model: AppModel) {
        opened(model)
    }

    func closed(_ model: AppModel) {
        models.removeAll { $0.model == nil || $0.model === model }
    }

    var current: AppModel? {
        models.last(where: { $0.model?.designID != nil })?.model ?? models.last?.model
    }

    func model(forDesign id: String) -> AppModel? {
        let id = currentID(for: id)
        return models.last(where: { $0.model?.designID == id })?.model
    }

    var all: [AppModel] { models.compactMap(\.model) }

    func currentID(for id: String) -> String {
        var id = id
        var seen: Set<String> = [id]
        while !models.contains(where: { $0.model?.designID == id }), let next = renamed[id] {
            if Self.somethingIsAt(id) {
                renamed[id] = nil
                break
            }
            guard seen.insert(next).inserted else { break }
            id = next
        }
        return id
    }

    private static func somethingIsAt(_ id: String) -> Bool {
        guard let url = DesignLibrary.url(for: id) else { return false }
        let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: placeholder.path)
    }

    func prepareToPutAway(_ controller: UIViewController, keeping id: String?) async {
        let target = id.map(currentID(for:))
        for model in all where model.designID != target && model.isShown(in: controller.view) {
            await model.prepareToClose()
        }
    }

    func open(design id: String) async throws -> AppModel {
        if let model = model(forDesign: id) { return model }
        guard let url = DesignLibrary.url(for: currentID(for: id)) else { throw LayerIntentError.designNotFound }
        guard FileManager.default.fileExists(atPath: url.path) else { throw LayerIntentError.designNotFound }
        for _ in 0..<3 {
            try await DocumentBrowser.open(url) { [weak self] presented in
                await self?.prepareToPutAway(presented, keeping: id)
            }
            for _ in 0..<30 {
                if let model = model(forDesign: id) { return model }
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        throw LayerIntentError.couldNotOpen
    }

    func makeNew(named title: String?) async throws -> AppModel {
        let name = title.map(DesignFileName.fileName(for:)).flatMap { $0.isEmpty ? nil : $0 } ?? DesignFileName.untitled
        let url = try await Task.detached(priority: .userInitiated) { () throws -> URL in
            let roots = DesignLibrary.roots
            let folder = roots.cloud ?? roots.local
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let destination = DesignFileName.unused(name, extension: "layer", in: folder) {
                FileManager.default.fileExists(atPath: $0.path)
            }
            var file = DesignFile()
            file.content.title = title
            file.content.settings.model = ModelPreferences.defaultChoice
            let wrapper = try file.wrapper()
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: destination, options: .forReplacing, error: &coordinationError) { target in
                do { try wrapper.write(to: target, options: .atomic, originalContentsURL: nil) } catch { writeError = error }
            }
            if let error = coordinationError ?? writeError { throw error }
            return destination
        }.value
        let id = DesignLibrary.id(for: url)
        renamed[id] = nil
        return try await open(design: id)
    }
}

@MainActor
final class OneAtATime {
    let limit: Duration
    private var isRunning = false
    private var waiting: [(id: Int, continuation: CheckedContinuation<Void, any Error>)] = []
    private var lastWaiter = 0

    init(limit: Duration) {
        self.limit = limit
    }

    var queued: Int { waiting.count }

    func run<T: Sendable>(_ work: @escaping @MainActor @Sendable () async throws -> T) async throws -> T {
        try await waitForTurn()
        defer { passTurnOn() }
        try Task.checkCancellation()
        return try await withinLimit(work)
    }

    private func waitForTurn() async throws {
        guard isRunning else {
            isRunning = true
            return
        }
        lastWaiter += 1
        let id = lastWaiter
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                waiting.append((id, continuation))
            }
        } onCancel: {
            Task { @MainActor in self.leave(id) }
        }
    }

    private func leave(_ id: Int) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func passTurnOn() {
        if waiting.isEmpty {
            isRunning = false
        } else {
            waiting.removeFirst().continuation.resume()
        }
    }

    private func withinLimit<T: Sendable>(_ work: @escaping @MainActor @Sendable () async throws -> T) async throws -> T {
        let limit = limit
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            let first = FirstToFinish()
            let job = Task { @MainActor in
                do {
                    let value = try await work()
                    if first.claim() { continuation.resume(returning: value) }
                } catch {
                    if first.claim() { continuation.resume(throwing: error) }
                }
            }
            Task {
                try? await Task.sleep(for: limit)
                guard first.claim() else { return }
                job.cancel()
                continuation.resume(throwing: LayerIntentError.couldNotOpen)
            }
        }
    }
}

final class OneAnswer: Sendable {
    private let state = OSAllocatedUnfairLock<(answer: Bool?, waiting: CheckedContinuation<Bool, Never>?)>(initialState: (nil, nil))

    var isGiven: Bool { state.withLock { $0.answer != nil } }

    func wait(with continuation: CheckedContinuation<Bool, Never>) {
        let given = state.withLock { state -> Bool? in
            if state.answer == nil { state.waiting = continuation }
            return state.answer
        }
        if let given { continuation.resume(returning: given) }
    }

    func give(_ answer: Bool) {
        let waiting = state.withLock { state -> CheckedContinuation<Bool, Never>? in
            guard state.answer == nil else { return nil }
            state.answer = answer
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: answer)
    }
}

final class FirstToFinish: Sendable {
    private let finished = OSAllocatedUnfairLock(initialState: false)

    func claim() -> Bool {
        finished.withLock { finished in
            defer { finished = true }
            return !finished
        }
    }
}

@MainActor
enum DocumentBrowser {
    private static let turns = OneAtATime(limit: .seconds(8))

    static func open(_ url: URL, preparing prepare: @escaping @MainActor @Sendable (UIViewController) async -> Void = { _ in }) async throws {
        for _ in 0..<30 {
            if let browser = find(), let delegate = browser.delegate,
               delegate.responds(to: #selector(UIDocumentBrowserViewControllerDelegate.documentBrowser(_:didPickDocumentsAt:))) {
                try await turns.run {
                    try await pick(url, in: browser, preparing: prepare) { url in
                        delegate.documentBrowser?(browser, didPickDocumentsAt: [url])
                    }
                }
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw LayerIntentError.couldNotOpen
    }

    static func pick(
        _ url: URL, in browser: UIViewController, limit: Duration? = .seconds(2),
        dismissing dismiss: (UIViewController, @escaping @Sendable () -> Void) -> Void = { controller, done in controller.dismiss(animated: false) { done() } },
        preparing prepare: (UIViewController) async -> Void, picking: (URL) -> Void
    ) async throws {
        if let presented = browser.presentedViewController {
            await prepare(presented)
            try Task.checkCancellation()
            var looksLeft = limit.map(looks(in:))
            while presented.isBeingPresented, looksLeft.map({ $0 > 0 }) ?? true {
                looksLeft? -= 1
                try await Task.sleep(for: look)
            }
            if browser.presentedViewController === presented, !presented.isBeingDismissed {
                guard !presented.isBeingPresented else { throw LayerIntentError.couldNotOpen }
                let isPutAway = await finishes(within: limit) { done in dismiss(presented, done) }
                try Task.checkCancellation()
                guard isPutAway else { throw LayerIntentError.couldNotOpen }
            }
        }
        try Task.checkCancellation()
        picking(url)
    }

    private static let look: Duration = .milliseconds(20)

    private static func looks(in limit: Duration) -> Int {
        max(1, Int((limit / look).rounded(.up)))
    }

    private static func finishes(within limit: Duration?, _ start: (@escaping @Sendable () -> Void) -> Void) async -> Bool {
        let answer = OneAnswer()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer.wait(with: continuation)
                start { answer.give(true) }
                guard let limit else { return }
                Task {
                    for _ in 0..<looks(in: limit) {
                        try? await Task.sleep(for: look)
                        if answer.isGiven { return }
                    }
                    answer.give(false)
                }
            }
        } onCancel: {
            answer.give(false)
        }
    }

    static func all() -> [UIDocumentBrowserViewController] {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .compactMap { search($0.rootViewController) }
    }

    private static func find() -> UIDocumentBrowserViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .sorted { rank($0.activationState) < rank($1.activationState) }
        for scene in scenes {
            for window in scene.windows {
                if let browser = search(window.rootViewController) { return browser }
            }
        }
        return nil
    }

    private static func rank(_ state: UIScene.ActivationState) -> Int {
        switch state {
        case .foregroundActive: 0
        case .foregroundInactive: 1
        case .background: 2
        default: 3
        }
    }

    private static func search(_ controller: UIViewController?) -> UIDocumentBrowserViewController? {
        guard let controller else { return nil }
        if let browser = controller as? UIDocumentBrowserViewController { return browser }
        for child in controller.children {
            if let browser = search(child) { return browser }
        }
        return search(controller.presentedViewController)
    }
}
