import CoreGraphics
import Foundation
import SwiftUI
import Testing
import UIKit
@testable import Layer

/// The canvas and the code agree (plan 2, Task 9; spec §3): every property of a kind, its name, and each style the
/// Format panel offers it are changed one at a time, and the change must show on the canvas exactly when it shows in
/// the code. Black-box: it reads what a person sees, the picture `ElementView` draws and the lines the three writers
/// write, whatever the recipe's insides.
@MainActor
@Suite struct RecipeAgreementTests {
    /// One input changed between two nodes.
    enum Input: Hashable, CustomStringConvertible {
        case property(PropertyKey)
        case name
        case tint, cornerRadius, alignment, fontSize, fontWeight, textColour

        var description: String {
            switch self {
            case .property(let key): "property \(key.rawValue)"
            case .name: "name"
            case .tint: "tint"
            case .cornerRadius: "corner radius"
            case .alignment: "alignment"
            case .fontSize: "font size"
            case .fontWeight: "font weight"
            case .textColour: "text colour"
            }
        }
    }

    enum Side: CustomStringConvertible {
        case canvas, code
        var description: String { self == .canvas ? "only the canvas" : "only the code" }
    }

    /// Today's differences (call 8), each with exactly the listed side changing. A pair not listed must change both or
    /// neither; a pair listed must still change its side alone, so the table can't go stale.
    static let differences: [ElementKind: [Input: Side]] = [
        // A text field's prompt is drawn in its font and colour; the code leaves it the system's placeholder.
        .textField: [.fontSize: .canvas, .fontWeight: .canvas, .textColour: .canvas],
        // A checkbox is written as the SF Symbol iOS uses, which has its own corners.
        .checkbox: [.cornerRadius: .canvas],
        // A picture is drawn from the design's images and written as the asset its name gives.
        .image: [.property(.imageID): .canvas, .name: .code],
        .avatar: [.property(.imageID): .canvas, .name: .code],
        // A toggle's label is its name, written for VoiceOver and hidden; the canvas draws only the switch.
        .toggle: [.name: .code],
        // A segmented control's picker's label is hidden, and written for VoiceOver.
        .segmentedControl: [.name: .code],
        // The stand-in slides freely: a step is written, not drawn.
        .slider: [.property(.step): .code],
        // The stand-in shows only its value: its range and step are written, not drawn.
        .stepper: [.property(.minimum): .code, .property(.maximum): .code, .property(.step): .code],
        // A menu shows only its choice, as SwiftUI's does: an option not chosen is written, not drawn.
        .pickerMenu: [.property(.options): .code],
    ]

    /// Kinds with nothing of their own to draw or write as a leaf.
    static let containersAndInk: Set<ElementKind> = [.drawing, .group, .card]

    /// The two values a property is changed between, by its type, among its kind's `properties`.
    /// - A list: its default, and that with its first word or title "Alpha".
    /// - An index: 0 and 1.
    /// - A number: what the base holds, else its default, and that plus its type's step (1 when nil), down instead for a
    ///   lower bound so the value it bounds stays inside; one with neither, none and its step. From what the base holds,
    ///   so a bound moves past the value it bounds rather than to it, and is seen.
    static func pair(for spec: PropertySpec, among properties: [PropertySpec],
                     holding held: PropertyValue? = nil) -> (PropertyValue?, PropertyValue?) {
        switch spec.type {
        case .text: return (.text("Alpha"), .text("Beta"))
        case .bool: return (.bool(true), .bool(false))
        case .fraction: return (.number(0.2), .number(0.8))
        case .symbol: return (.text("bolt"), .text("heart"))
        case .shape: return (.shape(.star), .shape(.ellipse))
        case .image: return (.image(RecipeShowcase.library().picture), nil)
        case .choice(let words): return (.text(words[0]), .text(words[1]))
        case .texts:
            guard case .texts(var words)? = spec.defaultValue, !words.isEmpty else { return (nil, .texts(["Alpha"])) }
            let first = PropertyValue.texts(words)
            words[0] = "Alpha"
            return (first, .texts(words))
        case .items:
            guard case .items(var items)? = spec.defaultValue, !items.isEmpty else {
                return (nil, .items([PropertyItem(title: "Alpha", symbol: "star")]))
            }
            let first = PropertyValue.items(items)
            items[0].title = "Alpha"
            return (first, .items(items))
        case .index:
            return (.number(0), .number(1))
        case .number(_, let step):
            let step = step ?? 1
            guard case .number(let amount)? = held ?? spec.defaultValue else { return (nil, .number(step)) }
            let isLower = properties.contains { $0.within?.lower == spec.key }
            return (.number(amount), .number(isLower ? amount - step : amount + step))
        }
    }

