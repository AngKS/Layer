import CoreGraphics
import Foundation
import Testing
@testable import Layer

/// The segmented control (plan 4, Task 4): its catalogue entry, a new one's defaults, and its segments and choice read
/// from an outline line and written back as words.
@Suite struct SegmentedControlTests {
    /// The leaf an outline line reads as.
    private static func read(_ line: String) -> LayerNode? {
        func firstLeaf(in node: LayerNode) -> LayerNode? {
            if !node.isContainer { return node }
            for child in node.children {
                if let leaf = firstLeaf(in: child) { return leaf }
            }
            return nil
        }
        return firstLeaf(in: Outline.parse(line, isComplete: true))
    }

    @Test func theSegmentedControlIsAsTheCatalogueSays() {
        let spec = ElementKind.segmentedControl.spec
        #expect(spec.name == "Segmented Control")
        #expect(spec.symbol == "rectangle.split.3x1.fill")
        #expect(spec.promptName == "segmentedControl")
        #expect(spec.writtenNames == ["segmented control", "segmented picker", "segments", "segment control"])
        #expect(!spec.isAskedForOnScreens)
        #expect(spec.sketchHint == nil)
        if case .fixed(let size) = spec.size {
            #expect(size == CGSize(width: 353, height: 32))
        } else {
            Issue.record("its size isn't fixed")
        }
        #expect(spec.minimumSize == CGSize(width: 96, height: 24))
        #expect(spec.hasFixedHeight)
        #expect(spec.runsAcross && spec.fillsWrittenWidth)
        if case .points(let points) = spec.fontSize {
            #expect(points == 13)
        } else {
            Issue.record("its font size isn't in points")
        }
        #expect(spec.traits == [.border])
        #expect(spec.properties == [
            PropertySpec(key: .segments, type: .texts(maximum: 5), defaultValue: .texts(["Day", "Week", "Month"]),
                         placeholder: nil, label: "Segments", spokenName: "segments", outline: .words,
                         modelDescription: "Its segments' words, left to right."),
            PropertySpec(key: .selection, type: .index(into: .segments), defaultValue: .number(0), placeholder: nil,
                         label: "Selected", spokenName: "selected segment", outline: .selected,
                         modelDescription: "Which segment is chosen, counted from 0."),
        ])
        #expect(spec.natural == .widthOffered(ideal: 353, height: 32))
        #expect(spec.recipe == Recipe(
            root: .init(view: .picker(label: .name, options: .property(.segments), selection: .property(.selection),
                                      style: .segmented),
                        modifiers: [.init(.labelsHidden), .frame]),
            frame: .init(inferred: .sizeOrFill, positioned: .size)))
        #expect(spec.library == LibraryEntry(section: .controls, position: 60, variants: [
            LibraryVariant(id: "segmentedControl", name: "Segmented Control",
                           keywords: ["segments", "switcher", "filter", "picker"]),
        ]))
        #expect(spec.wordsKey == .segments)
        #expect(spec.hasWords)

        #expect(!ElementKind.allCases.filter(\.spec.isAskedForOnScreens).contains(.segmentedControl))
        for name in spec.writtenNames {
            #expect(LookWords.kind(named: name) == .segmentedControl, Comment(rawValue: name))
        }
    }

    @Test func aNewOneReadsItsDefaults() {
        let node = LayerNode.standard(.segmentedControl)
        #expect(node.content.others.isEmpty)
        #expect(node.frame.size == CGSize(width: 353, height: 32))
        #expect(node.writtenWords == "Day / Week / Month")
        #expect(LookWords.words(for: node) == [])
    }

    @Test func anOutlineLineGivesItsSegmentsAndChoice() throws {
        let read = try #require(Self.read("segmented control: List / Grid / Map [selected map]"))
        #expect(read.kind == .segmentedControl)
        #expect(read.content[.segments] == .texts(["List", "Grid", "Map"]))
        #expect(read.content[.selection] == .number(2))
        #expect(read.width.mode == .fill(weight: 1))
        #expect(read.height.mode == .fit)

        for line in ["segmented control", "segmented control: "] {
            let plain = try #require(Self.read(line))
            #expect(plain.kind == .segmentedControl, Comment(rawValue: line))
            #expect(plain.content.others.isEmpty, Comment(rawValue: line))
            #expect(plain.writtenWords == "Day / Week / Month", Comment(rawValue: line))
        }

        let six = try #require(Self.read("segments: A / B / C / D / E / F"))
        #expect(six.content[.segments] == .texts(["A", "B", "C", "D", "E"]))

        let year = try #require(Self.read("segmented control: List / Grid [selected Year]"))
        #expect(year.content[.selection] == nil)
    }

    @Test func aChoiceIsWrittenAsItsWord() throws {
        let leaf = try #require(ComponentShowcase.leaves().first { $0.kind == .segmentedControl })
        #expect(LookWords.words(for: leaf) == ["selected Map"])
        #expect(leaf.writtenWords == "List / Grid / Map / Saved")

        for word in ["selected", "off"] {
            var node = LayerNode.standard(.segmentedControl)
            let before = node
            LookWords.look(from: [word]).apply(to: &node)
            #expect(node == before, Comment(rawValue: word))
        }
    }
}
