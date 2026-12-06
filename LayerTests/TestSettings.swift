import Foundation
import Testing
@testable import Layer

@MainActor
func withOwnSettings<T>(test: String = #function, file: String = #fileID, _ body: (UserDefaults) throws -> T) rethrows -> T {
    let suite = "LayerTests.\(file).\(test)".replacingOccurrences(of: "/", with: ".")
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    return try body(defaults)
}

@Suite("The app's own settings")
@MainActor
struct AppSettingsTests {
    private static let keys = [
        "fingerDraws", "fingerDrawsChosen", "convertsAutomatically", "untitledFileName",
        "defaultModelChoice", "assetLibrary.recents", "spotlightIndexedScreens", "squeezesToTalk",
    ]

    @Test func theTestsKeepSettingsApartFromTheApps() {
        #expect(AppSettings.isRunningUnitTests)
        #expect(AppSettings.defaults !== UserDefaults.standard)
        #expect(AppModel(document: LayerDocument()).settings === AppSettings.defaults)
        #expect(!(DesignIndexer.spotlight is SystemSpotlight))
        #expect(APIKeyStore.service != "kahshin.Layer.model-provider")
    }

    @Test func aDesignsSettingsAreKeptWhereItIsTold() throws {
        let before = Self.keys.map { UserDefaults.standard.object(forKey: $0) as? NSObject }
        try withOwnSettings { settings in
            let model = AppModel(document: LayerDocument(), settings: settings)
            #expect(model.fingerDraws && model.convertsAutomatically)
            model.pencilTouched(at: .zero)
            #expect(!model.fingerDraws)
            #expect(settings.object(forKey: "fingerDraws") as? Bool == false)
            model.convertsAutomatically = false
            model.addAsset(try #require(AssetLibrary.all.first))
            #expect(settings.string(forKey: AssetLibrary.recentsKey)?.isEmpty == false)

            let next = AppModel(document: LayerDocument(), settings: settings)
            #expect(!next.fingerDraws && !next.convertsAutomatically)
        }
        #expect(Self.keys.map { UserDefaults.standard.object(forKey: $0) as? NSObject } == before)
    }
}
