import CoreGraphics
import Foundation

extension VoiceToolbox {
    func addElement(screen: String?, kind: String, text: String?, look: String?, relation: String?, target: String?) -> String {
        forCommand {
            guard let model else { return gone }
            let host: TreeScreen
            if let screen, !screen.trimmingCharacters(in: .whitespaces).isEmpty {
                switch find(screen: screen) {
                case .failure(let refusal): return failed(refusal.line)
                case .success(let found): host = found
                }
            } else {
                switch currentScreen(in: model) {
                case .failure(let refusal): return failed(refusal.line)
                case .success(let current): host = current
                }
            }
            if let block = Catalogue.block(named: kind) {
                return addBlock(block, on: host, text: text, look: look, relation: relation, target: target)
            }
            guard let kind = LookWords.kind(named: kind), kind.belongsOnScreens else { return failed(Self.cantAdd(kind)) }
            let store = model.store
            if kind == .tabBar, let bar = store.tabBar(on: host.id) {
                reveal(.element(NodeRef(host: .screen(host.id), node: bar.id)), in: model)
                return noted(TabBars.refusal(screen: handles.handle(forScreen: host.id), bar: handles.handle(forNode: bar.id)))
            }
            let relation = relation.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let target = target.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            var beside: (other: Found, placer: Placer, parent: NodeParent, slot: Int, side: Side)?
            if let relation, let target, let side = Self.side(named: relation), case .success(let other) = find(element: target),
               other.screen?.id == host.id, let placer = placer(of: other), let parent = store.parent(of: other.id),
               let slot = store.index[other.id]?.siblingIndex {
                beside = (other, placer, parent, slot, side)
            }
            let words = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let joins = beside.map { store.container($0.parent) } ?? host.root
            var node = LayerNode.standard(kind, in: joins, symbol: kind == .symbol ? (words.isEmpty ? "star" : words) : nil)
            if kind.hasText, !words.isEmpty {
                node.content.text = words
            } else if kind != .symbol, !words.isEmpty {
                node.setWords(words)
            }
            if let look { Self.look(look)?.apply(to: &node) }

            if let beside {
                let (other, placer, parent, slot, side) = beside
                guard store.add(node, to: parent, at: side == .below || side == .rightOf ? slot + 1 : slot) else {
                    return failed("That couldn't be added.")
                }
                reveal(.element(NodeRef(host: .screen(host.id), node: node.id)), in: model)
                let added = done("Added \(Self.describe(node, article: "a")) as \(handles.handle(forNode: node.id)).")
                return added + " " + done("Put \(Self.describe(node)) \(side.rawValue) \(Self.describe(other.node)) in \(placer.handle).")
            }

            if host.root.resolvedLayout == .free, let frame = store.newElementFrame(kind, on: host.id) { node.frame = frame }
            guard store.add(node, to: .screen(host.id)) else { return failed("That couldn't be added.") }
            reveal(.element(NodeRef(host: .screen(host.id), node: node.id)), in: model)
            let handle = handles.handle(forNode: node.id)
            let added = done("Added \(Self.describe(node, article: "a")) as \(handle).")
            if let relation, let target {
                return added + " " + placeElement(element: handle, relation: relation, target: target)
            }
            return added
        }
    }

    private func addBlock(_ block: BlockSpec, on host: TreeScreen, text: String?, look: String?, relation: String?,
                          target: String?) -> String {
        guard let model else { return gone }
        let store = model.store
        var node = LayerNode.block(block, setting: block.values(fromLook: (look ?? "").components(separatedBy: ",")),
                                   tokens: store.canvas.tokens)
        if let words = text?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty { node.fillFirstWords(words) }
        var slot: (parent: NodeParent, index: Int)?
        var whereWords = ""
        if let relation, let target, !relation.trimmingCharacters(in: .whitespaces).isEmpty,
           !target.trimmingCharacters(in: .whitespaces).isEmpty, let side = Self.side(named: relation),
           case .success(let other) = find(element: target), other.screen?.id == host.id {
            let after = side == .below || side == .rightOf
            slot = store.blockSlot(beside: other.id, after: after, standsOnTheScreen: block.standsOnTheScreen)
            if slot != nil { whereWords = " \(after ? "below" : "above") \(Self.describe(other.node))" }
        }
        guard store.placeBlock(node, on: host.id, in: slot) else { return failed("That couldn't be added.") }
        reveal(.element(NodeRef(host: .screen(host.id), node: node.id)), in: model)
        return done("Added \(Self.describe(node, article: "a"))\(whereWords) as \(handles.handle(forNode: node.id)).")
    }