    /// Each input the kind offers, with how each of the two nodes is made from the base.
    static func inputs(of kind: ElementKind, base: LayerNode? = nil) -> [(Input, (inout LayerNode) -> Void, (inout LayerNode) -> Void)] {
        let spec = kind.spec
        var inputs: [(Input, (inout LayerNode) -> Void, (inout LayerNode) -> Void)] = []
        for property in spec.properties {
            let (one, other) = pair(for: property, among: spec.properties, holding: base?.content[property.key])
            inputs.append((.property(property.key), { $0.set(property.key, to: one) }, { $0.set(property.key, to: other) }))
        }
        inputs.append((.name, { $0.name = "Alpha" }, { $0.name = "Beta" }))
        if spec.traits.contains(.fill) {
            inputs.append((.tint, { $0.style.tint = RGBColor(hex: 0xFF3B30) }, { $0.style.tint = RGBColor(hex: 0x007AFF) }))
        }
        if spec.traits.contains(.cornerRadius) {
            inputs.append((.cornerRadius, { $0.style.cornerRadius = 0 }, { $0.style.cornerRadius = 12 }))
        }
        if spec.traits.contains(.textAlignment) {
            inputs.append((.alignment, { $0.style.textAlignment = .leading }, { $0.style.textAlignment = .trailing }))
        }
        if kind.hasText {
            inputs.append((.fontSize, { $0.style.fontSize = 13 }, { $0.style.fontSize = 22 }))
            inputs.append((.fontWeight, { $0.style.fontWeight = .regular }, { $0.style.fontWeight = .bold }))
            inputs.append((.textColour, { $0.style.textColor = RGBColor(hex: 0xFF3B30) },
                           { $0.style.textColor = RGBColor(hex: 0x007AFF) }))
        }
        return inputs
    }

    /// Every pixel, drawn into one RGBA context.
    private static func pixels(of image: CGImage) throws -> [UInt8] {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }

    private static func everyWriter(_ variant: RecipeShowcase.Variant) -> [[String]] {
        RecipeShowcase.writerPlaces.map { RecipeShowcase.written(variant, in: $0) }
    }

    /// Each kind's base: its first showcase leaf with every bool property on.
    static func bases() -> [RecipeShowcase.Variant] {
        var seen = Set<ElementKind>()
        return RecipeShowcase.variants().filter { variant in
            let kind = variant.node.kind
            guard !containersAndInk.contains(kind), !seen.contains(kind) else { return false }
            seen.insert(kind)
            return true
        }.map { variant in
            var base = variant
            for property in base.node.kind.spec.properties where property.type == .bool {
                base.node.set(property.key, to: .bool(true))
            }
            return base
        }
    }

