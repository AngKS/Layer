# Component catalogue, plan 3 of 6: form. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A screen gets the form the user's screenshot lacked. A child of a screen's root can be pinned to the bottom, on a laid-out root and on a free one. An image can keep a shape (square, 4:3, 16:9, 3:4) as its width changes. A leaf added to a row, column or grid is sized as a generated one is, and text there is aligned by its container, in generated screens as well as added ones.

**Architecture:**
- `pin` is a new optional node field, written as the flat key `pin`. `TreeRules` keeps it to a screen root's own children. The layout engine gives pinned children of a column root a zone at the bottom of its content box. `TreeRules` places a free root's pinned children above the device's bottom safe area and margin. The code writes pinned children in `.safeAreaInset(edge: .bottom)`.
- `aspect` is an image property made with plan 1's machinery: a `.choice` held in `content.others`, read and written by look words, the outline, the canvas picture, the Format panel and A2UI as every property is. The engine sets an image's height from its width; the code writes the image's box with `.aspectRatio`.
- `LayerNode.standard(_:in:symbol:)` is how every add path makes a leaf. Inside a laid-out parent it takes the generated sizing and, for text, the container's alignment. The outline and the A2UI importer give text the same alignment when they build a tree.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI (the Format panel and the canvas drag only), Swift Testing, XCUITest, XcodeGen, the official A2UI Swift package.