    private func restyle(_ found: Found, as block: BlockSpec, _ asked: [PropertyKey: PropertyValue], then rest: [String],
                         element: String) -> String {
        guard let model else { return gone }
        let repeats = repeated(Set(asked.keys.map { Property.look(.property($0)) }), on: found.id)
        let left = asked.filter { !repeats.contains(.look(.property($0.key))) }
        let restLook = rest.joined(separator: ", ")
        let unknown = rest.isEmpty || Self.look(restLook) != nil ? nil : "“\(restLook)” isn't a look, so it was left out."
        let makesRest = !rest.isEmpty && unknown == nil
        guard !left.isEmpty || makesRest else { return noted(alreadyChangedLine(handle(of: found), repeats, of: found.node)) }
        reveal(.element(found.ref), in: model)
        let store = model.store
        var lines: [String] = []
        store.asOneStep {
            if !left.isEmpty {
                for property in block.properties {
                    if let value = left[property.spec.key] { store.setBlockProperty(property.spec.key, to: value, of: found.id) }
                }
                recordChange(Set(left.keys.map { Property.look(.property($0)) }), on: found.id)
                let now = store.node(found.id)?.content ?? found.node.content
                let words = block.properties.filter { left[$0.spec.key] != nil }.compactMap { block.word(for: $0.spec.key, in: now) }
                lines.append(done("Made \(Self.describe(found.node)) \(words.joined(separator: " and "))."))
            }
            if makesRest, case .success(let now) = find(element: element) { lines.append(restyleLook(now, look: restLook)) }
        }
        let leftAlone = repeats.isEmpty ? nil : leftAsTheyWereLine(repeats, of: found.node)
        let said = noting(leftAlone, after: lines.joined(separator: " "))
        return noting(unknown, after: said)
    }

