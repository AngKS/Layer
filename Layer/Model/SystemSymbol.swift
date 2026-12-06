import Synchronization
import UIKit

enum SystemSymbol {
    static let placeholder = "square.dashed"

    static func resolve(_ name: String) -> String {
        if let found = found.withLock({ $0[name] }) { return found }
        let symbol = find(name)
        found.withLock { $0[name] = symbol }
        return symbol
    }

    private static let found = Mutex<[String: String]>([:])

    private static func find(_ name: String) -> String {
        if exists(name) { return name }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let plain = spelled(trimmed)
        if exists(plain) { return plain }
        let parts = spelled(splittingWords(trimmed)).split(separator: ".").map(String.init)
        for count in stride(from: parts.count, through: 2, by: -1) {
            let shorter = parts.prefix(count).joined(separator: ".")
            if exists(shorter) { return shorter }
        }
        let joined = parts.joined()
        if exists(joined) { return joined }
        if parts.contains("arrow"), let way = parts.lazy.compactMap({ ways[$0] }).first, exists("arrow.\(way)") {
            return "arrow.\(way)"
        }
        let arrow = parts.contains("arrow") ? ["arrow"] : []
        for word in [joined] + parts.reversed().filter({ $0 != "arrow" }) + arrow {
            if let symbol = words[word] { return symbol }
        }
        if let word = parts.first(where: exists) { return word }
        return placeholder
    }

    private static let ways = [
        "up": "up", "upward": "up", "down": "down", "downward": "down",
        "left": "left", "back": "left", "backward": "left", "previous": "left", "prev": "left",
        "right": "right", "forward": "right", "next": "right",
    ]

    private static func exists(_ name: String) -> Bool {
        !name.isEmpty && UIImage(systemName: name) != nil
    }

    private static func spelled(_ name: String) -> String {
        let dotted = String(name.lowercased().map { $0.isWhitespace || $0 == "_" || $0 == "-" ? "." : $0 })
        return dotted.split(separator: ".").joined(separator: ".")
    }

    private static func splittingWords(_ name: String) -> String {
        var split = ""
        var previous: Character?
        for character in name {
            if character.isUppercase, previous?.isLowercase == true { split.append(".") }
            split.append(character)
            previous = character
        }
        return split
    }

    static let words: [String: String] = {
        let groups: [(symbol: String, words: [String])] = [
            ("envelope", ["email", "mail", "inbox"]),
            ("phone", ["phone", "call", "telephone", "tel", "mobile"]),
            ("magnifyingglass", ["search", "find", "lookup"]),
            ("gearshape", ["settings", "setting", "gear", "cog", "preferences", "config"]),
            ("person.crop.circle", ["profile", "user", "account", "avatar", "person"]),
            ("house", ["home"]),
            ("chevron.left", ["back", "backward", "previous", "prev", "left"]),
            ("chevron.right", ["next", "forward", "right", "chevron", "disclosure"]),
            ("arrow.right", ["arrow"]),
            ("chevron.down", ["down", "downward", "dropdown", "expand"]),
            ("chevron.up", ["up", "upward", "collapse"]),
            ("line.3.horizontal", ["menu", "hamburger", "burger", "nav"]),
            ("xmark", ["close", "dismiss", "cancel", "exit", "x"]),
            ("plus", ["add", "plus", "new", "create"]),
            ("heart", ["heart", "like", "love", "favorite", "favourite"]),
            ("square.and.arrow.up", ["share"]),
            ("cart", ["cart", "basket", "shopping", "shop", "checkout"]),
            ("calendar", ["calendar", "date", "schedule", "event"]),
            ("mappin.and.ellipse", ["location", "map", "address", "place", "pin", "gps"]),
            ("link", ["link", "url", "hyperlink"]),
            ("globe", ["web", "website", "internet", "browser", "www", "site", "language"]),
            ("bell", ["notification", "notifications", "alert", "alerts", "bell"]),
            ("message", ["chat", "message", "messages", "comment", "comments", "sms"]),
            ("pencil", ["edit", "write", "compose"]),
            ("trash", ["delete", "remove", "bin", "trash"]),
            ("arrow.down.circle", ["download"]),
            ("arrow.up.circle", ["upload"]),
            ("star", ["star", "rating", "rate"]),
            ("photo", ["image", "photo", "picture", "gallery", "img"]),
            ("play.fill", ["play"]),
            ("info.circle", ["info", "information", "about"]),
            ("questionmark.circle", ["help", "support", "faq", "question"]),
            ("lock", ["lock", "password", "secure", "security"]),
            ("rectangle.portrait.and.arrow.right", ["logout", "signout"]),
            ("line.3.horizontal.decrease", ["filter", "filters"]),
            ("ellipsis", ["more", "options", "dots", "overflow", "kebab"]),
            ("checkmark", ["check", "done", "tick", "ok", "success"]),
            ("arrow.clockwise", ["refresh", "reload", "retry"]),
            ("music.note", ["music", "song", "audio"]),
            ("creditcard", ["card", "payment", "pay", "wallet", "billing"]),
            ("clock", ["time", "clock", "history"]),
            ("paperplane", ["send"]),
            ("mic", ["mic", "microphone", "voice"]),
            ("bookmark", ["bookmark", "save", "saved"]),
            ("apple.logo", ["apple"]),
            ("link", [
                "github", "gitlab", "bitbucket", "linkedin", "dribbble", "dribble", "behance", "twitter",
                "xtwitter", "xlogo", "xcom", "facebook", "fb", "instagram", "insta", "youtube", "tiktok",
                "pinterest", "reddit", "discord", "slack", "whatsapp", "telegram", "snapchat", "medium",
                "figma", "google", "spotify", "twitch", "threads", "mastodon", "bluesky", "stackoverflow",
                "producthunt", "substack", "patreon", "paypal", "messenger", "wechat",
            ]),
        ]
        var words: [String: String] = [:]
        for group in groups {
            for word in group.words {
                assert(words[word] == nil, "\(word) is given two symbols")
                words[word] = group.symbol
            }
        }
        return words
    }()
}