**Spec:** `docs/superpowers/specs/2026-11-30-component-catalogue-design.md`. Read Intent (the user's screenshot), Where things stand ("Adding a leaf", "Pinning"), Goals 5 and 6, the Anti-goals, §4 ("Aspect ratio"), §8 in full, the Edge cases on pins and devices, Verification 2 and 7, and My calls 9, 10, 11 and 18. Then read plan 1 (`docs/superpowers/plans/2026-11-30-component-catalogue-1-properties.md`): its calls, its Global Constraints and every Interfaces block. This plan uses its names as they are.

**Starts when:** plan 1 is in. Plan 3 may run alongside plan 2. Run alone, it continues `feature/component-catalogue`. Run at the same time as plan 2, it goes in its own worktree on `feature/component-catalogue-form`, branched from plan 1's last commit, and merges into `feature/component-catalogue` when it ends. Whichever of plans 2 and 3 merges second resolves what "Beside plan 2" lists.

## Calls made in this plan

"Ruling" marks a call where this plan does something the spec says otherwise, or doesn't say. Each is copied into the ledger's Rulings.

1. **Ruling: an image with an aspect always has its shape.** §4 sets the height from the width "when the width is fill or fit". Here, in a row, column, grid or overlay the height is always width ÷ ratio, whatever the sizing says. In a free container (a sketched screen's root, a free group) and loose on the canvas, the layout keeps the height at width ÷ ratio as well.
   - Why: a width resized by hand becomes fixed (`DesignStore+Canvas.swift:267`), which would drop the shape the moment the width changed. On a sketched screen nothing is fill or fit, so the property would be silently ignored (anti-goal).
   - So its height isn't its own while it has an aspect. The panel disables its height control, and voice refuses a height for it.
2. **Ruling: the code writes `.aspectRatio(<ratio>, contentMode: .fit)` on the image's box, and the picture fills the box.** The full chain is `.scaledToFill()`, a frame that takes any size, `.aspectRatio(…, contentMode: .fit)`, then `.clipShape`. §4 says `contentMode: .fill`.
   - Why: a `VStack` offers a child more height than width ÷ ratio, and `.fill` on the box then overflows the column sideways. On the image itself, a ratio stretches the picture.
   - What §4 means still holds: the box has the shape, and the picture fills it.
   - The aspect is written only where the engine lays the image out (a laid-out parent). On a free root the image's frame already has the shape, and it is written as any frame is.
3. **Ruling: text alignment is written when the text is made, not worked out from its parent when it is drawn.** §8: "Text in a laid-out container takes its alignment from the container's cross alignment". Here `style.textAlignment` is set when the outline, the A2UI importer or an add path makes the text, which are the places §8 names.
   - Why: a file written today opens as it did (anti-goal), and sketched text is untouched by construction. The canvas and the code read a stored value, as now, so the canvas drawing doesn't change while plan 2 rewrites it.
   - Cost: changing a container's alignment later doesn't re-align text already in it.
4. **Pins are kept by `TreeRules`.** §8 says "the validator removes `pin`". `TreeRules` runs after every change, undo, redo, read and generation. So a pinned child that is grouped, dropped into a card, pasted or taken to the canvas loses its pin, however it got there.
5. **Pinned children come after the others** among a root's children, each group keeping its own order. So a column's order is its order on screen, which the drag's insertion lines and the outline's reading order rely on. On a free root, a pinned bar is drawn in front.
6. **Spacing.** A laid-out root uses its own spacing between pins, and between its content and the pins. On a free root, pins stack `tokens.spacing(nearest: 12)` apart (12 with Layer's tokens).
7. **Ruling: on a laid-out root too, dragging a pinned child up by more than its own height unpins it.** §8 gives this rule for free roots only.
   - Here a pinned child lifted out of a column screen that far lands unpinned, in the slot its line shows. Lifted less, it stays pinned, and only its order among the pins can change.
   - A kind with `ComponentSpec.staysPinned` never comes loose. The field is added here, and no kind sets it until plan 4's tab bar.
8. **While a pinned child of a free root is dragged and still pinned, no row, column or grid takes it.** It shows no insertion line, and it lands on its root.
9. **A pinned child is never arranged:** `isArrangeable` is false for it, so the structure pass and Tidy leave it alone.
10. **A row gives its text leading alignment. A grid or an overlay gives its horizontal alignment.** §8 maps a column's cross alignment only; a row's cross axis is vertical.
11. **Layer's own A2UI keeps its alignment.** A node whose Layer look carried a `style` keeps that style's alignment, including none. Only other renderers' components are aligned by their container. So exporting and importing a Layer design changes nothing.
12. **A photo keeps its shape.** `AppModel.addImage` (from Photos or a drop) and Image Playground keep the frame their picture gives. Only leaves made from the catalogue take the generated sizing.
13. **A property beyond the seven slots, set to its default, is held as nothing.** So `none` is never written, and an image set back to none saves as one never set.
14. **The words.**
    - Pin: `pin bottom`, `pin to bottom`, `pin to the bottom`, `pin`, `pinned`, `pinned to bottom`, `pinned to the bottom`. Unpin: `unpin`, `unpinned`, `not pinned`.
    - The canvas picture marks a pinned node `[pinned]`.
    - Aspect: `square` and `1:1`; `4:3`; `16:9`; `3:4`. None: `any aspect`, `free aspect`. The first word of each is the one written.
15. **The outline doesn't pin.** A top-level line with `[pin bottom]` goes into a section like any line, and the rules take the pin off. Generation pins through plan 4's tab bar and plan 5's bottom action bar.
16. **Siri's descriptions stay as they are.** The pin and aspect words work in Siri's Look parameters, since `LookWords` is shared. Voice's `styleElement` guide names them, as §12 asks. If plan 2's literal tests are in, they decide which words a literal must list.
17. **Get Design Layout and A2UI carry both.** Get Design Layout adds `"pin": "bottom"` and `"aspect"` when present; the keys are additive, so the published goldens don't change. A2UI carries the pin in Layer's look, and the aspect among Layer's look's content (plan 1's `propertiesObject`). No Basic Catalog field holds either.
18. **A free root's pins are placed by `TreeRules`, after the engine.** A free root has no padding, so the engine can't know its safe area. A laid-out root's pins are the engine's, inside its content box.
19. **Layout reads the aspect only from a node that holds a property beyond the slots.** `LayerNode.aspectRatio` returns at once when `content.others` is empty. This keeps plan 1's rule that layout looks no key up on the hot path.
20. **Duplicating or pasting a pinned child keeps its pin** when it lands as a root's own child. Two pinned buttons stack.

## Global Constraints

- **Platform:** iPadOS 27, Swift 6 strict concurrency, Swift Testing (`@Suite`, `@Test`, `#expect`, `#require`). Run `xcodegen generate` after adding files, and commit `Layer.xcodeproj/project.pbxproj` with the task.
- **macOS builds:** `Layer/Tree/` and `Layer/Components/` have no UIKit and no SwiftUI. The new `Layer/Tree/Pinning.swift`, `Layer/Tree/LayerNode+Form.swift` and `Layer/Components/PropertySpec+Aspect.swift` are picked up by both harnesses' globs.
- **Type names:** `LayerNode.Pin` is nested. `Pinning` is top level and clashes with nothing in SwiftUI.
- **Every `xcodebuild` command** passes `-skipPackagePluginValidation`.
- **The file:**
  - It stays version 4, encoded with `.sortedKeys`.
  - A design with no pin and no aspect is written as the same bytes (plan 1's `Goldens/Encoded/encoded-*.json`).
  - `pin` and `aspect` are written only when held. An older build keeps either in `UnknownKeys` and writes it back. It lays a pinned node out as an ordinary last child and an image at its frame: it loses the form, not the content.
- **Goldens stay byte for byte, through every task:**
  - `ComponentKinds.txt` until Task 10, which re-records exactly three lines (call 3);
  - `Goldens/Code/*.swift.txt`, with `sketch-structure.swift.txt` frozen;
  - `DesignLayout-*.json`, `SketchReadings.txt`, and plan 1's `encoded-*.json`, `A2UI-kinds.jsonl` and `CanvasPicture-kinds.txt`.
  - This plan's own `Goldens/Code/form-structure.swift.txt` is recorded in Task 3 and extended in Task 8.
- **The canvas:** `NodeViewTests`' pixel tests pass unchanged. The build counters stay as `NodeViewTests` and `CanvasNeverLowersTests` pin them. Nothing here changes `PhoneScreenView` or `NodeView`.
- **Hot paths:** plan 1's rule stands: nothing in layout, measuring or a node view's equality looks a key up in a dictionary, except `aspectRatio` on a node whose `content.others` isn't empty (call 19).
- **Budgets (Task 11):**
  - A simple layout update's p95 stays under 16 ms.
  - The large-design drag frame shows no measurable regression: each median p50 within 5% of the baseline's, or within the baseline's own run-to-run spread if that is wider, measured in the same hour.
  - Timed runs happen only while no other `xcodebuild` runs and the 1-minute load is under 20.
- **Visible changes** are only the deliberate ones: pins, aspects, and the two fixes in Tasks 9 and 10.
- **Green after every task:** the app builds, the full unit suite passes, and the UI tests the task names pass. Never run the full UI suite: the controller runs it once per merge.
- **Test commands.** `<Suite>` is the `@Suite` struct's name:

  ```
  xcodebuild test -project Layer.xcodeproj -scheme Layer -testPlan CI \
    -destination "platform=iOS Simulator,name=Layer iPad Pro 11 (catalogue)" \
    -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" \
    -skipPackagePluginValidation -only-testing:LayerTests/<Suite>
  ```

  - The full unit suite is the same command without `-only-testing`.
  - A UI test is the same command with `-testPlan Layer -only-testing:LayerUITests/<Class>/<test>`.
  - The benchmarks are the same command with `TEST_RUNNER_LAYER_BENCHMARK=1` in front.
  - A run that executes 0 tests counts as a failure.
  - Run alongside plan 2, this plan uses the simulator `Layer iPad Pro 11 (catalogue form)` and DerivedData `Layer-component-catalogue-form` instead. Make the simulator as plan 1's was, and delete both when the plan ends.
- **The test-fallout policy.** A test written before this plan may be changed only if it:
  - (e) classes `LayerNode`'s fields (`SkippedWorkTests`, `TreeRevertTests`). `pin` is classed as read by layout and is reverted. `content.others` moves to read by layout (plan 1's seam). `SkippedWorkTests.design()` gains the nodes the new `Field` cases change.
  - (f) asserts what a leaf added to a row, column, grid or overlay by the Library, voice, typed edits or Siri is sized as, or what a generated, imported or added text's alignment is, as they were before the two fixes (Tasks 9 and 10). Each such change goes in the ledger with the test's name and the old and new values, and the new value is what §8 says.
  - (g) lists every kind's properties, keys, look words or Format panel controls as plan 1 left them (`PropertySpecTests`, `PropertyLookWordsTests`, `PropertyControlTests`). The image's `aspect` joins them.

  Plan 1's clauses (a) to (d) don't carry over. Every other failure is a bug to fix, not a test to change.
- **The ledger** is `.superpowers/sdd/component-catalogue/progress.md`, under a "Plan 3" heading. Each task adds a line to the Log, and the Rulings above go under Rulings.
- **Commits:** plain sentences in the repo's style, no prefixes. `git add` the task's files by name.

## Review Focus

1. **A pin that arrives where it can't hold:** inside a card (by grouping, a drop or a paste), on the open canvas, or on a nested node from a file or A2UI. It is removed, and never drawn or written as pinned there. Owned by Task 1: `aPinOffTheScreenRootIsRemoved`.
2. **Pinned children taller than the room:** a tall card pinned on a phone, or many pins. Nothing traps, every frame is finite, the overflow is reported as today's overflow is, and the last pinned child still ends at the bottom. Owned by Task 2: `pinnedChildrenTallerThanTheScreenOverflowWithoutTrapping`.
3. **Undo and redo of a pin**, which also moves the child to the end of its root: undo puts it back in its place, unpinned. Owned by Task 1: `undoOfAPinPutsItBackInItsPlace`.
4. **An aspect on odd input:** an image 0 wide, a turned image, an aspect key on a text from a hand-edited file, a ratio word this build doesn't know. No frame is ever bad. An aspect on another kind is ignored. An unknown word keeps the node whole as an unread child. Owned by Task 7: `anAspectNeverMakesABadFrame`, `anAspectIsAFlatKeyOfTheImage`.
5. **A screen changed to another device** with pins and aspects: a pinned child sits at the new device's bottom, and an image's height comes from its new width. Owned by Task 2: `aPinnedChildFollowsItsScreenToAnotherDevice`; Task 7: `anAspectCarriesToAnotherDevice`.

## File Structure

New files:
- `Layer/Tree/Pinning.swift`: the pin rules. What `TreeRules` keeps (Task 1), the free root's placement (Task 2), and when a drag takes a pin off (Task 6).
- `Layer/Tree/LayerNode+Form.swift`: `aspectRatio` and `frameKeptToItsAspect` (Task 7); `textAlignmentForChildren` and `alignTextWithContainers(leaving:)` (Task 10).
- `Layer/Components/PropertySpec+Aspect.swift`: `PropertyKey.aspect`, `PropertySpec.aspect` and `ratio(ofAspect:)` (Task 7).
- Tests, one suite each in `LayerTests/<Suite>.swift`: `PinTests`, `PinLayoutTests`, `FormCodeTests`, `PinWordsTests`, `PinSurfacesTests`, `PinnedDragTests`, `AspectTests`, `AspectSurfacesTests`, `AddedLeafTests`, `TextAlignmentTests`, `FormBenchmarkTests`.
- The golden `LayerTests/Goldens/Code/form-structure.swift.txt`.

Changed files are listed in each task.

## Beside plan 2

Plan 2 (recipes) may be written into the same code at the same time. This plan keeps out of the leaf bodies (`SwiftUICodeGenerator+Leaves.swift`), `PhoneScreenView` and `NodeView`, and out of `NaturalSize`'s per-kind switches.

**What plan 2's printer must carry:**
- The frames a writer passes for an image go after `.scaledToFill()` and before `.clipShape(…)`, where `picture(_:frames:)` puts them today. With an aspect, `sizingFrames` passes:
  1. `.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)`;
  2. `.aspectRatio(<ratio>, contentMode: .fit)`;
  3. then any width frame.
- Plan 2 leaves `aspectRatio` to this plan as a recipe modifier (its call 3, and the seams of its printer and view types). This plan writes it in `sizingFrames` instead.
  - Why: in both plans `sizingFrames` gives the laid-out writer its frames, and the box takes its shape only where the engine lays the image out. On a free root the frame already has the shape.
  - So this plan adds no recipe modifier and no printer case. The canvas needs none either, because the engine gives the frame.
  - Plan 2's `RecipeAgreementTests` sees an aspect change on neither side, which its rule accepts.
  - If a recipe ever binds `aspectRatio` to `.property(.aspect)`, drop `sizingFrames`' line so the code holds one. `form-structure.swift.txt` and `check-generated-swiftui.sh` are the check.
- Text alignment is the node's stored `style.textAlignment`, read through `resolvedTextAlignment` as now. Plan 3 only stores it.
- Pinned children are written through `childLines` like any child. The printer needs nothing new for them.

**Files both plans change; the second to merge reconciles them:**
- `Layer/Components/Catalogue.swift`: the image's `properties` gains `.aspect`, and title, body and text gain `alignsWithItsContainer: true`. If plan 2 has moved the entries to `Layer/Components/Kinds/`, these lines go there.
- `Layer/Components/ComponentSpec.swift`: two new fields here; plan 2 adds its own.
- `Layer/Code/SwiftUICodeGenerator.swift`: here `columnScreen`, `block(of:)`, `roomLeft` and `sizingFrames`. `Layer/Code/SwiftUICodeGenerator+Inference.swift`: here `freeScreen`.
- `Layer/Tree/LayoutEngine.swift`: here heights, `settle`, `placeStack` and `laysOutAlike`; plan 2 turns the word-too-wide inset into a field.
- `NaturalSize.defaultSizing(for:)`: plan 2 leaves it as it is, for `settleAsNew(in:)` to call.
- `Layer/Voice/VoiceTools.swift` (the `styleElement` look guide) and `Layer/Intents/ElementIntents.swift` (`AddElementIntent.perform`), where plan 2's literal tests may also read.

After the merge, the second plan runs the full unit suite, every golden, and `check-generated-swiftui.sh`.

---

### Task 1: The pin field, its file form and the rules that keep it

**Files:**
- Modify: `Layer/Tree/LayerNode.swift` (`Pin`; `var pin: Pin?` after `scale`)
- Modify: `Layer/Tree/LayerNode+Coding.swift` (`pin` among the node's own `CodingKeys`, read with `decodeIfPresent`, written with `encodeIfPresent`)
- Modify: `Layer/Tree/TreeRevert.swift:41-78` (`visitor.visit("pin", \.pin)` after `scale`)
- Create: `Layer/Tree/Pinning.swift`
- Modify: `Layer/Tree/TreeRules.swift:7-25` (rule 6 in the header), `:39-54` (`apply` calls the pin rules on the screens and canvas nodes it looks at)
- Modify: `Layer/Tree/SketchIntent+Making.swift:27-33` (`isArrangeable` is false for a pinned node)
- Modify: `Layer/Tree/LayoutEngine.swift:557-565` (`laysOutAlike` compares `pin`)
- Modify (clause e): `LayerTests/SkippedWorkTests.swift:186-235`. Add `"pin"` to `readByLayout`, to the fields list after `"scale"`, and to `changes()` as `{ $0.pin = .bottom }`.
- Modify (clause e): `LayerTests/TreeRevertTests.swift`. Set `full.pin = .bottom`, and add the change `"pin": { $0.pin = nil }`.
- Test: `LayerTests/PinTests.swift`

**Interfaces:**
- Consumes: plan 1's `LayerNode.ownKeys` and the node coding as plan 1 left it.
- Produces:
  ```swift
  extension LayerNode {
      /// Where a screen root's own child is held, whatever else is on the screen (spec §8).
      enum Pin: String, Sendable, Codable, CaseIterable { case bottom }
  }
  // LayerNode: var pin: Pin?   (declared after `scale`; flat key "pin"; nil is left out)

  enum Pinning {
      /// A screen's root kept to the pin rules: the root's own pin, and any below its own children, removed; the pinned
      /// children after the others, each group in its order (call 5). Unread children keep their indices. Idempotent.
      static func keepToScreenRoot(_ root: inout LayerNode)
      /// Every pin in `node` and below it removed: nothing on the open canvas is pinned.
      static func unpinAll(_ node: inout LayerNode)
  }
  ```
- `TreeRules.apply` runs `keepToScreenRoot` on each screen it looks at (where it runs `tidyInside` now). It runs `unpinAll` on each canvas top-level node it doesn't keep.
- Seam: plan 4 moves a tab bar found anywhere else to the end of its root, pinned, in `keepToScreenRoot`.

- [ ] **Step 1: Write the failing tests** in `PinTests` (`@Suite struct PinTests`, `@MainActor`):
  - `aPinIsWrittenAsAFlatKeyAndReadBack`: a button with `pin = .bottom` encodes `"pin":"bottom"` and decodes equal. One without a pin has no `"pin"` key. `LayerNode.ownKeys.contains("pin")`.
  - `aPinThisBuildDoesntKnowKeepsTheNodeWhole`: a group whose children are `[text, {"id":…,"kind":"button","pin":"top"}]` decodes to one child and one `UnreadChild` at index 1. Its encoding contains `"pin":"top"`.
  - `aPinOffTheScreenRootIsRemoved` (Review Focus 1), after `TreeRules.apply(to:after: nil)`:
    - a pinned button inside a card on a screen has no pin;
    - so does a pinned root, a pinned canvas top-level text, and a pinned text inside a canvas group;
    - a pinned root child keeps its pin.
  - `pinnedChildrenComeLast`: root children `[A pinned, B, C pinned, D]` become `[B, D, A, C]`. Applying the rules again changes nothing. A root with an unread child at index 1 keeps it at index 1.
  - `undoOfAPinPutsItBackInItsPlace` (Review Focus 3): a store with an iPhone screen whose root is a column of `[A, B, C]`.
    - `store.update(B) { $0.pin = .bottom }` gives the order `[A, C, B]`, B pinned.
    - Undo gives `[A, B, C]`, B unpinned. Redo gives `[A, C, B]` pinned again.
  - `aPinnedChildIsNeverArranged`: a free root's text, pinned, has `isArrangeable == false`; unpinned, `true`.

- [ ] **Step 2: Run them.** Run `PinTests`. Expected: FAIL to build (`LayerNode.Pin` doesn't exist).

- [ ] **Step 3: Implement the field, its coding, its revert, `Pinning`, the rules, `isArrangeable` and `laysOutAlike`.** Class `pin` in the two test files as Files says.

- [ ] **Step 4: Run them.** Run `PinTests`, `PropertyGoldenTests`, `PropertyStoreTests`, `LayerNodeTests`, `TreeContentTests`, `TreeRevertTests`, `SkippedWorkTests`, `TreeRulesTests` and `StructureInferenceTests`, then the full unit suite. Expected: PASS, with every encoded golden byte for byte. Then run `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check`. Expected: both build.

- [ ] **Step 5: Commit.** Message: `A child of a screen's root can be pinned to the bottom: a new flat key an older build keeps, kept by the rules to a root's own children and after the others, undone in its place, and never arranged by the structure pass`

---

### Task 2: Pinned children laid out on both kinds of root

**Files:**
- Modify: `Layer/Tree/LayoutEngine.swift:89-125` (`place`: a column whose visible children include pinned ones), `:347-372` (`placeStack` is used for the rest)
- Modify: `Layer/Tree/Pinning.swift` (`bottom(on:)`, `spacingOnAFreeRoot(_:)`, `placeOnFreeRoot(_:bottom:spacing:)`)
- Modify: `Layer/Tree/TreeRules.swift:351-364` (a free root's pins placed after the engine lays the screen out)
- Modify: `Layer/Model/DesignStore+NewElement.swift:13` (a new leaf goes below the visible children that aren't pinned)
- Modify (clause e): `LayerTests/SkippedWorkTests.swift`. `IDs` gains `heading`, the column screen's title. `Field` gains `pinInAColumn` (`store.update(ids.heading) { $0.pin = .bottom }`) and `pinOnAFreeRoot` (`store.update(ids.card) { $0.pin = .bottom }`), both moving.
- Test: `LayerTests/PinLayoutTests.swift`

**Interfaces:**
- Consumes: `LayerNode.pin`, `Pinning` (Task 1).
- Produces:
  ```swift
  extension Pinning {
      /// The line a free root's pinned children sit on: the device's height less its bottom safe area and margin.
      static func bottom(on device: DeviceFrame) -> CGFloat
      /// How far apart a free root's pinned children are: `tokens.spacing(nearest: 12)` (call 6).
      static func spacingOnAFreeRoot(_ tokens: DesignTokens) -> CGFloat
      /// A free root's visible pinned children, each keeping its x and size, stacked upward from `bottom` in their
      /// order, the last lowest, `spacing` apart, on whole points. Nothing else moves.
      static func placeOnFreeRoot(_ root: inout LayerNode, bottom: CGFloat, spacing: CGFloat)
  }
  ```
- The engine's rule, for a vertical stack whose visible children include pinned ones (after Task 1 only a screen root's can be):

  ```
  pinned = visible children with a pin, in order; others = the rest
  sizes  = stackSizes(pinned, stack, width: box.width, height: nil)   // a pinned child that fills its height fits
  zone   = sum of their heights + gaps(spacing, pinned.count)
  room   = box, its height max(0, box.height - zone - (others.isEmpty ? 0 : gap(spacing)))
  others: placeStack(others, stack, in: room)                        // justify and fill share only the room
  pinned: from box.maxY - zone downward, gap(spacing) apart, across as placeStack places them
  overflows = others overflow room, or zone > box.height + slack
  ```
- `TreeRules.layOut` runs `placeOnFreeRoot(&root, bottom: bottom(on: device), spacing: spacingOnAFreeRoot(tokens))` after `LayoutEngine.layOut` for a screen whose root is free. A screen it skips is already placed.

- [ ] **Step 1: Write the failing tests** in `PinLayoutTests` (`@Suite struct PinLayoutTests`, `@MainActor`). Each lays out with `TreeRules.apply` on iPhone screens: 393 × 852, safe areas 59 and 34, margin 20, so a column root's content box is (20, 79, 353, 719) and its bottom is 798.
  - `aPinnedChildSitsAtTheBottomOfAColumnScreen`: a column root (spacing 24, start) holds a fitting title and a pinned button that fills across and fits down. The button is (20, 748, 353, 50), and the title's minY is 79.
  - `severalPinnedChildrenStackUpwardInOrder`: `[title, A pinned (button), B pinned (text field, 48 tall)]`. Then `B.maxY == 798` and `A.maxY == B.minY - 24`.
  - `theOthersShareTheRoomAboveThePins`:
    - with justify `.spaceBetween`, `[title, body, button pinned]` puts the body's maxY at `748 - 24`;
    - a card that fills its height among the others ends at `748 - 24` too.
  - `aPinnedChildKeepsTheRootsSides`:
    - with alignment `.fill`, a pinned fitting text is at x 20 and 353 wide;
    - on a `macbook-air` screen, a pinned button's x and width are those of the column's content box.
  - `aPinnedChildOnAFreeRootSitsAboveTheBottom`: a free root holds an image at (20, 100, 353, 200) and a pinned button at (40, 300, 200, 50). The button is at (40, 748, 200, 50), and the image hasn't moved.
  - `severalPinnedOnAFreeRootStackUpward`: A (50 tall) then B (44 tall), both pinned. `B.maxY == 798` and `A.maxY == B.minY - 12`.
  - `aHiddenPinnedChildTakesNoRoom`: hiding B leaves `A.maxY == 798`, on both kinds of root.
  - `pinnedChildrenTallerThanTheScreenOverflowWithoutTrapping` (Review Focus 2):
    - a column root with a pinned card fixed at 900 tall has every frame finite and the card's maxY at 798;
    - `TreeRules.apply`'s diagnostics include `.overflow` for the root;
    - on a free root, the same card's frame is finite and its maxY is 798.
  - `aPinnedChildFollowsItsScreenToAnotherDevice` (Review Focus 5): for a free screen and a column screen, each with a pinned button, `store.setDevice(of:to: "ipad")`. The button keeps its pin, and its maxY is `Pinning.bottom(on: <the iPad frame>)`.
  - `aNewElementGoesBelowWhatIsThereNotBelowThePins`: a free root holds a title at (20, 100, 228, 40) and a pinned button. `store.newElementFrame(.text, on:)` has its minY at or below the title's maxY (140) and its maxY above the button's minY (748).

- [ ] **Step 2: Run them.** Run `PinLayoutTests`. Expected: FAIL (the button stays where it was put).

- [ ] **Step 3: Implement the engine's pinned zone, `placeOnFreeRoot`, the call in `TreeRules` and `newElementFrame`.** Add the two `Field` cases and `IDs.heading`.

- [ ] **Step 4: Run them.** Run `PinLayoutTests`, `PinTests`, `SkippedWorkTests`, `LayoutEngineTests`, `TreeRulesTests`, `DeviceReflowTests` and `ComponentCatalogueTests`, then the full unit suite. Expected: PASS, with `ComponentKinds.txt` unchanged.

- [ ] **Step 5: Commit.** Message: `Pinned children sit at the bottom: a column screen lays its other children out in the room above them, a free screen sets only their y above the safe area and margin, several stack upward in order, and they follow their screen to another device`

---

### Task 3: Pinned children written in a bottom inset

**Files:**
- Modify: `Layer/Code/SwiftUICodeGenerator.swift:172-188` (`columnScreen`), `:207-282` (`block(of:)` and `stackBlock` leave pinned children out), `:285-292` (`roomLeft`)
- Modify: `Layer/Code/SwiftUICodeGenerator+Inference.swift:62-66` (`freeScreen`)
- Modify: `LayerTests/GeneratedCodeExportTests.swift:112-157` (three designs: `pinned-in-a-column`, `pinned-on-a-free-root`, `pinned-on-each-device`, the last on the three families' devices)
- Create: `LayerTests/FormCodeTests.swift`, `LayerTests/Goldens/Code/form-structure.swift.txt` (recorded)

**Interfaces:**
- Consumes: `LayerNode.pin`, `Pinning.spacingOnAFreeRoot(_:)` (Tasks 1, 2).
- Produces (for plan 4's `TabView`, which takes the tab bar out of the inset):
  ```swift
  extension SwiftUICodeGenerator.ScreenWriter {
      /// The root's pinned children the code writes, in order.
      func pinned(of root: LayerNode) -> [LayerNode]
      /// `.safeAreaInset(edge: .bottom, spacing: <spacing>) { … }` holding `pinned`, as the two screens below write it.
      mutating func pinnedInset(_ pinned: [LayerNode], spacing: CGFloat, inColumn: Bool) -> [String]
  }
  ```
- What the code is. Without a pin, nothing changes.
  - **A column screen**:
    - The root's `VStack` holds the other children.
    - Its `.padding(<margin>)` becomes `.padding([.top, .horizontal], <margin>)`.
    - After `.frame(maxHeight: .infinity, alignment: .top)` comes `.safeAreaInset(edge: .bottom, spacing: <root spacing>)`. It holds a `VStack` with the root's alignment and spacing and the pinned children's `childLines`, then `.padding([.horizontal, .bottom], <margin>)`, then the content's across and widest-column frames in the content's order.
    - `roomLeft` for the root is the content box's height, less the pinned zone and one spacing, less the others' heights and their gaps. So the `Spacer()`s match the engine's room.
  - **A free screen**:
    - The inference leaves the pinned children out of `items(of: screen.root)`.
    - Then `.safeAreaInset(edge: .bottom, spacing: 0)` holds a `VStack(alignment: .leading, spacing: <spacingOnAFreeRoot>)` of the pinned children.
    - A leaf is written by `inferredLeaf(_, margin: 0, contentWidth: <screen width>, screenWidth: <screen width>)`, so it sits at its x from the screen's edge. A container is written by `container(_, frames: framesInFreeParent(_), …)` with the same placement.
    - The stack takes `.frame(maxWidth: .infinity, alignment: .leading)` and `.padding(.bottom, <margin>)`.
  - **Exact** writes a pinned child at its laid-out frame, like any node.
- Spacings and margins are written as the generator writes any spacing or margin (its token names).

- [ ] **Step 1: Write the failing tests** in `FormCodeTests` (`@Suite struct FormCodeTests`). Build designs with `SwiftUIExportTests`' builders, laid out by `TreeRules.apply`.
  - `aColumnScreensPinsAreWrittenInABottomInset`: a column root (spacing 24) holds `[title "Checkout", body]` and a pinned button "Pay".
    - The code contains `.safeAreaInset(edge: .bottom, spacing: 24) {` after `.frame(maxHeight: .infinity, alignment: .top)`.
    - `Text("Pay")` is inside the inset, not in the root's first `VStack`.
    - The content's padding line is `.padding([.top, .horizontal], …)`.
  - `aFreeScreensPinsAreWrittenInABottomInset`: a free root holds a title, plus a pinned button at x 40 and 200 wide. The inset is `.safeAreaInset(edge: .bottom, spacing: 0) {`, holding `.padding(.leading, 40)`, and the title isn't in it.
  - `theRoomAboveThePinsDecidesTheSpacers`: a column root with justify `.end` and a pin writes `Spacer()` before its first child. With justify `.start`, it writes none.
  - `exactPositionsWriteAPinnedChildWhereItIsLaidOut`: with `CodeSettings(layout: .absolute)`, the pinned button of the first test is written with `.offset(x: 20, y: 748)`.
  - `theFormGoldenIsWhatIsWritten`: writes `form-structure.swift`, the code of every screen of `FormCodeTests.formDesign()` joined as `SwiftUIExportTests` joins them. It equals `Goldens/Code/form-structure.swift.txt`. With `LAYER_RECORD_CODE` set, it writes the file into that folder and returns.
    - `formDesign()` has three iPhone screens and one `macbook-air` screen:
      - "Pinned Column": a column (spacing 24) of a title, a body and an image, pinned below them a row (spacing 12) of a bordered "Back" and a filled "Pay" button, each filling across, then a pinned text "Secure payment";
      - "Pinned Free": a free root with a title, an image, a pinned button "Continue" (20, any y, 353, 50) and a pinned centred text "Terms", 100 wide;
      - "Pinned Desktop": a column with a title and a pinned button;
      - Task 8 adds "Aspect".

- [ ] **Step 2: Run them.** Run `FormCodeTests`. Expected: FAIL (no inset is written, and there is no golden).

- [ ] **Step 3: Implement the two screens' insets, `block(of:)` and `roomLeft`.**

- [ ] **Step 4: Record and read the golden.** Run `FormCodeTests` with `TEST_RUNNER_LAYER_RECORD_CODE="<a folder>"`, copy `form-structure.swift.txt` into `LayerTests/Goldens/Code/`, and run `xcodegen generate`. Read it once: each screen's pinned children are in its inset, in order, and its other children aren't.

- [ ] **Step 5: Run them.** Run `FormCodeTests` and `SwiftUIExportTests`, then the full unit suite. Expected: PASS, with every existing code golden byte for byte. Then run `LAYER_SIMULATOR="Layer iPad Pro 11 (catalogue)" LAYER_DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" scripts/check-generated-swiftui.sh`. Expected: `N files typecheck`, exit 0.

- [ ] **Step 6: Commit.** Message: `The code writes pinned children in a bottom safe area inset: on a column screen with its alignment, spacing and margins, the content padded to leave the same room as the canvas; on a free screen each at its x; exact positions as laid out`

---

### Task 4: Pinning by words: look words, voice and the canvas picture

**Files:**
- Modify: `Layer/Tree/LookWords.swift` (`Look.pinned`, `Look.Part.pin`; the pin words read after `no shadow`; `apply`, `parts` and `without(_:)`; `withoutNumbers` keeps `pinned`)
- Modify: `Layer/Model/DesignStore+Tree.swift` (`isOnScreenItself(_:)`)
- Modify: `Layer/Voice/VoiceToolbox+Elements.swift:98-137` (`styleElement` treats `pinned` as it treats `width`), `:167` onward (`moveElement`'s y on a pinned child)
- Modify: `Layer/Voice/VoiceToolbox.swift` (`words(for:)`: `.look(.pin)` is said "pin")
- Modify: `Layer/Voice/VoiceTools.swift:274` (the look guide ends `…, left, centre, right (text alignment), pin bottom, unpin.`)
- Modify: `Layer/Voice/CanvasPicture.swift:16-36, 195-205` (`Element.isPinned`, written `[pinned]` after the look), `Layer/Voice/CanvasPicture+Capture.swift:34-50` (set from `node.pin`)
- Test: `LayerTests/PinWordsTests.swift`

**Interfaces:**
- Consumes: `LayerNode.pin` (Task 1); plan 1's `Look`, `Look.Part.ordered(_:)` and `VoiceToolbox.words(for:)`.
- Produces:
  ```swift
  struct Look {
      /// Pin to the bottom (true) or unpin (false), as the words asked; nil when they didn't. Applied to the node itself
      /// (`node.pin`), never to what a group holds; the rules keep it only on a screen root's own child.
      var pinned: Bool?
  }
  extension Look.Part { case pin }          // last in `ordered(_:)`
  extension DesignStore {
      /// Whether the node is a screen root's own child: the only place a pin holds.
      func isOnScreenItself(_ id: UUID) -> Bool
  }
  // CanvasPicture.Element: var isPinned = false
  ```
- Voice's replies (exact text):
  - pinning a node that isn't a screen's own child: `"<handle> isn't directly on a screen, so it can't be pinned to the bottom."` Nothing else in the look is refused with it.
  - a y for a pinned child of a free root: `"<handle> is pinned to the bottom, so it moves only sideways. Unpin it to move it up or down."` An x given with it is still applied.

- [ ] **Step 1: Write the failing tests** in `PinWordsTests` (`@Suite struct PinWordsTests`, `@MainActor`). Voice runs on a bench as `VoiceToolsTests` builds one.
  - `pinWordsSetThePin`:
    - each word of call 14's pin list, applied to a button, gives `.bottom`;
    - each unpin word, applied to a pinned button, gives nil;
    - `LookWords.look(from: ["pin bottom", "28pt"]).withoutNumbers.pinned == true`;
    - `LookWords.look(from: ["blue"]).pinned == nil`.
  - `voicePinsAThingOnTheScreenItself`: on a column screen, `styleElement(element: <the button>, look: "pin bottom")` pins it, and the button is now its root's last child. `"unpin"` unpins it.
  - `voicePinsARowItselfNotWhatItHolds`: `"pin bottom"` on a root-level row pins the row, and neither of its buttons.
  - `voiceWontPinWhatIsntOnTheScreenItself`:
    - `"pin bottom"` on a button inside a card gives the refusal line, and the tree is unchanged;
    - `"blue, pin bottom"` turns it blue, and its reply carries the refusal line too.
  - `voiceMovesAPinnedChildOnlySideways`: a free root's pinned button at (40, 748). `moveElement(element:, x: "60", y: "100", width: nil, height: nil, takeOut: nil)` leaves it at (60, 748), and the reply contains `is pinned to the bottom, so it moves only sideways`.
  - `voiceSaysAPinAsPin`: `VoiceToolbox.words(for: [.look(.pin)]) == ["pin"]`.
  - `thePictureTellsAPin`: `CanvasPicture.capture(from:handles:).text(.full)` gives the pinned button's line ending in `[pinned]`, and an unpinned one's line without it.

- [ ] **Step 2: Run them.** Run `PinWordsTests`. Expected: FAIL to build (`Look.pinned` doesn't exist).

- [ ] **Step 3: Implement the words, `isOnScreenItself`, voice and the picture.**

- [ ] **Step 4: Run them.** Run `PinWordsTests`, `PropertyLookWordsTests`, `LookWordTests`, `LookWordsEverywhereTests`, `OutlineTests`, `VoiceToolsTests`, `VoiceAgentTests`, `NewVoiceToolsTests`, `CanvasPictureTests` and `PropertyGoldenTests`, then the full unit suite. Expected: PASS, with `CanvasPicture-kinds.txt` unchanged. Note the guide's longer look line in the ledger for plan 6's on-device measure.

- [ ] **Step 5: Commit.** Message: `Pin bottom and unpin are look words: voice pins a screen's own child, or a row whole, and says why it won't pin anything else or move a pinned one up or down, and the canvas picture marks what is pinned`

---

### Task 5: Pinning in the Format panel, A2UI and Get Design Layout

**Files:**
- Modify: `Layer/Chrome/PropertyControls.swift` (`PinToBottomToggle`)
- Modify: `Layer/Chrome/StylePanel.swift`:
  - `ElementSettings`: the toggle after `PropertyControls`; the Y field disabled while the node is pinned;
  - `ContainerSettings` (`:277` onward): the toggle in its first section.
- Modify: `Layer/A2UI/A2UIExporter.swift:231-246` (`look["pin"] = pin.rawValue` when pinned), `Layer/A2UI/A2UIImporter.swift:1300-1316, 1367-1390` (`LayerLook.pin`, read and applied)
- Modify: `Layer/Intents/DesignLayoutWriter.swift` (`placed(_:in:on:)`: `info["pin"] = pin.rawValue` when pinned)
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test)
- Test: `LayerTests/PinSurfacesTests.swift`

**Interfaces:**
- Consumes: `isOnScreenItself(_:)` (Task 4); plan 1's `PropertyControls` and the panel's own `change`.
- Produces:
  ```swift
  /// "Pin to bottom": shown for a screen root's own child, leaf or container; sets `node.pin` in the panel's `change`.
  struct PinToBottomToggle: View
  ```
  Its accessibility label is "Pin to bottom".

- [ ] **Step 1: Write the failing tests** in `PinSurfacesTests` (`@Suite struct PinSurfacesTests`, `@MainActor`):
  - `aPinGoesThroughA2UI`:
    - export a column screen whose button is pinned with `A2UIExporter.jsonLines(for:surfaceID:)`, and import it with `importJSON(_:)`, which trusts Layer's look. The button is pinned and is its root's own child.
    - the button's Layer look holds `"pin":"bottom"`;
    - `PropertyGoldenTests` still passes, so `A2UI-kinds.jsonl` is unchanged.
  - `getDesignLayoutTellsAPin`: the pinned button's entry has `"pin": "bottom"`, and an unpinned one has no `pin` key. `DesignLayoutTreeTests` still passes.
  - `onlyAScreensOwnChildCanBePinned`: `isOnScreenItself` is true for a root's child, and false for a card's child, for a canvas node and for an id the design doesn't have.

- [ ] **Step 2: Write the failing UI test** `testAThingIsPinnedToTheBottomFromTheFormatPanel` in `SketchFlowUITests`:
  - `addAButtonAndOpenTheFormatPanel()`, then switch on `app.switches["Pin to bottom"]`;
  - expect `control("Y")` disabled;
  - open Code, and expect a static text containing `safeAreaInset(edge: .bottom`;
  - switch it off, and expect that text gone.

- [ ] **Step 3: Run them.** Run `PinSurfacesTests`. Expected: FAIL (the pin is lost on import).

- [ ] **Step 4: Implement the toggle, the Y field, A2UI and Get Design Layout.**

- [ ] **Step 5: Run them.** Run `PinSurfacesTests`, `A2UIExportTests`, `A2UIImportTests`, `A2UIMappingTests`, `DesignLayoutTreeTests`, `FormatPanelLayoutTests` and `FormatPanelEditTests`, then the full unit suite. Then run these UI tests:
  - `SketchFlowUITests/testAThingIsPinnedToTheBottomFromTheFormatPanel`;
  - `testAButtonsStyleIsSetFromTheFormatPanel`;
  - `testAGroupHasAFormatPanelOfItsOwn`.

  Expected: PASS, with `DesignLayout-*.json` unchanged.

- [ ] **Step 6: Commit.** Message: `The Format panel pins a screen's own child to the bottom and stops its Y from being typed while it is, and A2UI and Get Design Layout carry the pin`

---

### Task 6: Dragging a pinned child

**Files:**
- Modify: `Layer/Tree/Pinning.swift` (`comesLoose(by:height:staysPinned:)`)
- Modify: `Layer/Components/ComponentSpec.swift` (`staysPinned`)
- Modify: `Layer/Canvas/SelectionLayer.swift`:
  - `moveNode` (`:701-763`): a free root's pinned child, while it stays pinned;
  - `land` (`:577-591`): a lifted pinned child that comes loose;
  - `aim` (`:563-570`): no target while it stays pinned.
- Test: `LayerTests/PinnedDragTests.swift`

**Interfaces:**
- Consumes: `LayerNode.pin` (Task 1); `CanvasDrags.moveNode`, `dropElement` and `moveRule(for:model:)` as `CanvasDragLandingTests` drives them.
- Produces:
  ```swift
  extension Pinning {
      /// Whether a drag `translation` (its host's own points) takes a pinned child `height` tall off the bottom: up by
      /// more than its own height (spec §8, call 7), unless its kind stays pinned.
      static func comesLoose(by translation: CGSize, height: CGFloat, staysPinned: Bool) -> Bool
  }
  // ComponentSpec: var staysPinned = false   (no kind sets it; plan 4's tab bar does)
  ```
- The drag:
  - A pinned child of a free root, as each frame of its drag goes, keeps the y it began at while `comesLoose` is false. Its x follows the move rule.
  - Once loose, it is unpinned and follows the finger. Back within its height, it is pinned again.
  - The pin and the frame are written in the drag's one step. While it is pinned, the drop target is `.free(on: <its host>)`.
  - A lift out of a column screen lands in its slot. A pinned child that `comesLoose` by the lift's translation is unpinned in the same step.

- [ ] **Step 1: Write the failing tests** in `PinnedDragTests` (`@Suite struct PinnedDragTests`, `@MainActor`). The board is a free iPhone screen at (0, 0), scale 1, the view at zoom 1, with snapping to guides and grid off. A drag is driven as `CanvasDragLandingTests`' `Touch` drives one, with a vertical translation too.
  - `comesLooseOnlyPastItsOwnHeight`: for a height of 50:
    - (0, −50) is false and (0, −51) is true;
    - (300, 0) is false;
    - (0, −200) with `staysPinned: true` is false.
  - `aPinnedChildOnAFreeRootIsDraggedSideways`: a pinned button at (40, 748, 200, 50) moved by (60, −30) is at (100, 748), still pinned. Let go, it stays there. One undo puts it back at (40, 748).
  - `draggedUpPastItsHeightItComesLoose`:
    - moved by (0, −120), it is unpinned at y 628;
    - moved back to (0, −20) in the same drag, it is pinned at 748;
    - let go at (0, −120), it is unpinned at 628;
    - one undo gives it back its pin, at 748.
  - `whilePinnedNoRowTakesIt`: a column container lies at the bottom of the screen under the drag. While the button is pinned, `drags.dropTarget` is never `.insert`. Let go, the button is still its root's own child.
  - `aPinnedChildLiftedOutOfAColumnScreen`: a column screen holds `[title, body, button pinned]`.
    - Lifted and moved up until the finger is over the title's lower half (more than 50 points), then let go, the button is unpinned and right after the title.
    - Lifted by (0, −20) and let go, it is still pinned and last.

- [ ] **Step 2: Run them.** Run `PinnedDragTests`. Expected: FAIL to build (`comesLoose` doesn't exist).

- [ ] **Step 3: Implement `comesLoose`, `staysPinned` and the drag.**

- [ ] **Step 4: Run them.** Run `PinnedDragTests`, `CanvasDragLandingTests`, `CanvasDragWorkTests`, `CanvasDragTests`, `UndoNameTests` and `StoreChangeBudgetTests`, then the full unit suite. Then run the UI test `SketchFlowUITests/testDraggingAThingInAColumnReordersIt`. Expected: PASS.

- [ ] **Step 5: Commit.** Message: `A pinned child is dragged sideways along the bottom and comes loose only when it goes up by more than its own height, on a sketched screen and lifted out of a column screen alike, in one undo step`

---

### Task 7: The image's aspect: property and layout

**Files:**
- Create: `Layer/Components/PropertySpec+Aspect.swift`
- Create: `Layer/Tree/LayerNode+Form.swift` (`aspectRatio`, `frameKeptToItsAspect`)
- Modify: the image's entry, in `Layer/Components/Catalogue.swift`, or `Layer/Components/Kinds/Image.swift` once plan 2 has moved it (its `properties` is `[.picture, .aspect]`)
- Modify: `Layer/Tree/LayerNode+Properties.swift` (`set(_:to:)`: a key beyond `PropertyKey.slots`, set to its spec's `defaultValue`, holds nothing; call 13)
- Modify: `Layer/Tree/LayoutEngine.swift`:
  - `height(of:width:offered:)` (`:137-145`): an image with an aspect is `clamped(width ÷ ratio, node.height)`;
  - every place the engine reads a child's height sizing (`heights(of:…)`, `mainSizes`' sizing closure for heights, `placeGrid`'s row fill, `placeStack`'s `fills`): read it through `heightSizing(of:)`, which is `.fixed` with the same minimum and maximum for an image with an aspect;
  - `settle` (`:67-87`): in a free container, before it hugs, each visible leaf child takes `frameKeptToItsAspect`;
  - `laysOutAlike` compares `content.others`.
- Modify: `Layer/Tree/TreeRules.swift:367-374` (a canvas top-level leaf that changed takes `frameKeptToItsAspect`)
- Modify (clause e): `LayerTests/SkippedWorkTests.swift`.
  - `"content.others"` moves from `layoutFree` to `readByLayout`.
  - The column screen gains an image (fill across, fit down) after its text, as `IDs.columnImage`.
  - `Field.aspect` is `store.update(ids.columnImage) { $0.content[.aspect] = .text("16:9") }`, which moves.
- Modify (clause g): `PropertySpecTests`, `PropertyLookWordsTests`, `PropertyControlTests`:
  - the image's keys are `[.imageID, .aspect]`;
  - `Catalogue.propertyTypes` holds the slots and `aspect`;
  - `propertyWordTable.count == 25`;
  - the image's controls are `[.segmented(label: "Aspect", options: ["None", "Square", "4:3", "16:9", "3:4"])]`.
- Test: `LayerTests/AspectTests.swift`

**Interfaces:**
- Consumes: plan 1's `PropertyKey`, `PropertyValue`, `PropertySpec`, `OutlineForm`, `ValueWords`, `Content.subscript`, `content.others`, `LayerNode.set(_:to:)`, `ComponentSpec.property(_:)`, `Catalogue.propertyTypes` and `LookWords.propertyWordTable`.
- Produces:
  ```swift
  extension PropertyKey { static let aspect: PropertyKey }   // "aspect"
  extension PropertySpec {
      /// An image's shape (spec §4).
      static let aspect: PropertySpec
      /// Width ÷ height for an aspect word: "square" 1, "4:3" 4/3, "16:9" 16/9, "3:4" 3/4; nil for "none" or any other.
      static func ratio(ofAspect word: String) -> CGFloat?
  }
  extension LayerNode {
      /// Its aspect's width ÷ height when its kind has the property and it holds one but none; nil otherwise. Returns at
      /// once when `content.others` is empty (call 19).
      var aspectRatio: CGFloat? { get }
      /// Its frame with its height its width ÷ ratio, on whole points (half up), its top-left kept; nil when it has no
      /// aspect or already has that height. A width that isn't a positive finite number gives a height of 0.
      var frameKeptToItsAspect: CGRect? { get }
  }
  ```
- `PropertySpec.aspect`, exactly:

  | key | type | defaultValue | placeholder | label | spokenName | outline |
  |---|---|---|---|---|---|---|
  | aspect | `.choice(["none", "square", "4:3", "16:9", "3:4"])` | `.text("none")` | nil | "Aspect" | "aspect ratio" | `.lookWords`: none `any aspect, free aspect`; square `square, 1:1`; 4:3 `4:3`; 16:9 `16:9`; 3:4 `3:4` |

- Seam: plan 5's image gallery sets `.aspect` to `square` on its images.

- [ ] **Step 1: Write the failing tests** in `AspectTests` (`@Suite struct AspectTests`, `@MainActor`). Lay out with `TreeRules.apply` on iPhone screens. A column root (spacing 24, start) has a content width of 353.
  - `theImageDeclaresItsAspect`:
    - `ElementKind.image.spec.property(.aspect) == PropertySpec.aspect`, as the table says;
    - no other kind has `.aspect`;
    - `PropertySpec.ratio(ofAspect:)` gives 1, 4/3, 16/9 and 3/4 for the four words, and nil for "none" and "21:9".
  - `anAspectWordSetsIt`:
    - `LookWords.look(from: ["16:9"])` applied to an image gives `content[.aspect] == .text("16:9")`;
    - `square` and `1:1` give `.text("square")`;
    - `any aspect` leaves `content.others` empty;
    - `16:9` on a button changes nothing.
  - `settingAnAspectToNoneLeavesNothingWritten`: set to `16:9`, then to `.text("none")`. `content.others.isEmpty`, and the JSON has no `aspect` key.
  - `anAspectIsAFlatKeyOfTheImage` (Review Focus 4):
    - an image with `16:9` encodes `"aspect":"16:9"` and decodes equal;
    - a group holding an image with `"aspect":"21:9"` keeps it as an `UnreadChild`, written back unchanged.
  - `anImageInAColumnIsAsTallAsItsShape`: an image filling across and fitting down.
    - With no aspect, it is 353 × 200 (as today).
    - `square` makes it 353 × 353.
    - `4:3`, `16:9` and `3:4` give heights within 1 point of 353 ÷ ratio.
    - Fixed at 200 wide with `16:9`, its height is within 1 of 112.5.
    - With a fixed height of 300 and `square`, its height is 353 (call 1).
  - `aSquareGalleryInAGrid`: a grid of 3 columns (spacing 8) holding 6 square images, each filling across. Each height is within 1 of its width, and the grid has two rows.
  - `anImageOnAFreeRootKeepsItsShape`:
    - an image at (20, 100, 333, 120) given `16:9` is (20, 100, 333, 187);
    - `store.place(id, at:)` with a width of 200 gives a height of 113;
    - inside a free group, the same holds.
  - `aLooseImageOnTheCanvasKeepsItsShape`: a canvas top-level image 300 wide, given `square`, is 300 tall.
  - `anAspectNeverMakesABadFrame` (Review Focus 4):
    - an image 0 wide, in a free root and as a fixed child of a column, gets a height of 0;
    - a turned image keeps its upright frame's shape;
    - a text whose `content.others` holds `aspect: 16:9` (as a hand-edited file can) is laid out as without it;
    - every frame is finite.
  - `anAspectCarriesToAnotherDevice` (Review Focus 5): `store.setDevice(of:to: "ipad")`.
    - A free screen's 16:9 image whose placement is proportional has a height within 1 of its new width × 9/16.
    - A column screen's 16:9 image has a height within 1 of the iPad column's width × 9/16.

- [ ] **Step 2: Run them.** Run `AspectTests`. Expected: FAIL to build (`PropertySpec.aspect` doesn't exist).

- [ ] **Step 3: Implement the property, the image's entry, `set`'s default rule, `aspectRatio`, `frameKeptToItsAspect`, the engine and the canvas rule.** Make the three fallout changes and the `SkippedWorkTests` ones.

- [ ] **Step 4: Run them.** Run `AspectTests`, `PropertySpecTests`, `PropertyStoreTests`, `PropertyLookWordsTests`, `PropertyOutlineTests`, `PropertyControlTests`, `PropertyGoldenTests`, `SkippedWorkTests`, `LayoutEngineTests` and `DeviceReflowTests`, then the full unit suite. Then run the two harness checks. Expected: PASS and both build, with every golden unchanged.

- [ ] **Step 5: Commit.** Message: `An image can keep a shape: none, square, 4:3, 16:9 or 3:4, a property set by look words, the outline and the Format panel, and wherever the image is its height follows its width, across devices too`

---

### Task 8: The aspect in code, the Format panel, voice, A2UI and Get Design Layout

**Files:**
- Modify: `Layer/Code/SwiftUICodeGenerator.swift:323-376` (`sizingFrames`: an image with an aspect, below)
- Modify: `Layer/Chrome/StylePanel.swift:146-149` (the H field disabled while the image has an aspect), `Layer/Chrome/LayoutSection.swift` (`SizingSection`'s height row disabled likewise)
- Modify: `Layer/Voice/VoiceToolbox+Elements.swift` (`moveElement`: a height for an image with an aspect), `Layer/Voice/VoiceTools.swift:274` (the look guide gains `square, 16:9 (an image's shape)` before `pin bottom`)
- Modify: `Layer/Intents/DesignLayoutWriter.swift` (`leaf`: `info["aspect"] = <word>` when the image holds one)
- Modify: `LayerTests/FormCodeTests.swift` (`formDesign()` gains "Aspect"; re-record `form-structure.swift.txt`), `LayerTests/GeneratedCodeExportTests.swift` (design `aspect-images`)
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test; `addAButtonAndOpenTheFormatPanel()` takes the component to search for, `"button"` by default)
- Test: `LayerTests/AspectSurfacesTests.swift`

**Interfaces:**
- Consumes: `aspectRatio`, `PropertySpec.aspect` (Task 7); plan 1's `PropertyControls`, which shows the aspect's segmented control for an image as soon as Task 7 declares it.
- What `sizingFrames` writes for an image with an aspect, in a row, column, grid or overlay:
  1. `.frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)`;
  2. `.aspectRatio(<r>, contentMode: .fit)`, with `<r>` written `1`, `4 / 3`, `16 / 9` or `3 / 4`;
  3. then its width frame as today: `.frame(width: <w>)` when fixed or when it fits; the flexible frame when it fills or a grid or stretch makes it grow.

  No height frame is written for it, and it never `growsDown`. In a free parent it is written at its frame, as now.
- Voice's reply for a height given to an image with an aspect (exact text): `"<handle> keeps its <word> shape, so its height follows its width. Give it a width, or make it any aspect first."`. A width given with it is still applied.

- [ ] **Step 1: Write the failing tests** in `AspectSurfacesTests` (`@Suite struct AspectSurfacesTests`, `@MainActor`), and in `FormCodeTests`:
  - `anImageInAColumnIsWrittenInItsShape`: a column screen holds a 16:9 image that fills across.
    - Its lines contain, in order, `.scaledToFill()`, the box frame, `.aspectRatio(16 / 9, contentMode: .fit)` and `.clipShape(`, with no `height:` frame.
    - A square image writes `.aspectRatio(1, contentMode: .fit)`.
    - A 4:3 image fixed at 200 wide writes `.frame(width: 200)` after its aspect line.
  - `anImageOnAFreeRootIsWrittenAtItsFrame`: a free root's 16:9 image writes `.frame(width: 333, height: 187)` and no `.aspectRatio`.
  - `theAspectGoesThroughA2UI`:
    - a column screen's 16:9 image, exported and imported with `importJSON(_:)` (trusting Layer's look), holds `16:9`;
    - imported with `trustsLayerLook: false`, it holds none.
  - `getDesignLayoutTellsTheAspect`: the image's entry has `"aspect": "16:9"`, and an image with none has no `aspect` key.
  - `voiceWontSetTheHeightOfAnImageWithAnAspect`:
    - `moveElement` with a height of "300" on a free root's 16:9 image gives the reply above, and the frame is unchanged;
    - with a width of "200" as well, it is 200 × 113, and the reply carries the line.
  - `thePictureAndTheOutlineCarryTheAspect`:
    - the picture's line for a 16:9 image holds `16:9`;
    - `Outline.parse("image [16:9]", isComplete: true)`'s image holds `.text("16:9")`;
    - with `readsLookNumbers: false`, it still does (plan 1: `withoutNumbers` leaves properties alone).
  - In `FormCodeTests`, `theFormGoldenIsWhatIsWritten` now includes "Aspect": an iPhone column of a 16:9 hero image that fills across, a grid of 3 square images, and a 4:3 image fixed at 200 wide.

- [ ] **Step 2: Write the failing UI test** `testAnImagesAspectIsSetFromTheFormatPanel` in `SketchFlowUITests`:
  - add an image from the Library onto Screen 1, as `addAButtonAndOpenTheFormatPanel("image")` does, and expect the selection's value `333 × 120`;
  - tap `app.buttons["16:9"]`, and expect `333 × 187`;
  - tap `app.buttons["Square"]`, and expect `333 × 333`;
  - expect `control("H")` disabled.

- [ ] **Step 3: Run them.** Run `AspectSurfacesTests`. Expected: FAIL (the column's image is written with `height: 199`).

- [ ] **Step 4: Implement `sizingFrames`, the panel, voice and Get Design Layout.**

- [ ] **Step 5: Re-record and read `form-structure.swift.txt`.** Record it as in Task 3. `git diff` shows only the "Aspect" screen added.

- [ ] **Step 6: Run them.** Run `AspectSurfacesTests`, `FormCodeTests`, `SwiftUIExportTests`, `A2UIExportTests`, `A2UIImportTests`, `DesignLayoutTreeTests`, `VoiceToolsTests` and `NewVoiceToolsTests`, then the full unit suite. Then run `check-generated-swiftui.sh` as in Task 3. Then run these UI tests:
  - `SketchFlowUITests/testAnImagesAspectIsSetFromTheFormatPanel`;
  - `testAButtonsStyleIsSetFromTheFormatPanel`;
  - `testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel`.

  Expected: PASS, and every file typechecks.

- [ ] **Step 7: Commit.** Message: `An image's shape is written as its box's aspect ratio with the picture filling it, set from the Format panel, carried through A2UI and Get Design Layout, and voice says why it won't set the height of an image that keeps a shape`

---

### Task 9: A leaf added to a laid-out container is sized as a generated one

**Files:**
- Modify: `Layer/Model/DesignStore+NewElement.swift` (`standard(_:in:symbol:)`, `settleAsNew(in:)`, `DesignStore.container(_:)`)
- Modify: `Layer/Model/DesignStore+Place.swift:15-41` (`place(_:centredAt:sizedAsNew:)`: a screen whose root lays things out settles the node first)
- Modify: `Layer/App/AppModel.swift:2482-2491` (`add(_:at:sayingWhyNot:sizedAsNew:)`), `:2560-2569` (`addImage` passes `false`, call 12)
- Modify: `Layer/Voice/VoiceToolbox+Elements.swift:9-59` (`addElement` works out the parent first, then makes the node with `standard(_:in:symbol:)`, then its words and look)
- Modify: `Layer/Intents/ElementIntents.swift:68-88` (`perform` finds its host first and makes the node with `node(_:text:symbol:colour:look:in:)`)
- Test: `LayerTests/AddedLeafTests.swift`

**Interfaces:**
- Consumes: `NaturalSize.defaultSizing(for:)`, which plan 2 leaves as it is.
- Produces:
  ```swift
  extension LayerNode {
      /// A new leaf of `kind` made for `parent` (nil: the open canvas): `standard(_:symbol:)`, then `settleAsNew(in:)`.
      /// Every add path makes its node with this (spec §8).
      static func standard(_ kind: ElementKind, in parent: LayerNode?, symbol: String? = nil) -> LayerNode
      /// What a new leaf takes from the container it joins: in a row, column, grid or overlay, the sizing a generated leaf
      /// of its kind starts with (`defaultSizing`). Task 10 adds text's alignment. In a free container, or none, nothing.
      mutating func settleAsNew(in parent: LayerNode?)
  }
  extension DesignStore {
      /// The node `parent` names: a node, or a screen's root; nil for the canvas or one the design doesn't have.
      func container(_ parent: NodeParent) -> LayerNode?
      @discardableResult func place(_ node: LayerNode, centredAt point: CGPoint, sizedAsNew: Bool = true) -> NodeRef?
  }
  extension AddElementIntent {
      /// The node Add Element adds, before it is placed: `standard(_:in:symbol:)` for `parent` (its screen's root; nil
      /// on the open canvas), then the words, the colour and the look given, in that order.
      @MainActor static func node(_ kind: ElementKindChoice, text: String?, symbol: String?, colour: RGBColor?,
                                  look: String?, in parent: LayerNode?) -> LayerNode
  }
  ```
- The order on every path is: made for its parent, then words, then look. So a look's `fill`, `fit` or alignment wins over what the parent gives.
- Seam: plan 4's tab bar and plan 5's blocks are placed through `settleAsNew(in:)`. Plan 4 adds a kind's own pin there.

- [ ] **Step 1: Write the failing tests** in `AddedLeafTests` (`@Suite struct AddedLeafTests`, `@MainActor`). A column screen is an iPhone screen at (100, 0), scale 1, whose root is a column (spacing 24, start), added with `store.addLaidOutScreens`.
  - `aNewLeafTakesTheSizingAGeneratedOneHas`: for every kind that `belongsOnScreens`:
    - `standard(kind, in: <a column>)`'s `(width, height)` equals `NaturalSize.defaultSizing(for: kind)`;
    - `in: <a free group>` and `in: nil` are fixed both ways, at `standard(kind)`'s size.
  - `theLibraryAddsAFullWidthImageToAColumnScreen`:
    - `model.addAsset(AssetLibrary.asset(id: "component:image")!, at:)` over the column screen gives an image 353 wide, filling across;
    - over a free screen, it is 333 × 120 and fixed, as today.
  - `voiceAddsAsGeneratedToAColumnScreen`:
    - `addElement(kind: "image")` gives 353 wide;
    - `addElement(kind: "button", look: "fit")` gives a button that fits across;
    - `addElement(kind: "toggle")` gives a toggle that fits both ways.
  - `voiceAddsBesideATargetAsGenerated`: `addElement(kind: "image", relation: "right of", target: <a text in a row>)` gives an image whose sizing is `defaultSizing(for: .image)`.
  - `siriAddsAFullWidthImageToAColumnScreen`:
    - `AddElementIntent.node(.image, …, in: <the root>)` added with `AddElementIntent.add` is 353 wide;
    - given a width of 200, it is fixed at 200.
  - `aPictureFromPhotosKeepsItsShape`: `model.addImage(prepared)` over a column screen keeps its fixed sizing and its picture's size.

- [ ] **Step 2: Run them.** Run `AddedLeafTests`. Expected: FAIL to build (`standard(_:in:symbol:)` doesn't exist).

- [ ] **Step 3: Implement it, and move the four paths onto it.** Then `grep -n "LayerNode.standard(kind\|\.standard(kind.element" Layer/Voice Layer/Intents` finds nothing: those paths make their node for their parent.

- [ ] **Step 4: Run them.** Run `AddedLeafTests`, `AssetLibraryTests`, `VoiceToolsTests`, `NewVoiceToolsTests`, `VoiceOnTheTreeTests`, `WrittenScreenTests`, `ImagePlaygroundTests` and `SiriWritesTheTreeTests`, then the full unit suite. Change a failing test only under clause (f), with its ledger line. Expected: PASS.

- [ ] **Step 5: Commit.** Message: `A leaf added from the Library, by voice, by typed edits or by Siri to a row, column, grid or overlay takes the sizing a generated one has, so an image fills the column as the button beside it does; a photo keeps its shape, and a free screen places as before`

---

### Task 10: Text aligned by its container

**Files:**
- Modify: `Layer/Components/ComponentSpec.swift` (`alignsWithItsContainer`), and the title's, body's and text's entries (true), in `Layer/Components/Catalogue.swift` or, once plan 2 has moved them, `Layer/Components/Kinds/Title.swift`, `Body.swift` and `Text.swift`
- Modify: `Layer/Tree/LayerNode+Form.swift` (`textAlignmentForChildren`, `alignTextWithContainers(leaving:)`)
- Modify: `Layer/Tree/Outline.swift:136-142` (`finish` aligns the tree's text after `keyAndPolish`)
- Modify: `Layer/A2UI/A2UIImporter.swift:586-597` (`build`: the root's text aligned, leaving the nodes whose Layer look carried a `style`; the builder keeps their ids)
- Modify: `Layer/Model/DesignStore+NewElement.swift` (`settleAsNew(in:)` sets a text kind's alignment when it has none)
- Re-record: `LayerTests/Goldens/ComponentKinds.txt` (three lines)
- Test: `LayerTests/TextAlignmentTests.swift`

**Interfaces:**
- Consumes: `settleAsNew(in:)` (Task 9).
- Produces:
  ```swift
  // ComponentSpec
  /// Whether text of this kind in a laid-out container is aligned by it (spec §8): title, body and text.
  var alignsWithItsContainer = false
  extension LayerNode {
      /// The alignment this container gives text with none of its own (calls 3, 10): a column's start or fill leading,
      /// centre centre, end trailing; a row's leading; a grid's or overlay's by its horizontal edge. Nil when it is free
      /// or a leaf.
      var textAlignmentForChildren: TextAlignmentChoice? { get }
      /// Gives every leaf below this node whose kind `alignsWithItsContainer`, has no alignment of its own and isn't in
      /// `kept`, its container's `textAlignmentForChildren`. Free containers' text is left as it is.
      mutating func alignTextWithContainers(leaving kept: Set<UUID> = [])
  }
  ```
- Seam: plan 5's profile header and empty state set centre alignment on their columns, then call `alignTextWithContainers()`.

- [ ] **Step 1: Write the failing tests** in `TextAlignmentTests` (`@Suite struct TextAlignmentTests`, `@MainActor`):
  - `aContainerGivesItsTextAnAlignment`:
    - a column with start, fill, center and end gives leading, leading, center and trailing;
    - a row gives leading whatever its alignment;
    - a grid and an overlay give their horizontal edge's alignment;
    - a free group and a leaf give nil.
  - `onlyTextFollowsItsContainer`: the kinds with `alignsWithItsContainer` are exactly title, body and text.
  - `anOutlinesTextIsAlignedByItsContainer`: `Outline.parse(_:isComplete: true)`:
    - `title: Hi`, `body: Words`, `button: Go` give leading, leading and nil;
    - `body: Words [centre]` keeps center;
    - a text inside `card:`, inside `grid 2:` and in `row: text: Wi-Fi | toggle` is leading.
  - `anImportedTextIsAlignedByItsContainer`:
    - a foreign A2UI screen whose root Column (no Layer metadata) holds a Text, built as `A2UIImportTests` builds a foreign surface, imports with the text leading;
    - a Layer screen exported with `A2UIExporter.jsonLines` (a column holding a body with no alignment) and imported trusting Layer's look keeps the body's alignment nil (call 11).
  - `anAddedTextIsAlignedByItsContainer`:
    - `standard(.body, in: <column, center>)` is center;
    - `standard(.text, in: <column, start>)` is leading;
    - `standard(.button, in: <column, center>)` has none;
    - `standard(.body, in: <free group>)` has none.
  - `anAlignmentOfItsOwnIsKept`: a body set to trailing inside a centred column stays trailing after `alignTextWithContainers()`.
  - `theScreenshotIsFixed` (Verification 2):
    - a profile screen generated from `avatar`, `title: Emma Carter`, `body: UX designer in San Francisco.` and `button: Follow` (`Outline.parse`, then `store.addLaidOutScreens`) has a root column with start alignment;
    - voice adds an image, and the image is 353 wide;
    - voice adds a body with "Photos from my trips", and it is leading;
    - the generated body is leading too.

- [ ] **Step 2: Run them.** Run `TextAlignmentTests`. Expected: FAIL to build (`alignsWithItsContainer` doesn't exist).

- [ ] **Step 3: Implement the field, the two functions, the outline's `finish`, the importer and `settleAsNew`.**

- [ ] **Step 4: Re-record `ComponentKinds.txt`.** Run `ComponentCatalogueTests` with `TEST_RUNNER_LAYER_RECORD_KINDS="<path>/ComponentKinds.txt"` and copy the file into place. `git diff` shows exactly three lines changed: the `laid out:` lines of title, body and text, from `alignment -` to `alignment leading`. Record the diff in the ledger.

- [ ] **Step 5: Run them.** Run `TextAlignmentTests`, `ComponentCatalogueTests`, `OutlineTests`, `A2UIImportTests`, `A2UIGenerationTests`, `ScreenStreamParsingTests`, `WrittenScreenTests`, `AssetLibraryTests`, `SketchToNodeTests` and `SwiftUIExportTests`, then the full unit suite. Change a failing test only under clause (f), with its ledger line. Expected: PASS, with `sketch-structure.swift.txt`, `SketchReadings.txt` and every code golden unchanged.

- [ ] **Step 6: Commit.** Message: `Text in a row, column, grid or overlay takes its container's alignment when it is generated, imported or added, so a profile's bio sits on the leading edge like its title; sketched text and alignments set by hand keep theirs, and the kinds golden's three laid-out text lines are re-recorded for this fix`

---

### Task 11: Measured, checked and finished

**Files:**
- Create: `LayerTests/FormBenchmarkTests.swift`
- Modify: `docs/benchmarks/component-catalogue.md` (an "After plan 3" column), `.superpowers/sdd/component-catalogue/progress.md`

**Interfaces:**
- Consumes: everything above.
- Produces: the BENCH lines `BENCH form column-change` and `BENCH form pinned-drag`, each with `p50=` and `p95=` in ms. For plans 4 to 6, the names to build on are those of Tasks 1 to 10's Interfaces blocks and their seams.

- [ ] **Step 1: Write `FormBenchmarkTests`.** It has `@Suite("Form benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))`. Its BENCH lines are printed as `StoreChangeBenchmarkTests` prints its own.
  - `columnChange`: a 100-node iPhone column screen holding two pinned children and four 16:9 images. A text's words are changed through the store, 50 runs.
  - `pinnedDrag`: one frame of dragging a pinned button sideways on a 100-node free screen, as `PinnedDragTests` drives a drag, 50 runs.

- [ ] **Step 2: Measure.**
  - Make a detached worktree of the commit this plan started from, in a temporary folder, with its own DerivedData (`Layer-catalogue-form-baseline`).
  - On a quiet machine, run `StoreChangeBenchmarkTests` and `PropertyStoreBenchmarkTests` three times each in each worktree, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`. Run `FormBenchmarkTests` three times in this plan's worktree.
  - Fill the "After plan 3" column with the medians and the same-hour baseline beside them, and note the loads.
  - Expected:
    - every change's p95, `BENCH form column-change`'s included, is under 16 ms;
    - the large design's drag frame, opening and saving have a median p50 within the bar.

    A row over its bar is found and fixed before the plan ends, or written in the doc and the ledger with its cause, for the controller to rule on.

- [ ] **Step 3: Check what other targets compile.** `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check` pass. `check-generated-swiftui.sh` (as in Task 3) prints `N files typecheck` and exits 0.

- [ ] **Step 4: Run everything once more.**
  - Run the full unit suite, then the UI tests Tasks 5, 6 and 8 named. Expected: TEST SUCCEEDED.
  - `git diff <this plan's first commit>^ -- LayerTests/Goldens` shows only `form-structure.swift.txt` added and `ComponentKinds.txt`'s three lines.

- [ ] **Step 5: Write the ledger.**
  - Log the plan's end with the commit.
  - Copy calls 1, 2, 3 and 7 under Rulings, and the fallout changes, each with its clause.
  - Note the voice guide's longer look line for plan 6's on-device measure.
  - Note what later plans inherit:
    - plan 4: `ComponentSpec.staysPinned`, `Pinning.keepToScreenRoot` for the tab bar, `ScreenWriter.pinned(of:)` and `pinnedInset` for its `TabView`, `settleAsNew(in:)` for a kind that pins itself;
    - plan 5: `PropertySpec.aspect` for the gallery, `alignTextWithContainers()` for the centred blocks, a pin for the bottom action bar;
    - plan 6: the `[16:9]` and `pin bottom` words for the prompts.

- [ ] **Step 6: Commit and clean up.** `git add` the benchmark test, the benchmark doc, the ledger and `Layer.xcodeproj/project.pbxproj`. Message: `Plan 3 of the component catalogue measured and finished: pins and aspects cost no measurable layout time, every golden is as it was but the three re-recorded alignment lines, and the generated code typechecks`. Remove the baseline worktree and its DerivedData, and, if this plan ran alongside plan 2, its own simulator and DerivedData.
