import CoreGraphics

extension Catalogue {
    static let divider = ComponentSpec(
        name: "Divider", symbol: "minus", promptName: "divider",
        writtenNames: ["divider", "separator", "line", "rule"],
        size: .fixed(CGSize(width: 333, height: 1)),
        minimumSize: CGSize(width: 32, height: 1),
        hasFixedHeight: true,
        natural: .widthOffered(ideal: 1, height: 1),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [],
        a2ui: A2UIMapping(component: "Divider")
    )
}