    func setText(element: String, text: String) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                if let colour = Self.colourMeantAsWords(text) {
                    return styleElement(element: element, look: "text \(colour)")
                }
                if found.node.isContainer {
                    let what = found.node.kindName.lowercased()
                    return failed("\(handle(of: found)) is \(Self.article(for: what)) \(what), which has no words of its own.")
                }
                let spec = found.node.kind.spec
                guard spec.hasWords, spec.wordsKey != .symbol, let words = spec.property(spec.wordsKey) else {
                    return failed("The \(found.node.kind.layerName.lowercased()) has no words to change.")
                }
                let isList = words.type.storage == .texts || words.type.storage == .items
                if isList {
                    var reworded = found.node
                    guard reworded.setWords(text) else {
                        return failed("\(handle(of: found)) needs at least one word, so its \(words.spokenName) stay as they were.")
                    }
                }
                if !repeated([.text], on: found.id).isEmpty { return noted(alreadyChangedLine(handle(of: found), [.text])) }
                reveal(.element(found.ref), in: model)
                model.store.update(found.id) { node in
                    if isList { node.setWords(text) } else { node.content.text = text }
                }
                recordChange([.text], on: found.id)
                return done("Reworded the \(found.node.kind.layerName.lowercased()) to “\(text)”.")
            }
        }
    }

    func styleElement(element: String, look: String) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                if let block = found.node.block {
                    let live = Set(found.node.liveBlockProperties(tokens: model.store.canvas.tokens).map(\.spec.key))
                    let (asked, rest) = block.values(fromLook: look.components(separatedBy: ","), among: live)
                    if !asked.isEmpty { return restyle(found, as: block, asked, then: rest, element: element) }
                }
                return restyleLook(found, look: look)
            }
        }
    }

    private func restyleLook(_ found: Found, look: String) -> String {
        guard let model else { return gone }
        guard var words = Self.look(look) else {
            return failed("I didn't understand the look “\(look)”. Try words such as blue, bold, 18pt, radius 12 or text white.")
        }
        let asked = Set(words.parts.map(Property.look))
        let sizes = found.node.kind == .group ? [:] : words.fontSize.map { [Property.look(.fontSize): $0] } ?? [:]
        let repeats = repeated(asked, on: found.id, asking: sizes)
        if !repeats.isEmpty {
            guard repeats != asked else { return noted(alreadyChangedLine(handle(of: found), repeats, of: found.node)) }
            words = words.without(Set(repeats.compactMap(Self.lookPart)))
        }
        var rest = words
        rest.width = nil
        rest.pinned = nil
        let widthNote = words.width.flatMap { widthRefusal($0, for: found) }
        let width = widthNote == nil ? words.width : nil
        let pinNote = words.pinned.flatMap { pinRefusal($0, for: found) }
        let pinned = pinNote == nil ? words.pinned : nil
        let notes = [widthNote, pinNote].compactMap(\.self)
        let refused = notes.isEmpty ? nil : notes.joined(separator: " ")
        let restyled = rest == Look() ? [] : found.node.kind == .group ? found.node.leaves.map(\.id) : [found.id]
        guard width != nil || pinned != nil || !restyled.isEmpty else {
            return failed(refused ?? "\(handle(of: found)) holds nothing, so nothing was restyled.")
        }
        reveal(.element(found.ref), in: model)
        let store = model.store
        store.asOneStep {
            if width != nil || pinned != nil {
                var own = Look()
                (own.width, own.pinned) = (width, pinned)
                store.update(found.id) { own.apply(to: &$0) }
            }
            for id in restyled { store.update(id) { rest.apply(to: &$0) } }
        }
        let made = (width == nil ? [] : [Look.Part.width]) + (pinned == nil ? [] : [Look.Part.pin])
            + (restyled.isEmpty ? [] : Array(rest.parts))
        let sizeBefore = [Property.look(.fontSize): found.node.resolvedFontSize(tokens: store.tree.settings.tokens)]
        recordChange(Set(made.map(Property.look)), on: found.id, from: sizeBefore, to: sizes)
        let told = restyled.contains(found.id)
            ? store.node(found.id).map { LookWords.patternWords(for: $0, keys: Set(rest.named.keys)) } ?? [] : []
        let line = done("Restyled \(Self.describe(found.node))"
            + (told.isEmpty ? "." : ": \(told.joined(separator: ", "))."))
        let leftAlone = repeats.isEmpty ? nil : leftAsTheyWereLine(repeats, of: found.node)
        return noting(leftAlone, after: noting(refused, after: line))
    }

    private func pinRefusal(_ pinned: Bool, for found: Found) -> String? {
        guard pinned else {
            guard found.node.kind.spec.staysPinned else { return nil }
            let what = found.node.kindName.lowercased()
            return "\(handle(of: found)) is \(Self.article(for: what)) \(what), which always stays pinned to the bottom."
        }
        guard let store = model?.store, !store.isOnScreenItself(found.id) else { return nil }
        return "\(handle(of: found)) isn't directly on a screen, so it can't be pinned to the bottom."
    }

    private static func lookPart(_ property: Property) -> Look.Part? {
        if case .look(let part) = property { return part }
        return nil
    }

    private func widthRefusal(_ width: Look.Width, for found: Found) -> String? {
        guard !found.placed.isLaidOut else { return nil }
        let handle = handle(of: found)
        switch (found.node.isContainer, width) {
        case (true, .fit): return nil
        case (true, .fill): return "\(handle) isn't in a row, column or grid, so fill doesn't apply to it. To change its width, call moveElement with a width."
        case (false, _): return "\(handle) isn't in a row, column or grid, so fill and fit don't apply to it. To change its width, call moveElement with a width."
        }
    }

    func moveElement(element: String, x: String?, y: String?, width: String?, height: String?, takeOut: String?) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                let handle = handle(of: found)
                guard !found.placed.isLocked else { return failed("\(handle) is locked.") }
                var given = [x, y, width, height].map { $0?.trimmingCharacters(in: .whitespaces) }.map { $0?.isEmpty == true ? nil : $0 }
                let placer = placer(of: found)
                var heldNote: String?
                if placer == nil, found.node.pin != nil, given[1] != nil {
                    heldNote = "\(handle) is pinned to the bottom, so it moves only sideways. Unpin it to move it up or down."
                    given[1] = nil
                    if !given.contains(where: { $0 != nil }), let heldNote { return failed(heldNote) }
                }
                if given[3] != nil, found.node.aspectRatio != nil, case .text(let word)? = found.node.content[.aspect] {
                    let shapeNote = "\(handle) keeps its \(word) shape, so its height follows its width. Give it a width, or make it any aspect first."
                    given[3] = nil
                    heldNote = [heldNote, shapeNote].compactMap(\.self).joined(separator: " ")
                    if !given.contains(where: { $0 != nil }), let heldNote { return failed(heldNote) }
                }
                let isPositioned = given[0] != nil || given[1] != nil
                var isTakingOut = Self.saysYes(takeOut)
                if let placer {
                    if !placer.canTakeOut, isPositioned || isTakingOut { return failed(placedLine(handle, placer)) }
                    if isTakingOut, !isPositioned { return failed("Say where \(handle) goes: x and y.") }
                    if !isTakingOut, isPositioned { return failed(placedLine(handle, placer)) }
                }
                guard given.contains(where: { $0 != nil }) else { return failed("Say where it should go or how big it should be.") }
                let screenSize = found.screen.flatMap { model.store.device(of: $0.id)?.size }
                let scale: CGFloat = found.screen == nil ? found.placed.placement.scale : 1
                var values: [CGFloat?] = []
                for (index, written) in given.enumerated() {
                    guard let written else {
                        values.append(nil)
                        continue
                    }
                    let extent = index.isMultiple(of: 2) ? screenSize?.width : screenSize?.height
                    if extent == nil, written.hasSuffix("%") {
                        return failed("That isn't on a screen, so it can't be a share of one. Give its size in points, such as 180.")
                    }
                    guard let value = Self.length(written, of: extent), index < 2 || value >= 1 else {
                        return failed("I didn't understand the size “\(written)”. Give points, such as 180, or a share of the screen, such as 50%.")
                    }
                    values.append(value / scale)
                }
                let properties: [Property] = [.x, .y, .width, .height]
                let asked = Set(properties.indices.filter { values[$0] != nil }.map { properties[$0] })
                let was = found.placed.frame
                let before: [Property: CGFloat] = [.x: was.minX, .y: was.minY, .width: was.width, .height: was.height]
                var asking: [Property: CGFloat] = [:]
                for index in properties.indices { asking[properties[index]] = values[index] }
                let repeats = repeated(asked, on: found.id, asking: asking)
                if !repeats.isEmpty {
                    for index in properties.indices where repeats.contains(properties[index]) { values[index] = nil }
                    if isTakingOut, values[0] == nil || values[1] == nil { (values[0], values[1], isTakingOut) = (nil, nil, false) }
                    guard values.contains(where: { $0 != nil }) else { return noted(alreadyChangedLine(handle, repeats)) }
                }
                let made = Set(properties.indices.filter { values[$0] != nil }.map { properties[$0] })
                let leftAlone = made == asked ? nil : leftAsTheyWereLine(asked.subtracting(made))
                var frame = found.placed.frame
                if let x = values[0] { frame.origin.x = x }
                if let y = values[1] { frame.origin.y = y }
                if let width = values[2] { frame.size.width = width }
                if let height = values[3] { frame.size.height = height }
                let isResize = values[2] != nil || values[3] != nil
                reveal(.element(found.ref), in: model)
                let store = model.store
                if let placer {
                    guard isTakingOut else {
                        store.move(found.id, toHostFrame: frame, size: true)
                        recordChange(made, on: found.id, from: before, to: asking)
                        return noting(leftAlone, after: noting(heldNote, after: done("Resized \(Self.describe(found.node)).")))
                    }
                    let linesBefore = lines.count
                    let line = self.takeOut(found, handle: handle, from: placer, to: frame)
                    guard lines.count > linesBefore else { return line }
                    recordChange(made, on: found.id, from: before, to: asking)
                    return noting(leftAlone, after: line)
                }
                if found.node.isContainer {
                    store.setBox(of: found.ref, x: values[0], y: values[1], width: values[2], height: values[3])
                } else {
                    store.place(found.id, at: frame)
                }
                recordChange(made, on: found.id, from: before, to: asking)
                let line = done("\(isResize ? "Resized" : "Moved") \(Self.describe(found.node)).")
                return noting(leftAlone, after: noting(heldNote, after: line))
            }
        }
    }

    private func takeOut(_ found: Found, handle: String, from placer: Placer, to frame: CGRect) -> String {
        guard let store = model?.store else { return gone }
        switch store.move(found.id, toHostFrame: frame) {
        case .takenOut:
            return done("Took \(handle) out of \(placer.handle).")
        case .reordered:
            let now = self.placer(of: found.id)
            guard let now, now.handle != placer.handle else { return done("Moved \(handle) to another place in \(placer.handle).") }
            return done("Moved \(handle) into the \(now.word) \(now.handle), which places it.")
        case .resized, .placed:
            return done("Resized \(Self.describe(found.node)).")
        case .unchanged:
            return noted("\(handle) is there already.")
        case .refused:
            var nowhere = placer
            nowhere.canTakeOut = false
            return failed(placedLine(handle, nowhere))
        }
    }

    private static func saysYes(_ words: String?) -> Bool {
        guard let words else { return false }
        return ["yes", "true", "y"].contains(words.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)))
    }

    func rotateElement(element: String, angle: String?, by: String?) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                let handle = handle(of: found)
                guard !found.placed.isLocked else { return failed("\(handle) is locked.") }
                let words = [angle, by].map { $0?.trimmingCharacters(in: .whitespaces) }.map { $0?.isEmpty == true ? nil : $0 }
                guard let written = words[0] ?? words[1] else {
                    return failed("Say an angle, such as 45, or how far to turn it, such as 15.")
                }
                guard let degrees = Self.degrees(written) else {
                    return failed("I didn't understand the angle “\(written)”.")
                }
                if !repeated([.rotation], on: found.id).isEmpty { return noted(alreadyChangedLine(handle, [.rotation])) }
                let target = words[0] != nil ? degrees : found.placed.degrees + degrees
                reveal(.element(found.ref), in: model)
                model.store.setCanvasAngles([found.id: target])
                recordChange([.rotation], on: found.id)
                return done("Turned \(handle) to \(Int(Rotation.shown(target)))°.")
            }
        }
    }

    private static func degrees(_ written: String) -> Double? {
        var text = written.lowercased().trimmingCharacters(in: .whitespaces)
        for unit in ["degrees", "degree", "deg", "°"] where text.hasSuffix(unit) {
            text = String(text.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        guard let value = Double(text), value.isFinite else { return nil }
        return value
    }

    func duplicateElement(element: String) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                if let screen = model.store.screenWhoseTabBar(is: found.ref) {
                    reveal(.element(found.ref), in: model)
                    return noted(TabBars.refusal(screen: handles.handle(forScreen: screen.id), bar: handles.handle(forNode: found.id)))
                }
                guard let copy = model.store.duplicate(node: found.id) else { return failed("That couldn't be duplicated.") }
                reveal(.element(NodeRef(host: found.ref.host, node: copy)), in: model)
                return done("Duplicated \(Self.describe(found.node)) as \(handles.handle(forNode: copy)).")
            }
        }
    }

    func deleteElement(element: String, named: String?) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                if let refusal = refusesToDelete() { return refusal }
                let handle = handle(of: found)
                if let named, VoiceHandles.tidied(named) == nil, !Self.fits(named, found.node) {
                    return failed("There is no \(named.trimmingCharacters(in: .whitespaces)) here. That is \(Self.describe(found.node)).")
                }
                guard !found.placed.isLocked else { return failed("\(handle) is locked.") }
                model.store.delete(nodes: [found.id])
                return done("Deleted \(Self.describe(found.node)).")
            }
        }
    }

    private static func colourMeantAsWords(_ text: String) -> String? {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, words == words.lowercased() else { return nil }
        if words.hasPrefix("text ") { words = String(words.dropFirst(5)) }
        return ColourWords.named[words] != nil ? words : nil
    }

    static func cantAdd(_ kind: String) -> String {
        "I can't add “\(kind)”. The kinds are \(listed(Catalogue.writtenKindNames(exposedTo: .hostedVoice)))."
            + " The blocks are \(listed(Catalogue.writtenBlockNames(exposedTo: .hostedVoice)))."
    }

    static func kindNames(of node: LayerNode) -> [String] {
        let spec = node.kind.spec
        var names = spec.writtenNames.filter { !spec.purposeNames.contains($0) } + [spec.name]
        if node.isContainer { names.append(node.kindName) }
        if let block = node.block { names += block.writtenNames }
        return names
    }

    private static func fits(_ named: String, _ node: LayerNode) -> Bool {
        let loose = node.kind.hasText ? ["text", "words", "label", "copy"] : []
        let spec = node.kind.spec
        let lists = spec.properties.filter { [.texts, .items].contains($0.type.storage) && $0.key != spec.wordsKey }
            .compactMap { property in node.content.value(of: property).map(property.words(for:)) }
        let words = [node.writtenWords, node.name ?? "", node.content.symbol ?? ""] + lists
        return VoiceNaming.fits(named, names: kindNames(of: node) + loose, words: words.joined(separator: " "))
    }

    private static func look(_ look: String) -> Look? {
        let words = LookWords.look(from: look.components(separatedBy: ","))
        return words == Look() ? nil : words
    }

    private static func length(_ written: String, of extent: CGFloat?) -> CGFloat? {
        var text = written.lowercased().trimmingCharacters(in: .whitespaces)
        if text.hasSuffix("%") {
            guard let extent, let share = Double(text.dropLast().trimmingCharacters(in: .whitespaces)), share.isFinite else { return nil }
            return (extent * CGFloat(share) / 100).rounded()
        }
        for unit in ["points", "point", "pts", "pt"] where text.hasSuffix(unit) {
            text = String(text.dropLast(unit.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        guard let value = Double(text), value.isFinite else { return nil }
        return CGFloat(value)
    }
}
