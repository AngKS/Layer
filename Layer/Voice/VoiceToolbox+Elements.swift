import CoreGraphics
import Foundation

/// Voice's element tools: adding a thing, rewording, restyling, moving, resizing, turning, duplicating and deleting
/// one, each through the store verb its control in the app uses, in the command's one step.
extension VoiceToolbox {
    // MARK: Elements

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
            // A block's name is read before a kind's: "profile header" is a block, "header" a title.
            if let block = Catalogue.block(named: kind) {
                return addBlock(block, on: host, text: text, look: look, relation: relation, target: target)
            }
            guard let kind = LookWords.kind(named: kind), kind.belongsOnScreens else { return failed(Self.cantAdd(kind)) }
            let store = model.store
            // A screen has one tab bar: asked for another, nothing is added and its own is shown (plan 4, call 18).
            if kind == .tabBar, let bar = store.tabBar(on: host.id) {
                reveal(.element(NodeRef(host: .screen(host.id), node: bar.id)), in: model)
                return noted(TabBars.refusal(screen: handles.handle(forScreen: host.id), bar: handles.handle(forNode: bar.id)))
            }
            let relation = relation.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let target = target.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            // Where it goes, worked out first, so that it is made for what it joins (spec §8): beside a thing a row,
            // column or grid on this screen places, in that; otherwise on the screen's root.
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
                // A list's words, by its rule: "Day / Week".
                node.setWords(words)
            }
            if let look { Self.look(look)?.apply(to: &node) }

            // Beside a thing a row, column or grid on this screen places: it joins that one, next to it.
            if let beside {
                let (other, placer, parent, slot, side) = beside
                guard store.add(node, to: parent, at: side == .below || side == .rightOf ? slot + 1 : slot) else {
                    return failed("That couldn't be added.")
                }
                reveal(.element(NodeRef(host: .screen(host.id), node: node.id)), in: model)
                let added = done("Added \(Self.describe(node, article: "a")) as \(handles.handle(forNode: node.id)).")
                return added + " " + done("Put \(Self.describe(node)) \(side.rawValue) \(Self.describe(other.node)) in \(placer.handle).")
            }

            // Below what is on a free root; last in a root that lays things out, which places it.
            if host.root.resolvedLayout == .free, let frame = store.newElementFrame(kind, on: host.id) { node.frame = frame }
            guard store.add(node, to: .screen(host.id)) else { return failed("That couldn't be added.") }
            reveal(.element(NodeRef(host: .screen(host.id), node: node.id)), in: model)
            let handle = handles.handle(forNode: node.id)
            let added = done("Added \(Self.describe(node, article: "a")) as \(handle).")
            // "Add an image below the title": put by the other one as it is added.
            if let relation, let target {
                return added + " " + placeElement(element: handle, relation: relation, target: target)
            }
            return added
        }
    }

    /// Places `block` on `host` in this command's one step, as one change (spec §12): its properties from the look
    /// words (`2 columns, 8`), its first words from `text`, and, beside a thing on this screen, in the column that holds
    /// that thing, before or after it (`DesignStore.blockSlot`); otherwise last on the screen, or below what a free
    /// screen shows.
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

    /// Sets a block's live properties `asked` for, as one step and one change of each (`setBlockProperty`): a gallery's
    /// columns and images, a stat row's stats. One this command has changed already is left as it is.
    ///
    /// The `rest` of the look, the words that ask for none of them, is then made as for any group (`restyleLook`) on the
    /// block as it now is, in the same step, so the images a count adds take it too: "blue, 8". Words that mean no look
    /// at all are said to be left out.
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
                // Asked for a text colour, a small model will hand the colour over as the
                // words. A colour on its own, in lower case, is taken as the words' colour.
                if let colour = Self.colourMeantAsWords(text) {
                    return styleElement(element: element, look: "text \(colour)")
                }
                // A card, row or other container shows the words of what it holds, not words of its own.
                if found.node.isContainer {
                    let what = found.node.kindName.lowercased()
                    return failed("\(handle(of: found)) is \(Self.article(for: what)) \(what), which has no words of its own.")
                }
                // Its words key: its text, or a list's words. A symbol's name isn't words to change.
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

    /// A look goes to the thing named, or, for a plain group (a free one, a row, a column, a grid or an overlay), to
    /// each thing it holds, in one step: "make these blue" with a group selected recolours what is in it. A card takes
    /// it itself (call 7).
    ///
    /// A width word (fill, fit) is about the thing named, never what it holds: "make the row full width" stretches the
    /// row. It is told where it changes nothing, rather than kept there (`widthRefusal`). So is a pin: "pin bottom" pins
    /// a row itself, and only a screen's own child, which is told why anything else can't be (`pinRefusal`).
    ///
    /// A field of the look this command has changed on the thing already is left as it is, and the rest is made: "bigger
    /// and bold" asked again as `bold, 40pt` after `32pt` still makes it bold (`repeated(_:on:)`).
    func styleElement(element: String, look: String) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                // A block's live properties come as look words too: "4 columns", "8" (spec §12), and the rest of the look
                // as for any group.
                if let block = found.node.block {
                    let live = Set(found.node.liveBlockProperties(tokens: model.store.canvas.tokens).map(\.spec.key))
                    let (asked, rest) = block.values(fromLook: look.components(separatedBy: ","), among: live)
                    if !asked.isEmpty { return restyle(found, as: block, asked, then: rest, element: element) }
                }
                return restyleLook(found, look: look)
            }
        }
    }

    /// `look` made on `found`, or each thing it holds for a plain group, as `styleElement` says.
    private func restyleLook(_ found: Found, look: String) -> String {
        guard let model else { return gone }
        guard var words = Self.look(look) else {
            return failed("I didn't understand the look “\(look)”. Try words such as blue, bold, 18pt, radius 12 or text white.")
        }
        let asked = Set(words.parts.map(Property.look))
        // A text size may be taken back the other way once. A group's own size isn't what its restyle changes.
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
        let notes = [widthNote, pinNote].compactMap { $0 }
        let refused = notes.isEmpty ? nil : notes.joined(separator: " ")
        let restyled = rest == Look() ? [] : found.node.kind == .group ? found.node.leaves.map(\.id) : [found.id]
        guard width != nil || pinned != nil || !restyled.isEmpty else {
            // Only a width or pin that changes nothing where it is, or a group that holds nothing to restyle.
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
        // What a pattern set is told as it now reads: "value 30, from 0 to 100".
        let told = restyled.contains(found.id)
            ? store.node(found.id).map { LookWords.patternWords(for: $0, keys: Set(rest.named.keys)) } ?? [] : []
        let line = done("Restyled \(Self.describe(found.node))"
            + (told.isEmpty ? "." : ": \(told.joined(separator: ", "))."))
        let leftAlone = repeats.isEmpty ? nil : leftAsTheyWereLine(repeats, of: found.node)
        return noting(leftAlone, after: noting(refused, after: line))
    }

    /// Why a pin can't hold on `found`, or nil where it can: only a screen root's own child is pinned to the bottom, and
    /// a kind that stays pinned (a tab bar) is never unpinned.
    private func pinRefusal(_ pinned: Bool, for found: Found) -> String? {
        guard pinned else {
            guard found.node.kind.spec.staysPinned else { return nil }
            let what = found.node.kindName.lowercased()
            return "\(handle(of: found)) is \(Self.article(for: what)) \(what), which always stays pinned to the bottom."
        }
        guard let store = model?.store, !store.isOnScreenItself(found.id) else { return nil }
        return "\(handle(of: found)) isn't directly on a screen, so it can't be pinned to the bottom."
    }

    /// The field of a look a property is, if it is one.
    private static func lookPart(_ property: Property) -> Look.Part? {
        if case .look(let part) = property { return part }
        return nil
    }

    /// Why a width word changes nothing on `found`, or nil where it does. Fill takes the room a row, column or grid
    /// gives, and fit is as wide as what is in it: in a free parent, which gives no room and places a leaf by its frame,
    /// only a container's fit does anything.
    private func widthRefusal(_ width: Look.Width, for found: Found) -> String? {
        guard !found.placed.isLaidOut else { return nil }
        let handle = handle(of: found)
        switch (found.node.isContainer, width) {
        case (true, .fit): return nil
        case (true, .fill): return "\(handle) isn't in a row, column or grid, so fill doesn't apply to it. To change its width, call moveElement with a width."
        case (false, _): return "\(handle) isn't in a row, column or grid, so fill and fit don't apply to it. To change its width, call moveElement with a width."
        }
    }

    /// In a free parent, a position or a size is where it goes or how big it is, in its host's points. A container goes
    /// whole, moved and resized as the Format panel's X, Y, W and H move and resize one (`DesignStore.setBox`): a size
    /// scales it in proportion. A thing a row, column, grid or overlay places is
    /// only resized by its numbers, which fixes the axes they change: a position changes nothing, and the model is
    /// told how to reorder it or take it out, which `takeOut` does through the drag rule (call 8). Under a screen's
    /// root that lays things out, there is nowhere to take it out to (F15).
    ///
    /// A position or size this command has changed on it already is left as it is, and the rest is made: "move it down
    /// and make it half as wide", asked again with a new y and the width, still halves it (`repeated(_:on:)`).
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
                // A free root's pinned child sits at the bottom whatever y it is given: only its x moves (spec §8).
                var heldNote: String?
                if placer == nil, found.node.pin != nil, given[1] != nil {
                    heldNote = "\(handle) is pinned to the bottom, so it moves only sideways. Unpin it to move it up or down."
                    given[1] = nil
                    if !given.contains(where: { $0 != nil }), let heldNote { return failed(heldNote) }
                }
                // An image that keeps a shape takes its height from its width (plan 3, call 1).
                if given[3] != nil, found.node.aspectRatio != nil, case .text(let word)? = found.node.content[.aspect] {
                    let shapeNote = "\(handle) keeps its \(word) shape, so its height follows its width. Give it a width, or make it any aspect first."
                    given[3] = nil
                    heldNote = [heldNote, shapeNote].compactMap { $0 }.joined(separator: " ")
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
                // On a screen, shares are of the screen. A loose element has no screen to share.
                let screenSize = found.screen.flatMap { model.store.device(of: $0.id)?.size }
                // Loose elements are given in canvas points and kept in points of their own.
                let scale: CGFloat = found.screen == nil ? found.placed.placement.scale : 1
                var values: [CGFloat?] = []
                for (index, written) in given.enumerated() {
                    guard let written else {
                        values.append(nil)
                        continue
                    }
                    let extent = index.isMultiple(of: 2) ? screenSize?.width : screenSize?.height
                    // Said plainly: told only that "50%" wasn't understood, a model tries
                    // some other number of its own.
                    if extent == nil, written.hasSuffix("%") {
                        return failed("That isn't on a screen, so it can't be a share of one. Give its size in points, such as 180.")
                    }
                    guard let value = Self.length(written, of: extent), index < 2 || value >= 1 else {
                        return failed("I didn't understand the size “\(written)”. Give points, such as 180, or a share of the screen, such as 50%.")
                    }
                    values.append(value / scale)
                }
                // What this command has moved or resized already is left as it is, and the rest is made
                // (`repeated(_:on:)`). A take-out goes where it is put, so it needs both of x and y.
                let properties: [Property] = [.x, .y, .width, .height]
                let asked = Set(properties.indices.filter { values[$0] != nil }.map { properties[$0] })
                // Each may be taken back the other way once, from where it was.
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
                // Its upright frame in its host's points, as the canvas and the picture have it.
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
                    // Only a take-out that changed something counts: one it is there for already doesn't.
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

    /// Takes a laid-out thing out to `frame`, by the drag rule (`DesignStore.move(_:toHostFrame:)`): onto its host's top
    /// there, or into the row, column or grid on its host that the frame's middle falls in.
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

    /// Whether the words say yes: `yes`, `true` or `y`.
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
                // The angle wins when both are given.
                guard let written = words[0] ?? words[1] else {
                    return failed("Say an angle, such as 45, or how far to turn it, such as 15.")
                }
                guard let degrees = Self.degrees(written) else {
                    return failed("I didn't understand the angle “\(written)”.")
                }
                if !repeated([.rotation], on: found.id).isEmpty { return noted(alreadyChangedLine(handle, [.rotation])) }
                // On the canvas, its containers' turns included. A laid-out child turns where it is placed, which
                // is how it is seen, as in SwiftUI.
                let target = words[0] != nil ? degrees : found.placed.degrees + degrees
                reveal(.element(found.ref), in: model)
                model.store.setCanvasAngles([found.id: target])
                recordChange([.rotation], on: found.id)
                return done("Turned \(handle) to \(Int(Rotation.shown(target)))°.")
            }
        }
    }

    /// Reads "45", "45°", "45 degrees" and "-15"; nil for anything else, including "nan".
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
                // A screen's tab bar: its copy would join it at once and be gone, so it is refused as a second one asked
                // for is, and shown (plan 4, call 18).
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

    /// A container goes with everything in it, and only by its own word: "card", "row", "group" or its name.
    func deleteElement(element: String, named: String?) -> String {
        forCommand {
            guard let model else { return gone }
            switch find(element: element) {
            case .failure(let refusal): return failed(refusal.line)
            case .success(let found):
                if let refusal = refusesToDelete() { return refusal }
                let handle = handle(of: found)
                // Only what the person named goes: see `VoiceNaming`. A handle given as the
                // name is no name at all.
                if let named, VoiceHandles.tidied(named) == nil, !Self.fits(named, found.node) {
                    return failed("There is no \(named.trimmingCharacters(in: .whitespaces)) here. That is \(Self.describe(found.node)).")
                }
                guard !found.placed.isLocked else { return failed("\(handle) is locked.") }
                model.store.delete(nodes: [found.id])
                return done("Deleted \(Self.describe(found.node)).")
            }
        }
    }

    /// The colour that new "words" really are: `blue` or `text blue`, in lower case, as a
    /// model writes a colour and not as anyone writes a label.
    private static func colourMeantAsWords(_ text: String) -> String? {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, words == words.lowercased() else { return nil }
        if words.hasPrefix("text ") { words = String(words.dropFirst(5)) }
        return ColourWords.named[words] != nil ? words : nil
    }

    /// "I can't add “<kind>”. The kinds are …. The blocks are …": the kinds and blocks hosted voice is told about, in the
    /// catalogue's order.
    static func cantAdd(_ kind: String) -> String {
        "I can't add “\(kind)”. The kinds are \(listed(Catalogue.writtenKindNames(exposedTo: .hostedVoice)))."
            + " The blocks are \(listed(Catalogue.writtenBlockNames(exposedTo: .hostedVoice)))."
    }

    /// What a person may call `node`: its kind's written names but its purpose names ("email field" says what a field
    /// is for, which the words on it are to bear out), its kind's name, and a container's name, as the Layers panel
    /// calls it, such as "row" or "card".
    static func kindNames(of node: LayerNode) -> [String] {
        let spec = node.kind.spec
        var names = spec.writtenNames.filter { !spec.purposeNames.contains($0) } + [spec.name]
        if node.isContainer { names.append(node.kindName) }
        // A block goes by its block's names too: "the gallery".
        if let block = node.block { names += block.writtenNames }
        return names
    }

    /// Whether what the person called something fits a node: by what its kind is
    /// called, by the words on it, or by its own name. A container goes by what the Layers
    /// panel calls it too, such as "row" or "card", and by its own name, never by the
    /// words of what it holds: "delete the Wi-Fi" isn't the row.
    ///
    /// The words on it are those the canvas picture shows: its words (`writtenWords`), a segmented control's segments and
    /// a tab bar's tabs among them, and each of its other lists, a picker menu's options.
    private static func fits(_ named: String, _ node: LayerNode) -> Bool {
        // Anything with words on it can be called "the text".
        let loose = node.kind.hasText ? ["text", "words", "label", "copy"] : []
        let spec = node.kind.spec
        let lists = spec.properties.filter { [.texts, .items].contains($0.type.storage) && $0.key != spec.wordsKey }
            .compactMap { property in node.content.value(of: property).map(property.words(for:)) }
        let words = [node.writtenWords, node.name ?? "", node.content.symbol ?? ""] + lists
        return VoiceNaming.fits(named, names: kindNames(of: node) + loose, words: words.joined(separator: " "))
    }

    /// The look some words describe; nil if none of them meant anything.
    private static func look(_ look: String) -> Look? {
        let words = LookWords.look(from: look.components(separatedBy: ","))
        return words == Look() ? nil : words
    }

    /// A length as written: points (`180`, `44pt`) or a share of `extent` (`50%`).
    private static func length(_ written: String, of extent: CGFloat?) -> CGFloat? {
        var text = written.lowercased().trimmingCharacters(in: .whitespaces)
        // "nan" and "inf" read as numbers. A frame with either in it can't be laid out.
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
