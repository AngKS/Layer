import CoreGraphics

extension PropertyKey {
    static let parts: PropertyKey = "parts"
}

struct DateParts: Equatable {
    var date: Bool
    var time: Bool

    init(_ word: String?) {
        date = word != "time"
        time = word == "time" || word == "date and time"
    }

    var components: [String] {
        (date ? ["date"] : []) + (time ? ["hourAndMinute"] : [])
    }

    var sample: [String] {
        (date ? ["8 Dec 2026"] : []) + (time ? ["09:41"] : [])
    }
}

extension Catalogue {
    static let datePicker = ComponentSpec(
        name: "Date Picker", symbol: "calendar", promptName: "datePicker",
        writtenNames: ["date picker", "datepicker", "time picker", "date and time picker"],
        exposure: [.screenPrompt, .hostedVoice, .siri],
        modelDescription: "A date picker: its words, and a date, a time or both, chosen in a compact picker.",
        screenRule: "a date or a time to choose, such as a booking's, is a date picker",
        sample: [.text: .text("Check-in"), .parts: .text("date and time")],
        properties: [
            .text(placeholder: "Date").described("Its words, such as Check-in."),
            PropertySpec(key: .parts, type: .choice(["date", "time", "date and time"]), defaultValue: .text("date"),
                         placeholder: nil, label: "Shows", spokenName: "parts", outline: .lookWords([
                             ValueWords(value: .text("date"), words: ["date", "date only"]),
                             ValueWords(value: .text("time"), words: ["time", "time only"]),
                             ValueWords(value: .text("date and time"), words: ["date and time", "date & time"]),
                         ]))
                .described("What it picks: date, time, or date and time."),
        ],
        isAskedForOnScreens: false,
        size: .fixed(CGSize(width: 353, height: 44)),
        minimumSize: CGSize(width: 120, height: 32),
        natural: .widthOffered(ideal: 353, height: 44),
        runsAcross: true,
        fillsWrittenWidth: true,
        traits: [.border],
        library: LibraryEntry(section: .inputs, position: 30, variants: [
            LibraryVariant(id: "datePicker", name: "Date Picker", keywords: ["date", "time", "calendar", "when", "booking"]),
        ]),
        a2ui: A2UIMapping(component: "DateTimeInput", fields: [
            .init(name: "label", source: .property(.text), form: .plain(absent: .string(""))),
            .init(name: "value", source: .fixed(.string(""))),
            .init(name: "enableDate", source: .property(.parts), form: .flag(on: ["date", "date and time"])),
            .init(name: "enableTime", source: .property(.parts), form: .flag(on: ["time", "date and time"])),
        ]),
        recipe: Recipe(
            root: .init(view: .datePicker(label: .property(.text), parts: .property(.parts)), modifiers: [
                .ownTextStyle,
                .ownTextColour,
                .frame,
            ]),
            frame: .init(inferred: .sizeOrFill, positioned: .size))
    )
}
