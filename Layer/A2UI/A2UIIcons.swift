enum A2UIIcons {
    static func name(forSymbol symbol: String) -> String? {
        names[symbol]
    }

    private static let names: [String: String] = {
        var names: [String: String] = [:]
        for (name, symbol) in symbols.sorted(by: { $0.key < $1.key }) where names[symbol] == nil { names[symbol] = name }
        return names
    }()

    static let symbols: [String: String] = [
        "accountCircle": "person.crop.circle",
        "add": "plus",
        "arrowBack": "arrow.left",
        "arrowForward": "arrow.right",
        "attachFile": "paperclip",
        "calendarToday": "calendar",
        "call": "phone",
        "camera": "camera",
        "check": "checkmark",
        "close": "xmark",
        "delete": "trash",
        "download": "arrow.down.to.line",
        "edit": "pencil",
        "event": "calendar.badge.clock",
        "error": "exclamationmark.circle",
        "fastForward": "forward.fill",
        "favorite": "heart.fill",
        "favoriteOff": "heart.slash",
        "folder": "folder",
        "help": "questionmark.circle",
        "home": "house",
        "info": "info.circle",
        "locationOn": "mappin.and.ellipse",
        "lock": "lock",
        "lockOpen": "lock.open",
        "mail": "envelope",
        "menu": "line.3.horizontal",
        "moreVert": "ellipsis",
        "moreHoriz": "ellipsis",
        "notificationsOff": "bell.slash",
        "notifications": "bell",
        "pause": "pause.fill",
        "payment": "creditcard",
        "person": "person",
        "phone": "phone",
        "photo": "photo",
        "play": "play.fill",
        "print": "printer",
        "refresh": "arrow.clockwise",
        "rewind": "backward.fill",
        "search": "magnifyingglass",
        "send": "paperplane",
        "settings": "gearshape",
        "share": "square.and.arrow.up",
        "shoppingCart": "cart",
        "skipNext": "forward.end.fill",
        "skipPrevious": "backward.end.fill",
        "star": "star.fill",
        "starHalf": "star.leadinghalf.filled",
        "starOff": "star.slash",
        "stop": "stop.fill",
        "upload": "arrow.up.to.line",
        "visibility": "eye",
        "visibilityOff": "eye.slash",
        "volumeDown": "speaker.wave.1",
        "volumeMute": "speaker",
        "volumeOff": "speaker.slash",
        "volumeUp": "speaker.wave.3",
        "warning": "exclamationmark.triangle",
    ]

    static func symbol(for a2uiName: String) -> String {
        symbols[a2uiName] ?? SystemSymbol.resolve(a2uiName)
    }

    enum Meant: Equatable, Sendable {
        case icon(String)
        case symbol(String)
    }

    static func meant(byIconNamed name: String) -> Meant {
        if symbols[name] != nil { return .icon(name) }
        if let a2uiName = byLetters[letters(of: name)] { return .icon(a2uiName) }
        return .symbol(name)
    }

    private static let byLetters: [String: String] = Dictionary(uniqueKeysWithValues: symbols.keys.map { (letters(of: $0), $0) })

    private static func letters(of name: String) -> String {
        String(name.lowercased().filter { $0 != "_" && $0 != "-" && !$0.isWhitespace })
    }
}