    @Test func whatAKindShowsReachesTheCanvasAndTheCodeAlike() throws {
        let bases = Self.bases()
        #expect(Set(bases.map(\.node.kind)) == Set(ElementKind.allCases).subtracting(Self.containersAndInk))
        var listedSeen: [ElementKind: Set<Input>] = [:]
        for base in bases {
            let kind = base.node.kind
            for (input, makeOne, makeOther) in Self.inputs(of: kind, base: base.node) {
                var one = base, other = base
                makeOne(&one.node)
                makeOther(&other.node)
                let canvasChanged = try Self.pixels(of: RecipeShowcase.picture(of: one))
                    != Self.pixels(of: RecipeShowcase.picture(of: other))
                let codeChanged = Self.everyWriter(one) != Self.everyWriter(other)
                let what = "\(kind.rawValue), \(input): canvas \(canvasChanged ? "changed" : "unchanged"), "
                    + "code \(codeChanged ? "changed" : "unchanged")"
                switch Self.differences[kind]?[input] {
                case .canvas?:
                    listedSeen[kind, default: []].insert(input)
                    #expect(canvasChanged && !codeChanged, Comment(rawValue: what + "; listed as only the canvas"))
                case .code?:
                    listedSeen[kind, default: []].insert(input)
                    #expect(codeChanged && !canvasChanged, Comment(rawValue: what + "; listed as only the code"))
                case nil:
                    #expect(canvasChanged == codeChanged, Comment(rawValue: what))
                }
            }
        }
        // Every listed difference is an input its kind still offers.
        for (kind, listed) in Self.differences {
            #expect(listedSeen[kind] == Set(listed.keys), Comment(rawValue: "\(kind.rawValue)'s listed inputs"))
        }
    }

    /// A symbol named loosely ("arrow down") or not at all as SF Symbols names it, and the symbol `SystemSymbol.resolve`
    /// finds for it, are drawn alike and written alike: the canvas and the code both show the symbol found, wherever a
    /// kind shows one, while the name is kept as given.
    @Test func aLooseSymbolNameIsDrawnAndWrittenAsTheSymbolItResolvesTo() throws {
        var covered = Set<ElementKind>()
        for base in Self.bases() {
            let kind = base.node.kind
            for property in kind.spec.properties {
                for name in ["arrow down", "nope.nope"] {
                    let resolved = SystemSymbol.resolve(name)
                    #expect(resolved != name)
                    var loose = base, exact = base
                    switch property.type {
                    case .symbol:
                        loose.node.set(property.key, to: .text(name))
                        exact.node.set(property.key, to: .text(resolved))
                    case .items:
                        guard case .items(var items)? = base.node.content.value(of: property), !items.isEmpty else { continue }
                        items[0].symbol = name
                        loose.node.set(property.key, to: .items(items))
                        items[0].symbol = resolved
                        exact.node.set(property.key, to: .items(items))
                    default:
                        continue
                    }
                    covered.insert(kind)
                    let what = "\(kind.rawValue), \(property.key.rawValue) “\(name)”"
                    #expect(loose.node != exact.node, Comment(rawValue: what + " is kept as given"))
                    #expect(try Self.pixels(of: RecipeShowcase.picture(of: loose)) == Self.pixels(of: RecipeShowcase.picture(of: exact)),
                            Comment(rawValue: what + " is drawn as \(resolved)"))
                    #expect(Self.everyWriter(loose) == Self.everyWriter(exact), Comment(rawValue: what + " is written as \(resolved)"))
                }
            }
        }
        #expect(covered == [.listRow, .symbol, .tabBar])
    }

    @Test func everyKindIsDrawnAndWritten() throws {
        var seen = Set<ElementKind>()
        let firsts = RecipeShowcase.variants().filter { seen.insert($0.node.kind).inserted }
        #expect(Set(firsts.map(\.node.kind)) == Set(ElementKind.allCases))
        for variant in firsts {
            let kind = variant.node.kind
            if kind != .group, kind != .drawing {
                // Drawn over white: some pixel isn't white.
                let image = try RecipeShowcase.picture(of: variant)
                let (width, height) = (image.width, image.height)
                var bytes = [UInt8](repeating: 0, count: width * height * 4)
                let context = try #require(CGContext(
                    data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                let marked = stride(from: 0, to: bytes.count, by: 4).contains { i in
                    bytes[i] < 255 || bytes[i + 1] < 255 || bytes[i + 2] < 255
                }
                #expect(marked, Comment(rawValue: "\(kind.rawValue) draws nothing"))
            }
            if !Self.containersAndInk.contains(kind) {
                for place in RecipeShowcase.writerPlaces {
                    #expect(!RecipeShowcase.written(variant, in: place).isEmpty,
                            Comment(rawValue: "\(kind.rawValue) isn't written \(place)"))
                }
            }
        }
    }
}
