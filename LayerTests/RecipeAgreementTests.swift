import CoreGraphics
import Foundation
@testable import Layer
import SwiftUI
import Testing
import UIKit

@MainActor
@Suite struct RecipeAgreementTests {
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

    static let differences: [ElementKind: [Input: Side]] = [
        .textField: [.fontSize: .canvas, .fontWeight: .canvas, .textColour: .canvas],
        .searchField: [.fontSize: .canvas, .fontWeight: .canvas, .textColour: .canvas],
        .secureField: [.fontSize: .canvas, .fontWeight: .canvas, .textColour: .canvas],
        .textArea: [.fontSize: .canvas, .fontWeight: .canvas, .textColour: .canvas],
        .checkbox: [.cornerRadius: .canvas],
        .image: [.property(.imageID): .canvas, .name: .code],
        .avatar: [.property(.imageID): .canvas, .name: .code],
        .toggle: [.name: .code],
        .segmentedControl: [.name: .code],
        .slider: [.property(.step): .code],
        .stepper: [.property(.minimum): .code, .property(.maximum): .code, .property(.step): .code],
        .pickerMenu: [.property(.options): .code],
    ]

    static let containersAndInk: Set<ElementKind> = [.drawing, .group, .card]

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
                case .canvas:
                    listedSeen[kind, default: []].insert(input)
                    #expect(canvasChanged && !codeChanged, Comment(rawValue: what + "; listed as only the canvas"))
                case .code:
                    listedSeen[kind, default: []].insert(input)
                    #expect(codeChanged && !canvasChanged, Comment(rawValue: what + "; listed as only the code"))
                case nil:
                    #expect(canvasChanged == codeChanged, Comment(rawValue: what))
                }
            }
        }
        for (kind, listed) in Self.differences {
            #expect(listedSeen[kind] == Set(listed.keys), Comment(rawValue: "\(kind.rawValue)'s listed inputs"))
        }
    }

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
