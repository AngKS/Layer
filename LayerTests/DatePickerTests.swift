import CoreGraphics
import Foundation
@testable import Layer
import Testing

@Suite @MainActor struct DatePickerTests {
    @Test func aDatePickerIsReadFromWords() throws {
        let table: [(line: String, parts: String, look: [String])] = [
            ("date picker: Check-in", "date", []),
            ("date picker: Alarm [time]", "time", ["time"]),
            ("date picker: Departs [date and time]", "date and time", ["date and time"]),
            ("time picker: Pick-up [time only]", "time", ["time"]),
        ]
        for row in table {
            let read = try #require(KindRoundTrip.read(row.line), Comment(rawValue: row.line))
            #expect(read.kind == .datePicker, Comment(rawValue: row.line))
            #expect(read.content.value(of: try #require(ElementKind.datePicker.spec.property(.parts))) == .text(row.parts),
                    Comment(rawValue: row.line))
            #expect(LookWords.words(for: read) == row.look, Comment(rawValue: row.line))
        }
        #expect(try #require(KindRoundTrip.read("date picker")).writtenWords == "Date")
    }

    @Test func itIsWrittenAsADatePickerShowingItsParts() throws {
        var picker = try KindRoundTrip.showcase(.datePicker)
        #expect(KindRoundTrip.code(picker).first
            == #"DatePicker("Check-in", selection: .constant(Date()), displayedComponents: [.date, .hourAndMinute])"#)
        picker.set(.parts, to: .text("time"))
        #expect(KindRoundTrip.code(picker).first
            == #"DatePicker("Check-in", selection: .constant(Date()), displayedComponents: [.hourAndMinute])"#)
        #expect(KindRoundTrip.code(LayerNode.standard(.datePicker)).first
            == #"DatePicker("Date", selection: .constant(Date()), displayedComponents: [.date])"#)
    }

    @Test func itIsWrittenAsADateTimeInput() throws {
        let table: [(parts: String, date: Bool, time: Bool)] = [
            ("date", true, false), ("time", false, true), ("date and time", true, true),
        ]
        for row in table {
            var picker = try KindRoundTrip.showcase(.datePicker)
            picker.set(.parts, to: .text(row.parts))
            let (_, components) = try KindRoundTrip.exported(picker)
            let input = try #require(components.first { $0["component"] as? String == "DateTimeInput" })
            #expect(input["label"] as? String == "Check-in")
            #expect((input["value"] as? String)?.isEmpty == true)
            #expect(input["enableDate"] as? Bool == row.date, Comment(rawValue: row.parts))
            #expect(input["enableTime"] as? Bool == row.time, Comment(rawValue: row.parts))
        }
    }

    @Test func aDateTimeInputIsReadAsADatePicker() throws {
        let table: [(flags: String, parts: String)] = [
            (#","enableDate":true"#, "date"), (#","enableTime":true"#, "time"),
            (#","enableDate":true,"enableTime":true"#, "date and time"), ("", "date"),
            (#","enableDate":false,"enableTime":false"#, "date"),
        ]
        for row in table {
            let lines = KindRoundTrip.foreign(#"{"id":"it","component":"DateTimeInput","label":"Pick-up","value":""\#(row.flags)}"#)
            for trusting in [true, false] {
                let (imported, diagnostics) = try KindRoundTrip.imported(lines, trusting: trusting)
                #expect(imported.kind == .datePicker, Comment(rawValue: row.flags))
                #expect(imported.content.text == "Pick-up", Comment(rawValue: row.flags))
                #expect(imported.content.value(of: try #require(ElementKind.datePicker.spec.property(.parts))) == .text(row.parts),
                        Comment(rawValue: row.flags))
                #expect(diagnostics.isEmpty, "\(diagnostics)")
            }
        }
    }

    @Test func siriAndTheLibraryAddOne() throws {
        let node = AddElementIntent.node(.datePicker, text: "Check-in", symbol: nil, colour: nil, look: "time", in: nil)
        #expect(node.kind == .datePicker)
        #expect(node.content.text == "Check-in")
        #expect(node.content[.parts] == .text("time"))
        let dropped = try #require(AssetLibrary.element(forComponent: "datePicker"))
        #expect(dropped.kind == .datePicker && dropped.frame.size == CGSize(width: 353, height: 44))
    }
}
