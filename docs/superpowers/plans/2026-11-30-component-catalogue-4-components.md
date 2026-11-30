# Component catalogue, plan 4 of 6: the six components. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Six new components, segmented control, slider, stepper, picker menu, list row and tab bar, each across every surface: drawn on the canvas as a stand-in in Layer's palette, written as SwiftUI that typechecks, read and written as words by the outline and the canvas picture, set in the Format panel, carried through A2UI, placed from the Library, added by Siri and voice. The tab bar lives only on a screen's root, pinned, one per screen, and is written as a `TabView`.

**Architecture:**
- Four property types join plan 1's seven: `texts`, `items`, `number(range:step:)` and `index(into:)`. Their values are flat keys in `content.others`. Their rules (clamped, kept in a list, never empty, cut at a maximum, bounds in order) are generic, in `PropertySpec+Rules.swift` and `LayerNode+Properties.swift`.
- Nine view types join plan 2's recipes: `picker` (segmented or menu), `slider`, `stepper`, `labeledContent`, `label`, `hStack`, `spacer`, `glyph` and `tabBar`. `RecipeView` draws each as a stand-in in `Theme`'s palette, and `RecipePrinter` writes each as native SwiftUI.
- Each kind is its `ElementKind` case and its file in `Layer/Components/Kinds/`. A property type's look words, outline form, Format panel control and A2UI form arrive with the first kind that uses it.
- The tab bar's rules are one function, `TabBars.keep`, which plan 3's `Pinning.keepToScreenRoot` runs on every change and the validator runs on generated and imported trees. The screen writer wraps a screen holding a tab bar in a `TabView`.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI (`RecipeView`, the Format panel's editors), App Intents, Foundation Models (`@Generable`), Swift Testing, XCUITest, XcodeGen, the official A2UI Swift package (`A2UISwiftCore`, `BasicCatalog`).

**Spec:** `docs/superpowers/specs/2026-11-30-component-catalogue-design.md`. Read Goals 3 and 7, the Non-goals, the Anti-goals, §2, §3, §5, §6 in full, §9, §11, §12, the Edge cases, Verification 3 to 6, My calls 4, 12, 13, 14, 15 and 19, and "How the work is split" item 4. Then read plans 1, 2 and 3 (`docs/superpowers/plans/2026-11-30-component-catalogue-{1-properties,2-recipes,3-form}.md`): their calls, their Global Constraints and every Interfaces block. This plan uses their names as they are.

**Starts when:** plans 2 and 3 are both in `feature/component-catalogue` (plan 2's Task 10 commit and plan 3's Task 11 commit, merged if plan 3 ran in its own worktree). Plan 5 starts from this plan's end.

## Calls made in this plan

"Ruling" marks a call where this plan does something the spec says otherwise. "Amends plan N" marks one that changes an earlier plan's interface or test. Each is copied into the ledger's Rulings.

1. **Shared pieces first, then each surface with its first user.** Tasks 1 to 3 build the four property types' storage, rules and words, and the nine view types, tested with hand-made specs and recipes. A property type's look words, outline form, panel control and A2UI form land with the first kind that uses it (plan 1's call 3): lists and selections with the segmented control, numbers with the slider, the symbol search with the list row, items with the tab bar.
2. **Amends plan 1: one storage per key, not one type.** The spec's table gives the slider and stepper a `value` (a number between their bounds) where the progress bar has a `value` (a fraction), and gives three kinds a `selection` (an index into each kind's own list). `PropertyType.storage` says how a key is held. `Catalogue.propertyTypes` keeps its name and gives each key's first declared type, and the coding reads its storage. Plan 1's `aKeyHasOneTypeWhereverItIsDeclared` becomes `aKeyIsStoredOneWayWhereverItIsDeclared`. Kinds are added after `card`, so `anyProperty(.value)` stays the progress bar's rule.
3. **A list's maximum is part of its type:** `texts(maximum:)`, `items(maximum:)`. Segments 5, options 12, tabs 5. Words are trimmed and empty ones dropped; an empty list holds nothing and reads as its default (spec Edge cases).
4. **Bounds.** `PropertySpec.within` names the two properties a number is kept between (the slider's and stepper's value). The bound just set moves the other to meet it. Bounds out of order from a file, a model or an import are swapped. Every reader reads them in order, so no `ClosedRange` is ever made backwards. A step is clamped to 0.001…1,000,000 like any number.
5. **An index** is a whole number from 0, kept within its list. `selected <word>` matches a word of the list, ignoring case; a word not in it sets nothing.
6. **List words.** Read split at `/`, with or without spaces; written joined by ` / `. An item is `Title (symbol)`, the brackets only at its end. An item written without a symbol keeps the symbol of the item of the same title it replaces, else takes `TabSymbols.guess(title)` (a short table of common tab titles), else `circle`.
7. **Look words** (spec §5): `value 3`, `from 1 to 10`, `step 5`, `selected Week`, `options A / B`, `detail On`, `symbol bell`, `chevron` and `no chevron`.
   - A pattern that carries words keeps their case.
   - A value read by a pattern applies only to a kind whose property is written in that pattern's form, as plan 1's call 7 applies a word only to a kind that has the property. So `40%` leaves a slider alone and `value 3` leaves a progress bar alone.
   - Bounds are applied before the value they bound.
   - Each is written only when it isn't the property's default, as plan 1 writes a choice.
8. **Ruling: the picker menu is written inside `LabeledContent`, its picker's label hidden.** Spec §6 gives a bare `Picker("Sort by", …).pickerStyle(.menu)`. Outside a `Form` a menu picker shows only its value, while the canvas draws the label leading, and the anti-goals forbid the two disagreeing.
9. **Ruling: the `TabView` uses `Tab(_:systemImage:value:)`** (iOS 18 on) in place of `.tabItem { Label(…) }` and `.tag`. The generated code targets iOS 27, and this way it typechecks without deprecations. The Exact layout writes a `TabView` too, its other children at their offsets in the chosen tab.
10. **The stepper's label is `<words>: <value>`** on the canvas and in the code (spec §6's `Stepper("Guests: 2", …)`), the value as `NumberWords` writes it.
11. **The canvas honours `font`, `foregroundStyle` and `lineLimit` on parts only**, the steps inside a `labeledContent` or an `hStack`. A root step is drawn from the node's resolved look, as plan 2 left it. This settles plan 2's call 5.
12. **Only `hStack`.** No kind needs a `vStack`, which waits for its first user (plan 2's call 3); plan 5's blocks are containers, not recipes.
13. **The six kinds' entries.**
    - Each is 353 wide when new, with a natural `.widthOffered(ideal: 353, height:)`; it runs across and fills a written screen's width.
    - Each has `isAskedForOnScreens: false`, no `sketchHint` and no shape rule.
    - Exposure is `[.hostedVoice, .onDeviceVoice, .siri]`. The screen prompts are plan 6's to add, which measures the compact one (seam).
14. **Amends plan 1's call 4, and brings a field forward from plan 6.** `PropertySpec.modelDescription` and `ComponentSpec.modelDescription` arrive here, because the two new Layer A2UI schemas read them. The six kinds and their properties have them; plan 6 fills the rest. "Whether voice may set it" still has no reader, so it waits for plan 6.
15. **A2UI.**
    - `A2UIMapping.readsForeign` says whether a component without Layer's kind becomes this kind. A `Slider` does. A `ChoicePicker` or a `Row` becomes a segmented control, a picker menu or a list row only when Layer's trusted look names that kind.
    - Option values are index strings ("0", "1", …), and the segmented control's `displayStyle` is `chips`.
    - A list row's parts are child components `<id>_symbol`, `_text`, `_detail` and `_accessory`. The symbol is an A2UI icon name (`A2UIIcons`), left out when none maps. The chevron is `Icon` `arrowForward`.
    - `LayerStepper` and `LayerTabBar` have schemas made from their properties, with only `component` required: every property has a default.
16. **A foreign `Tabs`** gives its first tab's content, as now, plus a tab bar of its tabs' titles: at most five, symbols by `TabSymbols.guess`, else `circle`, the first chosen.
17. **The tab bar rule is `TabBars.keep`.** It moves every tab bar below a screen's root to the root, pinned and last, so it is lowest. It merges several into the first in reading order. An item equal to one already there (same title, ignoring case, and same symbol) isn't repeated, so a duplicated bar adds nothing.
    - Plan 3's `keepToScreenRoot` runs it on every change. Titles that don't fit are logged there.
    - `fixGenerated` runs it on generated and imported trees and reports `.tabBarsMerged(dropped:)`, which the A2UI import shows.
    - The rule pins the bar, so no kind pins itself in `settleAsNew` (plan 3's seam).
18. **Refusals.** Voice (and so typed edits), Siri and the Library look for the screen's tab bar before adding one. If there is one, they add nothing, select it and say so, in the exact words of Task 10. A paste, a duplicate, a move between screens and grouping are merged by the rule.
19. **Ruling: a tab bar may sit loose on the open canvas.** It is a draft there: unpinned (plan 3's `unpinAll`) and exported nowhere. The rule applies once it joins a screen. Spec §6 says it "may only be a child of a screen root", which only the open canvas breaks.
20. **A tab bar can't be unpinned.** Voice answers `unpin` with why. The Format panel's "Pin to bottom" switch shows on and is disabled. Dragging never takes it loose (`staysPinned`, plan 3).
21. **Format panel.** A text property keyed `text` stays in the panel's text section, and any other text property (the list row's detail) gets a field. The symbol control is the Library's icon search. The Symbol kind gets it too: a visible change that plan 1's call 10 deferred to here.
22. **Get Design Layout** writes each property beyond the seven slots and plan 3's `aspect` under its key, held or default: segments, selection, value, minimum, maximum, step, options, detail, accessory, items. A number keyed `value` is written `value`. `progress` stays for a fraction only, so the published goldens don't move.
23. **Library.** The segmented control, slider and stepper go in Controls at positions 60, 70 and 80. The picker menu goes in Inputs at 20. A new section, Navigation (after Controls), holds the list row at 10 and the tab bar at 20.
24. **Siri's descriptions and the on-device `@Guide` lines grow** by the six names and the new look words, about 40 tokens for on-device voice by estimate. Plan 6 measures natively. If the profile passes 3,400 tokens, plan 6 drops blocks first (spec §12).
25. **Tests.**
    - `ComponentShowcase` holds the six kinds with values none has by default. `PropertyShowcase` is untouched, so plan 1's goldens keep their bytes.
    - `NodeViewTests`' private `Picture` moves to `LayerTests/Support/` for the stand-in pixel tests.
    - The new view types are typechecked from hand-made recipes (`HandMadeRecipes`) before any kind uses them.

## Global Constraints

- **Platform:** iPadOS 27, Swift 6 strict concurrency, Swift Testing (`@Suite`, `@Test`, `#expect`, `#require`). Run `xcodegen generate` after adding files, and commit `Layer.xcodeproj/project.pbxproj` with the task.
- **macOS builds:** `Layer/Tree/` and `Layer/Components/` have no UIKit and no SwiftUI. `PropertySpec+Lists.swift`, `PropertyWords.swift`, the six kind files and `Layer/Tree/TabBars.swift` are picked up by both harnesses' `find` (plan 2's Task 2). `RecipeReading` stays in `Layer/Model/`.
- **Type names:** `PropertyItem`, `PropertyStorage`, `NumberBounds`, `NumberWords`, `TabSymbols`, `TabBars`, `ListEditing` and `SymbolSearch` are top level, and so are the panel's views `ListEditor`, `ItemsEditor`, `NumberEditor`, `IndexMenu` and `SymbolSearchField`. `Recipe.PickerForm` and `Recipe.ColourRole` are nested. None clashes with SwiftUI, App Intents or a type in the app.
- **New `ElementKind` cases come after `card`**, in this order: `segmentedControl`, `slider`, `stepper`, `pickerMenu`, `listRow`, `tabBar`. Each is added by its own task. `ElementKindChoice` gains the same raw values after `drawing`.
- **Every `xcodebuild` command** passes `-skipPackagePluginValidation`.
- **The file** stays version 4, encoded with `.sortedKeys`. A design without the six kinds is written as the same bytes (plan 1's `Goldens/Encoded/encoded-*.json`). A new kind's properties are flat keys written only when held. An older build keeps a node of a kind it doesn't know as an `UnreadChild`.
- **Goldens:**
  - Byte for byte, through every task: `Code/*.swift.txt` as plans 1 to 3 left them (`sketch-structure.swift.txt` frozen, plan 3's `form-structure.swift.txt` included), `DesignLayout-*.json`, `SketchReadings.txt`, plan 1's `Encoded/encoded-*.json`, `A2UI-kinds.jsonl` and `CanvasPicture-kinds.txt`, and plan 2's existing `Canvas/canvas-*.png`.
  - Grow only: `ComponentKinds.txt` (a section per new kind, at the end), `NaturalSizes.txt` (a line per new kind) and `Code-kinds.txt` (sections for the new variants). No line of the 16 kinds changes. A new kind's own lines may be re-recorded by a later task here that changes that kind: Tasks 5 and 6 ("layout data") and Task 10 (the tab bar's "laid out"). Check each re-record with `git diff -U0` and name the lines in the ledger.
  - New: `Canvas/canvas-<new variant>.png`, `Code/components-structure.swift.txt`, `Code/components-exact.swift.txt`.
  - Re-recording: `ComponentCatalogueTests` with `TEST_RUNNER_LAYER_RECORD_KINDS="<path>/ComponentKinds.txt"`; `RecipeGoldenTests` with `TEST_RUNNER_LAYER_RECORD_RECIPES="<folder>"`, copying only the new PNGs, `NaturalSizes.txt` and `Code-kinds.txt`; code goldens with `TEST_RUNNER_LAYER_RECORD_CODE`.
- **The canvas:** `NodeViewTests`' pixel tests pass unchanged. The build counters stay as `NodeViewTests` and `CanvasNeverLowersTests` pin them. `NodeView.swift` doesn't change. A node's recipe is read when its view is built, never per frame.
- **Code export:** every kind, and every hand-made recipe of Tasks 2 and 3, typechecks (`GeneratedCodeExportTests` and `scripts/check-generated-swiftui.sh`).
- **Hot paths:** plan 1's rule stands. The six kinds' properties beyond the slots live in `content.others`, and layout reads none of them (their natural sizes are `.widthOffered`). Plan 3's `aspectRatio` exception is the only dictionary read layout makes.
- **Budgets (Task 12):**
  - A simple layout update's p95 stays under 16 ms, `BENCH components column-change` included.
  - The large-design drag frame, its changes, opening it, writing its code and drawing every kind show no measurable regression. That means each median p50 is within 5% of the baseline's, or within the baseline's own run-to-run spread if that is wider, measured in the same hour.
  - Timed runs happen only while no other `xcodebuild` runs and the 1-minute load is under 20. Record the loads in the ledger.
- **On-device budgets:** no screen prompt text changes, so the compact screen prompt stays under 4,000 characters (`ScreenGenerationTests`). The voice `@Guide` lines grow as Tasks 5 to 9 say; plan 6 measures them natively (seam).
- **Visible changes** are only the six kinds, the Symbol kind's icon search (call 21), voice's longer refusal (it lists the six), and the two A2UI readings spec §9 changes (a foreign `Slider`, a foreign `Tabs`).
- **Green after every task:** the app builds, the full unit suite passes, and the UI tests the task names pass. Never run the full UI suite: the controller runs it once per merge.
- **Test commands.** `<Suite>` is the `@Suite` struct's name; a suite nested in `HostedWindowSuites` is `HostedWindowSuites/<Struct>`:

  ```
  xcodebuild test -project Layer.xcodeproj -scheme Layer -testPlan CI \
    -destination "platform=iOS Simulator,name=Layer iPad Pro 11 (catalogue)" \
    -derivedDataPath "$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" \
    -skipPackagePluginValidation -only-testing:LayerTests/<Suite>
  ```

  - The full unit suite is the same command without `-only-testing`.
  - A UI test is the same command with `-testPlan Layer -only-testing:LayerUITests/<Class>/<test>`.
  - The benchmarks are the same command with `TEST_RUNNER_LAYER_BENCHMARK=1` in front.
  - The typecheck is `LAYER_SIMULATOR="Layer iPad Pro 11 (catalogue)" LAYER_DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" scripts/check-generated-swiftui.sh`, which prints `N files typecheck` and exits 0.
  - A run that executes 0 tests counts as a failure.
- **The test-fallout policy.** A test written before this plan may be changed only if it:
  - (h) lists every kind, or each kind's properties, sizes, natural sizes, recipes, Library entries, A2UI mappings, exposures, look words or Format panel controls, as plans 1 to 3 left them. The six kinds join with their own values, and nothing of the 16 changes. The suites: `PropertySpecTests`, `PropertyLookWordsTests`, `PropertyControlTests`, `NaturalSizingTests`, `RecipeTests`, `RecipePrinterTests`, `LibraryEntryTests`, `A2UIMappingTests` and `CatalogueLiteralTests`.
  - (i) pins voice's refusal word for word: the six names join it, in the catalogue's order.
  - (j) asserts one `PropertyType` per key: it asserts one storage per key instead (call 2).
  - (k) asserts that the Symbol kind has no Format panel control: it has the icon search (call 21).
  - (l) is plan 2's `RecipeAgreementTests`, whose value pairs gain the four types and whose table gains the new kinds' rows, each with its reason; or plan 2's `siriNamesEveryPropertyLookWord`, which learns the new outline forms.
  - (m) pins a foreign A2UI `Slider` as a progress bar, or `Tabs` as only its first tab's content (`A2UIImportTests.everyBasicComponentMapsToItsRow`), which spec §9 changes.
  - (n) is `NodeViewTests`, whose private `Picture` moves to `LayerTests/Support/Picture.swift` unchanged.

  Plans 1 to 3's clauses don't carry over. Each change is listed in its task, or recorded in the ledger with its clause. Every other failure is a bug to fix, not a test to change.
- **The ledger** is `.superpowers/sdd/component-catalogue/progress.md`, under a "Plan 4" heading. Each task adds a line to the Log, and the calls above go under Rulings.
- **Commits:** plain sentences in the repo's style, no prefixes. `git add` the task's files by name.

## Review Focus

1. **A hand-edited or newer file with odd values:** a minimum above its maximum, a value of NaN, a step of 0 or less, a selection of 9 in a list of 3, nine tabs, an empty list. Nothing traps: SwiftUI's `ClosedRange` traps when built backwards, on the canvas and in a preview. Everything is drawn and written within range. Owned by:
   - Task 1: `aNumberAndItsBoundsAreKeptInOrder`;
   - Task 2: `oddValuesArePrintedAsAValidRange`, `aControlDrawsOddValuesWithoutTrapping`;
   - Task 6: `theValidatorKeepsASlidersNumbers`.
2. **Long words in a small frame:** a 40-letter segment, five tabs named "Notifications" 120 wide, a list row's long words and detail 100 wide. Each stays on one line inside its frame, and no frame grows. Owned by Task 3: `longWordsInASmallFrameStayOnOneLine`.
3. **A second tab bar by a path nobody refuses:** a paste, a duplicate, a move from another screen, grouping it with something. It is merged into the first, nothing is lost below five tabs, and undo brings back what was there. Owned by Task 10: `aTabBarPastedOntoAScreenWithOneJoinsIt`, `groupingATabBarLeavesItOnTheRoot`.
4. **Words that hold the separators:** `Day//Week /`, a title with `(` in its middle, a comma inside a segment, `Home (house) / Search`. They are read tolerantly: empty words dropped, a bracket a symbol only at the end, a comma just a letter. Owned by Task 1: `listWordsAreReadTolerantly`.
5. **A symbol SF Symbols doesn't have,** on a list row or a tab. It is kept as written, drawn as `SystemSymbol.resolve` draws a missing one, and written as given, which still typechecks. Owned by Task 3: `anUnknownSymbolIsDrawnAsTheFallback`; Task 8: `anUnknownSymbolIsKeptAndWritten`.

## File Structure

New files:
- `Layer/Components/PropertySpec+Lists.swift`: `PropertyItem`, `PropertyStorage`, `NumberBounds`, the new keys and the factories for the four types (Task 1).
- `Layer/Components/PropertyWords.swift`: values from words and words from values, `NumberWords`, `TabSymbols` (Task 1).
- `Layer/Components/Kinds/SegmentedControl.swift`, `Slider.swift`, `Stepper.swift`, `PickerMenu.swift`, `ListRow.swift`, `TabBar.swift`: each kind's entry (Tasks 4, 6 to 9).
- `Layer/Tree/TabBars.swift`: the tab bar rule (Task 10).
- `Layer/Chrome/PropertyEditors.swift`: `ListEditing`, `ListEditor`, `IndexMenu`, `NumberEditor`, `SymbolSearch`, `SymbolSearchField`, `ItemsEditor` (Tasks 5, 6, 8, 9).
- Test support: `LayerTests/Support/Picture.swift` (moved, Task 2), `LayerTests/Support/HandMadeRecipes.swift` (Tasks 2, 3), `LayerTests/Support/ComponentShowcase.swift` (Task 4 on).
- Tests, one suite each in `LayerTests/<Suite>.swift`: `PropertyTypeTests`, `ControlRecipeTests`, `PartRecipeTests`, `StandInTests`, `SegmentedControlTests`, `ListAndSelectionTests`, `ComponentRoundTripTests`, `SliderTests`, `StepperAndPickerMenuTests`, `ListRowTests`, `TabBarTests`, `TabBarRuleTests`, `TabViewCodeTests`, `ComponentCodeTests`, `ComponentCoverageTests` and `ComponentBenchmarkTests`.
- Goldens: `LayerTests/Goldens/Code/components-structure.swift.txt` and `components-exact.swift.txt`, and the new variants' `Canvas/canvas-*.png`.

Changed files are listed in each task.

---

### Task 1: The four property types: values, storage, rules and words

**Files:**
- Modify: `Layer/Components/PropertySpec.swift` (the two `PropertyValue` cases and four `PropertyType` cases; `PropertySpec.within`, `modelDescription` and `described(_:)`)
- Create: `Layer/Components/PropertySpec+Lists.swift`, `Layer/Components/PropertyWords.swift`
- Modify: `Layer/Components/PropertySpec+Rules.swift` (`kept`, `isBad`)
- Modify: `Layer/Tree/LayerNode+PropertyCoding.swift` (lists and items as flat keys; a key is read by its storage)
- Modify: `Layer/Tree/LayerNode+Properties.swift` (`Content.keepToEachOther(_:)`, `Content.set(_:to:among:)`; `LayerNode.set(_:to:)` goes through it)
- Modify: `Layer/Components/Catalogue.swift` (`propertyTypes`' doc: each key's first declared type)
- Modify: `Layer/Chrome/PropertyControls.swift` (`formatControl` is nil for the four types; Tasks 5, 6 and 9 replace each nil)
- Modify (clause j): `LayerTests/PropertySpecTests.swift` (`aKeyHasOneTypeWhereverItIsDeclared` becomes `aKeyIsStoredOneWayWhereverItIsDeclared`: every spec for a key has the storage of `Catalogue.propertyTypes[key]`)
- Modify (clause l): `LayerTests/RecipeAgreementTests.swift` (the four types' value pairs, below)
- Test: `LayerTests/PropertyTypeTests.swift`

**Interfaces:**
- Consumes: plan 1's `PropertyKey`, `PropertyValue`, `PropertyType`, `OutlineForm`, `PropertySpec`, `kept(_:)`, `isBad(_:)`, `Content.subscript`, `Content.value(of:)`, `Content(properties:types:)`, `encodeProperties(to:)` and `LayerNode.set(_:to:)`; plan 3's rule that a key beyond the slots, set to its default, holds nothing.
- Produces:
  ```swift
  struct PropertyItem: Hashable, Sendable, Codable { var title: String; var symbol: String }  // {"symbol":…,"title":…}
  extension PropertyValue { case texts([String]); case items([PropertyItem]) }  // an index and a number are .number
  extension PropertyType {
      case texts(maximum: Int)
      case items(maximum: Int)
      /// `range` is the widest it may ever be; `step` is what the Format panel moves it by (nil: 1).
      case number(range: ClosedRange<Double>, step: Double?)
      case index(into: PropertyKey)          // a position in another property's list
      var storage: PropertyStorage { get }
  }
  enum PropertyStorage: Equatable, Sendable { case text, bool, number, shape, image, texts, items }
  /// The two properties of the same node a number is kept between.
  struct NumberBounds: Equatable, Sendable { var lower: PropertyKey; var upper: PropertyKey }
  extension PropertySpec {
      var within: NumberBounds?               // stored, default nil
      var modelDescription: String            // stored, default ""; what a model is told (call 14)
      func described(_ text: String) -> PropertySpec
      static let largestNumber: Double        // 1_000_000
      static func texts(_ key: PropertyKey, default words: [String], maximum: Int, label: String,
                        spokenName: String, outline: OutlineForm) -> PropertySpec
      static func items(default items: [PropertyItem], maximum: Int, label: String, spokenName: String,
                        outline: OutlineForm) -> PropertySpec                       // key .items
      static func number(_ key: PropertyKey, default value: Double?,
                         range: ClosedRange<Double> = -largestNumber...largestNumber, step: Double?,
                         label: String, spokenName: String, outline: OutlineForm,
                         within bounds: NumberBounds? = nil) -> PropertySpec
      static func selection(into list: PropertyKey, label: String, spokenName: String,
                            outline: OutlineForm) -> PropertySpec                    // key .selection, default 0
      /// The value `words` give: as written for text and symbol; split at "/" for texts; items each
      /// `Title (symbol)`, a missing symbol kept by title from `old`, else `TabSymbols.guess`, else "circle";
      /// a number read by `NumberWords.number`. Kept by this spec's rule; nil when nothing is left.
      func value(fromWords words: String, replacing old: PropertyValue?) -> PropertyValue?
      /// `value` as words: texts joined " / ", items "Title (symbol)" joined " / ", numbers by `NumberWords`.
      func words(for value: PropertyValue) -> String
  }
  extension PropertyKey { static let segments, selection, minimum, maximum, step, options, detail, accessory, items: PropertyKey }
  enum NumberWords {
      static func words(_ number: Double) -> String   // "2", "2.5", "0.333"; at most 3 decimals, no trailing zeros
      static func number(_ word: String) -> Double?   // "3", "2.5", "-1"; "40%" is 0.4; nil for one that isn't
  }
  enum TabSymbols {
      static let fallback = "circle"
      static func guess(_ title: String) -> String?   // the table below, by the title trimmed and lower-cased
  }
  extension LayerNode.Content {
      /// Keeps `specs`' values to each other: bounds in order (swapped), each `within` number between them, each
      /// index within its list (held, else default). A number that isn't finite is removed.
      mutating func keepToEachOther(_ specs: [PropertySpec])
      /// Sets `key` among `specs`, kept by its rule, then to the others: a bound set past the other moves the
      /// other to meet it; a `.text` word for an index is the position of that word in its list, ignoring case.
      /// False, and nothing changes, when `specs` has no such key or the value can't be kept.
      @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?, among specs: [PropertySpec]) -> Bool
  }
  ```
- The rules (`kept` and `isBad`):

  | Type | kept | isBad |
  |---|---|---|
  | texts(maximum: m) | each word trimmed, empty ones dropped, cut to m; none left is nil | never |
  | items(maximum: m) | each title trimmed and an empty one dropped; a symbol trimmed, an empty one `circle`; cut to m; none left is nil | never |
  | number(range: r, …) | clamped to r; one that isn't finite is nil | outside r, or not finite |
  | index | rounded to a whole number, at least 0; one that isn't finite is nil | negative, or not finite |

  The wrong case is nil, as for plan 1's types.
- `TabSymbols`' table: home `house`, search `magnifyingglass`, explore `safari`, profile `person`, me `person`, account `person.crop.circle`, settings `gearshape`, inbox `tray`, messages `message`, chat `bubble.left`, notifications `bell`, activity `bell`, favourites `heart`, favorites `heart`, saved `bookmark`, library `books.vertical`, cart `cart`, shop `bag`, feed `newspaper`, news `newspaper`, map `map`, calendar `calendar`, photos `photo`, music `music.note`.
- `RecipeAgreementTests`' pairs for the new types (clause l):
  - texts: its default, and its default with the first word changed to "Alpha";
  - items: its default, and its default with the first title changed to "Alpha";
  - index: 0 and 1;
  - number: its default and that plus its type's step (1 when nil). A lower bound's pair goes down instead, and an upper bound's up, so the value they bound stays inside. A number with no default (the slider's step) pairs none with its type's step.
- Seam: no kind uses these types yet. Tasks 4 to 9 give them their kinds, outline forms, look words, panel controls and A2UI forms.

- [ ] **Step 1: Check the starting point.** Run `xcodegen generate`, then the full unit suite. Expected: TEST SUCCEEDED. Add to the ledger's Log, under "Plan 4", the time and the commit plans 2 and 3 ended on.

- [ ] **Step 2: Write the failing tests** in `PropertyTypeTests` (`@Suite struct PropertyTypeTests`). Specs are built in the test with `outline: .notWritten`.
  - `aListIsTrimmedCutAndNeverEmpty`: with `.texts(maximum: 3)`, `kept(.texts([" Day ", "", "Week", "Month", "Year"])) == .texts(["Day", "Week", "Month"])`. `.texts([])` and `.texts(["  "])` give nil, and `.text("Day")` gives nil.
  - `anItemKeepsATitleAndASymbol`: `[("Home", "house"), ("", "star"), (" Me ", "")]` gives `[Home house, Me circle]`.
  - `aNumberIsKeptInItsRange`: with range 0…10, 12 gives 10 and −3 gives 0; NaN and infinity give nil. `isBad` holds for 12 and NaN, and not for 5.
  - `anIndexIsAWholeNumberFromNone`: 2.6 gives 3, −1 gives 0 and NaN gives nil. `isBad(.number(-1))` holds.
  - `anIndexIsKeptWithinItsList`:
    - `segments` held as `[A, B]` and `selection` 5: after `keepToEachOther`, the selection is 1;
    - with no segments held (default `[Day, Week, Month]`) and a selection of 7, it is 2.
  - `aNumberAndItsBoundsAreKeptInOrder` (Review Focus 1): minimum 10, maximum 0 and value 50 give minimum 0, maximum 10 and value 10. A value of NaN is removed and reads as its default.
  - `settingABoundPastTheOtherMovesTheOther`: with minimum 0 and maximum 10, `set(.minimum, to: .number(20), among:)` makes the maximum 20. Then setting the maximum to 5 makes the minimum 5.
  - `aWordIsResolvedToItsIndex`: `set(.selection, to: .text("week"), among:)` over the default segments gives 1. `.text("Year")` returns false and changes nothing.
  - `listWordsAreReadTolerantly` (Review Focus 4):
    - for texts, `value(fromWords: "Day/ Week //  Month /", replacing: nil) == .texts(["Day", "Week", "Month"])`;
    - `"Day, Week"` gives `.texts(["Day, Week"])`, and `""` gives nil;
    - for items, `"Home (house) / Search / A (b) c (d)"` gives `[Home house, Search magnifyingglass, "A (b) c" d]`.
  - `anItemWithoutASymbolKeepsOrGuessesOne`: replacing `[Home house, Saved bookmark.fill]`, `"Saved / Settings / Wallet"` gives `[Saved bookmark.fill, Settings gearshape, Wallet circle]`.
  - `valuesAreWrittenAsWords`:
    - `.texts(["Day", "Week"])` is `"Day / Week"`, and items are `"Home (house) / Search (magnifyingglass)"`;
    - `NumberWords.words` gives "2", "2.5", "0.333", "0" for −0 and "1000000" for 1e6;
    - `NumberWords.number` gives 0.4 for "40%", and nil for "nan" and "lots".
  - `theNewValuesAreFlatKeys`: types `["segments": .texts(maximum: 5), "items": .items(maximum: 5), "selection": .index(into: "segments"), "maximum": .number(range: -1e6...1e6, step: 1)]`. `{"items":[{"symbol":"house","title":"Home"}],"maximum":10,"segments":["Day","Week"],"selection":1}` reads into `others` and is written back as the same bytes, with sorted keys.
  - `aValueOfTheWrongShapeIsntRead`: `{"segments":"Day"}` and `{"items":[{"symbol":"house"}]}` throw.
  - `everyGuessedSymbolExists`: `UIImage(systemName:)` isn't nil for every symbol in `TabSymbols`' table, nor for `TabSymbols.fallback`.

- [ ] **Step 3: Run them.** Run `PropertyTypeTests`. Expected: FAIL to build (`PropertyItem` doesn't exist).

- [ ] **Step 4: Implement the types, the rules, the words and the coding.** Then build. Every exhaustive switch over `PropertyType` or `PropertyValue` the compiler names is handled: for real in the coding, the rules and `propertiesObject`, and as nil in `formatControl`, with a comment naming the task that replaces it. Make the clause (j) and (l) changes.

- [ ] **Step 5: Run them.** Run `PropertyTypeTests`, `PropertySpecTests`, `PropertyStoreTests`, `PropertyRulesTests`, `PropertyGoldenTests` and `RecipeAgreementTests`, then the full unit suite. Then run both harness checks. Expected: PASS, every encoded golden byte for byte, and both harnesses build.

- [ ] **Step 6: Commit.** Message: `Four property types join the seven: lists of words, lists of titled symbols, numbers within a range or between two other properties, and a position in a list, each a flat key with its rule and its words, and a key now held one way wherever it is declared`

---

### Task 2: Controls as recipe view types: picker, labeled content, slider, stepper

**Files:**
- Modify: `Layer/Components/Recipe.swift` (`picker`, `slider`, `stepper`, `labeledContent`, `PickerForm`; `boundProperties` looks into nested steps)
- Modify: `Layer/Model/RecipeReading.swift` (the readings below)
- Modify: `Layer/Canvas/RecipeView.swift` (each stand-in; `isPart`)
- Modify: `Layer/Code/RecipePrinter.swift` (each view type; `sizesItself`)
- Create: `LayerTests/Support/Picture.swift` (moved from `NodeViewTests`, clause n, with `count(near:in:within:)` added), `LayerTests/Support/HandMadeRecipes.swift`
- Modify (clause n): `LayerTests/NodeViewTests.swift` (its private `Picture` removed)
- Modify: `LayerTests/GeneratedCodeExportTests.swift` (writes the folder `view-types--alone`, below)
- Test: `LayerTests/ControlRecipeTests.swift`, `LayerTests/StandInTests.swift`

**Interfaces:**
- Consumes: plan 2's `Recipe`, `Recipe.Step`, `Value`, `Modifier`, `Condition`, `Target`, `Frame`, `RecipeReading`, `RecipeView(step:reading:isLaidOut:)`, `RecipePrinter.lines(_:for:at:frames:)`, `sizesItself(_:across:)` and `SwiftUICodeGenerator.literal(_:)`; Task 1's types and `NumberWords`.
- Produces:
  ```swift
  extension Recipe.ViewType {
      case picker(label: Recipe.Value, options: Recipe.Value, selection: Recipe.Value, style: Recipe.PickerForm)
      case slider(value: Recipe.Value, minimum: Recipe.Value, maximum: Recipe.Value, step: Recipe.Value)
      case stepper(label: Recipe.Value, value: Recipe.Value, minimum: Recipe.Value, maximum: Recipe.Value, step: Recipe.Value)
      case labeledContent(label: Recipe.Value, content: [Recipe.Step])
  }
  extension Recipe { enum PickerForm: Equatable, Sendable { case segmented, menu } }
  extension RecipeReading {
      func texts(_ value: Recipe.Value) -> [String]                       // held, else default; [] for none
      func index(_ value: Recipe.Value, in list: Recipe.Value) -> Int     // within the list; 0 for an empty one
      /// A `.number` property held, else its default, kept between `range` of its spec's `within`;
      /// a fraction as plan 2 reads it.
      func number(_ value: Recipe.Value) -> Double
      func range(_ minimum: Recipe.Value, _ maximum: Recipe.Value) -> ClosedRange<Double>  // in order, finite
      func step(_ value: Recipe.Value) -> Double?                         // nil when none, not finite or not positive
      func labelWithValue(_ label: Recipe.Value, _ value: Recipe.Value) -> String  // "Guests: 2"; "2" with no words
  }
  // RecipeView: `isPart: Bool = false`. A part is drawn at its own size, not filling the node's frame.
  enum HandMadeRecipes {                                                // test support
      struct Made { var name: String; var step: Recipe.Step; var node: LayerNode; var size: CGSize }
      /// Recipes bound to keys no kind declares, on a `.text` node holding each value in `others`.
      static func controls() -> [Made]                                  // Task 3 adds `parts()`
  }
  extension Picture {
      /// How many pixels in `rect` are within `tolerance` of `hex` in every channel.
      func count(near hex: Int, in rect: CGRect, within tolerance: Int = 48) -> Int
  }
  ```
- A key no spec declares reads what is held, with no default. So the hand-made recipes need no kind.
- What the printer writes (each value through `literal(_:)` and `NumberWords`):
  - segmented: `Picker("<label, else the kind's name>", selection: .constant(<i>)) {`, then a line `Text("<word>").tag(<n>)` per word, then `}` and `.pickerStyle(.segmented)`;
  - menu: the same, with `.pickerStyle(.menu)`;
  - labeled content: `LabeledContent("<label>") {`, its content's lines, `}`;
  - slider: `Slider(value: .constant(<v>), in: <lo>...<hi>)`, or `…, step: <s>)` when a step is held. `<v>` always has a decimal point (`30.0`), so `V` is inferred as `Double`;
  - stepper: `Stepper("<label with value>", value: .constant(<v>), in: <lo>...<hi>)`, with `, step: <s>` when it isn't 1. When any of the four numbers isn't whole, `<v>` has a decimal point.
  - `sizesItself` is true across and false down for all four.
- The canvas stand-ins, in `Theme`'s palette (call 13):
  - **segmented:**
    - a track: a continuous rounded rectangle of radius `min(9, h/2)` in `Theme.segmentTrack` (#E8E5DE);
    - equal segments, the chosen one a white pill inset 2, of radius 2 less than the track's, with a shadow (black 12%, radius 2, y 1);
    - words 13 pt in `Theme.inkTint`, the chosen one semibold, one line, shrinking to 0.6.
  - **menu:** the chosen option at the node's font size, then `chevron.up.chevron.down` at 0.75 of it, semibold, both in the node's tint, 4 apart, trailing.
  - **labeled content:** the label leading (the node's font and text colour, one line, shrinking to 0.6), at least 8 of room, then the content as parts.
  - **slider:**
    - a track 4 tall in `Theme.dividerLine` (#E2DFD8), tinted from its start to the knob's middle;
    - a white knob `min(h, 28)` across, with the toggle knob's shadow;
    - the knob's middle at `r + f(w − 2r)`, where f is the value's share of its range, and 0 for a range of nothing.
  - **stepper:**
    - the label with its value leading (the node's font and text colour, one line, shrinking to 0.6);
    - 8 of room, then trailing a capsule `94 × min(h, 32)` in `Theme.segmentTrack`;
    - a 1 pt divider half the capsule's height in `Theme.controlOutline` (#B8B5AE) at its middle;
    - `minus` and `plus` at 15 pt, medium, `Theme.inkTint`, in the middle of each half.
- `GeneratedCodeExportTests`' new folder `view-types--alone` holds `ViewTypes.swift`: `import SwiftUI` and, for each made recipe n, `struct HandMadeRecipe<n>: View { var body: some View { … } }`, its body the printer's lines at `.laidOut` with frames `[]`.
- Seam: Task 3 adds the parts' view types. Tasks 4, 6 and 7 bind these to real kinds.

- [ ] **Step 1: Move `Picture`** into `LayerTests/Support/Picture.swift` unchanged but `internal`, and add `count(near:in:within:)`. Run `NodeViewTests`. Expected: PASS, unchanged.

- [ ] **Step 2: Write `HandMadeRecipes.controls()`**, each node a `.text` node with its values in `others` under keys of its own (`"words"`, `"chosen"`, `"level"`, `"low"`, `"high"`, `"every"`), and its tint #FF0000. In this table and Task 3's, a quoted key stands for `.property(<key>)`, and `text(<key>)` for `.text(.property(<key>), fit: .top)`.

  | name | step | values | size |
  |---|---|---|---|
  | `segmented` | `picker(label: .literal(.text("Period")), options: "words", selection: "chosen", .segmented)`, modifiers `labelsHidden`, `frame` | words Day / Week / Month, chosen 1 | 300 × 32 |
  | `menu` | `labeledContent(label: .literal(.text("Sort by")), content: [step])`, where step is `picker(label: .literal(.text("Sort by")), options: "words", selection: "chosen", .menu)` with `labelsHidden` | words Newest / Oldest / Price, chosen 0 | 300 × 44 |
  | `slider` | `slider(value: "level", minimum: "low", maximum: "high", step: "every")` | level 0.25, low 0, high 1 | 300 × 28 |
  | `slider-stepped` | the same | level 30, low 0, high 100, every 5 | 300 × 28 |
  | `stepper` | `stepper(label: .literal(.text("Guests")), value: "level", minimum: "low", maximum: "high", step: "every")` | level 2, low 0, high 10 | 300 × 32 |
  | `stepper-halves` | the same | level 2.5, low 0, high 10, every 0.5 | 300 × 32 |
  | `odd` | the slider's and stepper's steps | low 10, high 0, level NaN, every −1, chosen 9, words `[]` | 300 × 32 |

- [ ] **Step 3: Write the failing tests** in `ControlRecipeTests` (`@Suite struct ControlRecipeTests`):
  - `aSegmentedPickerIsWrittenWithATaggedTextPerSegment`: `segmented`, printed at `.laidOut` with frames `[".frame(width: 300, height: 32)"]`, is exactly `Picker("Period", selection: .constant(1)) {`, then `Text("Day").tag(0)`, `Text("Week").tag(1)` and `Text("Month").tag(2)` indented four, then `}`, `.pickerStyle(.segmented)`, `.labelsHidden()` and the frame line.
  - `aMenuPickerIsWrittenInsideLabeledContent`: `menu` starts `LabeledContent("Sort by") {`. It holds `Picker("Sort by", selection: .constant(0)) {` indented four, and `.pickerStyle(.menu)` and `.labelsHidden()` inside the braces.
  - `aSliderIsWrittenWithItsRangeAndADecimalValue`:
    - `slider` is `Slider(value: .constant(0.25), in: 0...1)`;
    - `slider-stepped` is `Slider(value: .constant(30.0), in: 0...100, step: 5)`.
  - `aStepperIsWrittenWithItsLabelValueAndRange`:
    - `stepper` is `Stepper("Guests: 2", value: .constant(2), in: 0...10)`;
    - `stepper-halves` is `Stepper("Guests: 2.5", value: .constant(2.5), in: 0...10, step: 0.5)`;
    - level 2 with every 0.5 writes `.constant(2.0)`.
  - `oddValuesArePrintedAsAValidRange` (Review Focus 1): `odd`'s slider is `Slider(value: .constant(0.0), in: 0...10)` and its stepper `Stepper("Guests: 0", value: .constant(0), in: 0...10)`. Its segmented picker has `selection: .constant(0)` and no `Text` line.
  - `wordsAreWrittenAsSwiftLiterals`: a segment `Say "hi" \ 👋` is written `Text("Say \"hi\" \\ 👋").tag(0)`.
  - `aRecipeBindsWhatItsPartsBind`: `menu`'s `boundProperties` holds "words" and "chosen".

- [ ] **Step 4: Write the failing pixel tests** in `StandInTests` (`@MainActor @Suite struct StandInTests`). Each draws `RecipeView(step:reading:isLaidOut: true)` of a made recipe, framed to its size, through `Picture(of:)`:
  - `theChosenSegmentIsAWhitePill`: `segmented` shows #FFFFFF at (150, 4), and #E8E5DE at (50, 4) and (250, 4).
  - `theSliderIsFilledToItsValue`: `slider` shows #FF0000 at (40, 14), #FFFFFF at (82, 14) and #E2DFD8 at (200, 14).
  - `theStepperHasTwoHalves`:
    - `stepper` shows #E8E5DE at (216, 6) and (290, 6), and #B8B5AE at (253, 16);
    - each half (x 206–253 and 253–300) has dark pixels (red under 128);
    - the label's region (x 0–200) has dark pixels.
  - `thePickersChevronsAreInTheTint`: `menu` has more than 10 pixels near #FF0000 in x 270–300, and none in x 0–120.
  - `aControlDrawsOddValuesWithoutTrapping` (Review Focus 1): `odd`'s three steps draw a picture of their size, and the slider's knob lies inside the frame.
  - `everyControlDrawsAtAnySize`: each made recipe at 0 × 0, 1 × 300 and 300 × 1 draws without trapping.

- [ ] **Step 5: Run them.** Run `ControlRecipeTests` and `StandInTests`. Expected: FAIL to build (`Recipe.ViewType.picker` doesn't exist).

- [ ] **Step 6: Implement the view types, their readings, their stand-ins and their printing,** and the `view-types--alone` folder.

- [ ] **Step 7: Run them.** Run `ControlRecipeTests`, `StandInTests`, `RecipeTests`, `RecipeViewTests`, `RecipePrinterTests`, `RecipeGoldenTests` and `NodeViewTests`, then the full unit suite. Then run the typecheck. Expected: PASS, every PNG and code golden unchanged, and `N files typecheck` with `ViewTypes.swift` among them.

- [ ] **Step 8: Commit.** Message: `Recipes gain a segmented and a menu picker, labeled content, a slider and a stepper: the canvas draws each as a stand-in in Layer's palette, the printer writes the native control with a valid range whatever it holds, and hand-made recipes of each typecheck`

---

### Task 3: Parts as recipe view types: label, row, spacer, glyph, tab bar

**Files:**
- Modify: `Layer/Components/Recipe.swift` (`label`, `hStack`, `spacer`, `glyph`, `tabBar`; `Step.when`; `Condition.has` and `.equals`; `Value.role`, `ColourRole`; `Modifier.lineLimit`)
- Modify: `Layer/Model/RecipeReading.swift` (`items`, `symbol`; `holds` for the two conditions)
- Modify: `Layer/Canvas/RecipeView.swift` (each stand-in; a part honours `font`, `foregroundStyle` and `lineLimit`, call 11)
- Modify: `Layer/Code/RecipePrinter.swift` (each view type; a step whose `when` doesn't hold isn't written; `isTabBar`)
- Modify: `LayerTests/Support/HandMadeRecipes.swift` (`parts()`), `LayerTests/GeneratedCodeExportTests.swift` (`ViewTypes.swift` holds the parts too)
- Test: `LayerTests/PartRecipeTests.swift`; `LayerTests/StandInTests.swift` (more tests)

**Interfaces:**
- Consumes: Task 2's `isPart`, `HandMadeRecipes`, `Picture.count(near:in:within:)`; `SystemSymbol.resolve`.
- Produces:
  ```swift
  extension Recipe.ViewType {
      case label(title: Recipe.Value, symbol: Recipe.Value)       // a Text when the symbol is none
      case hStack([Recipe.Step], spacing: CGFloat)
      case spacer
      case glyph(Recipe.Value)                                   // an SF Symbol set in text, sized by its font
      case tabBar(items: Recipe.Value, selection: Recipe.Value)
  }
  extension Recipe.Step { var when: Recipe.Condition }             // stored, default .always; honoured for parts
  extension Recipe.Condition {
      case has(PropertyKey)                                      // holds a value that isn't empty
      case equals(PropertyKey, PropertyValue)                    // reads as this value
  }
  extension Recipe.Value { case role(Recipe.ColourRole) }
  extension Recipe { enum ColourRole: Equatable, Sendable { case secondary, tertiary } }
  extension Recipe.Modifier { case lineLimit(Int) }
  extension RecipeReading {
      func items(_ value: Recipe.Value) -> [PropertyItem]
      func symbol(_ value: Recipe.Value) -> String?              // nil when none or empty
  }
  extension RecipePrinter { static func isTabBar(_ recipe: Recipe) -> Bool }   // its root is `.tabBar`
  ```
- What the printer writes:
  - label: `Label("<title>", systemImage: "<symbol>")`, or `Text("<title>")` when there is no symbol;
  - hStack: `HStack(spacing: <s>) {`, the steps whose `when` holds, `}`;
  - spacer: `Spacer()`;
  - glyph: `Image(systemName: "<name>")`;
  - `.role`: `.foregroundStyle(.secondary)` and `.foregroundStyle(.tertiary)`;
  - lineLimit: `.lineLimit(<n>)`;
  - tabBar, written only when a writer is given a tab bar as a leaf (Task 10 writes a screen's as a `TabView`): `HStack(spacing: 0) {`, then per item `VStack(spacing: 2) {`, `Image(systemName: "<symbol>")`, `Text("<title>")` with `.font(.caption2)`, `}`, `.frame(maxWidth: .infinity)`, and `.foregroundStyle(.tint)` for the chosen item or `.foregroundStyle(.secondary)` for the others; then `}`.
  - `sizesItself` is true across and false down for `hStack`, and false both ways for `tabBar`.
- The canvas stand-ins:
  - label: the symbol, then the title, 8 apart, both in the font and colour the part reads;
  - glyph: `SystemSymbol.resolve(name)` at the part's font;
  - role colours: secondary `Theme.label` (#9A9892), tertiary `Theme.controlOutline` (#B8B5AE);
  - **tab bar:**
    - a rounded rectangle of radius h/2 in `Theme.panel` (#FBFAF5), with a 1 pt stroke in `Theme.dividerLine` and a shadow (black 8%, radius 8, y 2);
    - equal columns, each its symbol at 0.36 h pt medium over its title at 10 pt medium, 2 apart;
    - the chosen item in the node's tint and the others in `Theme.label`, each title one line, shrinking to 0.6.
- Seam: Task 8's list row and Task 9's tab bar bind these.

- [ ] **Step 1: Write `HandMadeRecipes.parts()`:**

  | name | step | values | size |
  |---|---|---|---|
  | `row` | `hStack([label(title: "words", symbol: "mark"), spacer, text("note") + foregroundStyle(.role(.secondary)), lineLimit(1) when .has("note"), glyph(.literal(.text("chevron.right"))) + font(.textStyle(".footnote", at: 13)), foregroundStyle(.role(.tertiary)) when .equals("end", .text("chevron"))], spacing: 12)` | words "Notifications", mark "bell", note "On", end "chevron" | 300 × 44 |
  | `row-plain` | the same | words "Notifications" only | 300 × 44 |
  | `bar` | `tabBar(items: "tabs", selection: "chosen")` | tabs Home house / Search magnifyingglass / Profile person, chosen 1, tint #FF0000 | 300 × 56 |
  | `long` | `row`, `bar` and Task 2's `segmented` | a 40-letter word in each; five tabs named "Notifications"; the row's detail 30 letters long | 100–120 wide |
  | `unknown` | `row` and `bar` | mark "nope.nope"; a tab with symbol "nope.nope" | 300 × 44 / 56 |

- [ ] **Step 2: Write the failing tests** in `PartRecipeTests` (`@Suite struct PartRecipeTests`):
  - `aRowOfPartsIsWrittenInOrder`: `row` is `HStack(spacing: 12) {`, then `Label("Notifications", systemImage: "bell")`, `Spacer()`, `Text("On")` with `.foregroundStyle(.secondary)` and `.lineLimit(1)`, and `Image(systemName: "chevron.right")` with `.font(.footnote)` and `.foregroundStyle(.tertiary)`, then `}`.
  - `aPartIsWrittenOnlyWhenItsConditionHolds`: `row-plain` writes `Text("Notifications")`, `Spacer()` and nothing else in the stack.
  - `aTabBarLeafIsWrittenAsARowOfItems`: `bar` has three `VStack(spacing: 2) {` blocks. The second is followed by `.foregroundStyle(.tint)` and the others by `.foregroundStyle(.secondary)`.
  - `aTabBarIsKnownByItsRoot`: `isTabBar` holds for a recipe whose root is `bar`'s step, and not for `row`'s.
  - `aConditionReadsTheNode`: `.has("note")` holds for `row` and not for `row-plain`; `.equals("end", .text("chevron"))` holds for `row` only.

- [ ] **Step 3: Write the failing pixel tests** in `StandInTests`:
  - `theListRowsChevronIsShownOnlyWithIt`: `row` has more than 5 pixels near #B8B5AE in x 284–300, and `row-plain` has none.
  - `theTabBarsChosenItemIsTinted`: `bar` has more than 20 pixels near #FF0000 in x 100–200, and none in x 0–100 or 200–300.
  - `longWordsInASmallFrameStayOnOneLine` (Review Focus 2): each `long` step, drawn at its size inside a frame twice as tall and aligned to the top, has no dark pixel below its own height.
  - `anUnknownSymbolIsDrawnAsTheFallback` (Review Focus 5): `unknown` draws as the same steps with the symbol `SystemSymbol.resolve("nope.nope")` gives, pixel for pixel.
  - `everyPartDrawsAtAnySize`: each made part at 0 × 0, 1 × 300 and 300 × 1 draws without trapping.

- [ ] **Step 4: Run them.** Run `PartRecipeTests` and `StandInTests`. Expected: FAIL to build (`Recipe.ViewType.label` doesn't exist).

- [ ] **Step 5: Implement the view types, conditions, roles and stand-ins,** and add `parts()` to `ViewTypes.swift`.

- [ ] **Step 6: Run them.** Run `PartRecipeTests`, `StandInTests`, `ControlRecipeTests`, `RecipeTests`, `RecipeViewTests`, `RecipeGoldenTests` and `NodeViewTests`, then the full unit suite. Then run the typecheck. Expected: PASS, every golden unchanged, and `N files typecheck`.

- [ ] **Step 7: Commit.** Message: `Recipes gain parts: a label, a row of parts each written only when its condition holds, a spacer, a glyph and a tab bar, with secondary and tertiary colours and a line limit the canvas honours on parts; long words stay on one line and a missing symbol draws as the fallback`

---

### Task 4: Segmented control: in the catalogue, drawn, written, and read as words

**Files:**
- Modify: `Layer/Model/Design.swift` (`case segmentedControl` after `card`)
- Create: `Layer/Components/Kinds/SegmentedControl.swift`
- Modify: `Layer/Components/Catalogue.swift` (its line in `spec`)
- Modify: `Layer/Components/PropertySpec.swift` (`OutlineForm.selected`)
- Modify: `Layer/Components/ComponentSpec.swift` (`hasWords`)
- Modify: `Layer/Tree/LookWords.swift`:
  - `Look.named`;
  - `selected <words>` read at step 5, keeping its case;
  - a pattern's value applied only to a kind whose property is written in its form (call 7);
  - `words(for:)` writes `selected <word>` when it isn't the default.
- Modify: `Layer/Tree/LayerNode+Properties.swift` (`writtenWords` for lists through `words(for:)`; `setWords(_:)`)
- Modify: `Layer/Tree/Outline.swift` (`leaf`: the words through `setWords`; words not given leave the property as plan 1 leaves it, its placeholder, or its default for a list)
- Create: `LayerTests/Support/ComponentShowcase.swift`
- Modify: `LayerTests/Support/RecipeShowcase.swift` (variants `segmentedControl` and `segmentedControl-standard`)
- Re-record: `ComponentKinds.txt` (its section), `NaturalSizes.txt` (its line), `Code-kinds.txt` (its sections), `Canvas/canvas-segmentedControl*.png` (new)
- Modify (clause h): `PropertySpecTests`, `NaturalSizingTests`, `RecipeTests`, `RecipePrinterTests`, `LibraryEntryTests` (the kind's rows); (clause l) `RecipeAgreementTests` (row: segmentedControl | name | the code, "its picker's label is hidden, and written for VoiceOver")
- Test: `LayerTests/SegmentedControlTests.swift`, `LayerTests/ComponentRoundTripTests.swift`

**Interfaces:**
- Consumes: Tasks 1 and 2; plan 1's `wordsKey`, `writtenWords`, `LookWords.words(for:)`, `Look.Part.property`; plan 2's `ComponentSpec` fields, `LibraryEntry`, `RecipeShowcase`; plan 3's `defaultSizing`.
- Produces:
  ```swift
  extension OutlineForm { case selected }               // `selected <the word at its index>`
  extension Look {
      /// Values read by a pattern (`selected Week`; Task 6 adds `value 3`, `from 1 to 10`, `step 5`, and
      /// `<name> <words>`), applied only to a kind whose property is written in that pattern's form.
      var named: [PropertyKey: PropertyValue]
  }
  extension ComponentSpec { var hasWords: Bool { get } }   // it has a property at its words key
  extension LayerNode {
      /// Sets its words key from `words` (`PropertySpec.value(fromWords:replacing:)`), kept to its other
      /// properties. False when it has no words property, or nothing is left.
      @discardableResult mutating func setWords(_ words: String) -> Bool
  }
  enum ComponentShowcase {                              // test support; each kind task adds its leaf
      /// The new kinds' leaves holding values none has by default, ids `PropertyShowcase.id(400 + n)`, each at
      /// (20, 60 + 56 × (n − 1)), 353 wide and its natural height, fixed both ways.
      static func leaves() -> [LayerNode]
  }
  ```
- The entry, `Catalogue.segmentedControl`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "Segmented Control", "rectangle.split.3x1.fill", "segmentedControl" |
  | writtenNames | segmented control, segmented picker, segments, segment control |
  | isAskedForOnScreens | false |
  | size, minimumSize, hasFixedHeight | `.fixed(353 × 32)`, 96 × 24, true |
  | runsAcross, fillsWrittenWidth | true, true |
  | fontSize, traits | `.points(13)`, `[.border]` |
  | properties | `.texts(.segments, default: ["Day", "Week", "Month"], maximum: 5, label: "Segments", spokenName: "segments", outline: .words)`; `.selection(into: .segments, label: "Selected", spokenName: "selected segment", outline: .selected)` |
  | natural | `.widthOffered(ideal: 353, height: 32)` |
  | recipe | `picker(label: .name, options: .property(.segments), selection: .property(.selection), style: .segmented)`, modifiers `labelsHidden` and `frame`; frame `.sizeOrFill`, `.size` |
  | library | controls, 60; variant `segmentedControl`: "Segmented Control", keywords segments, switcher, filter, picker |
  | exposure | `[]` (Task 5) |

  Each property's `modelDescription`: "Its segments' words, left to right." and "Which segment is chosen, counted from 0."
- ComponentShowcase leaf 1: segments List / Grid / Map / Saved, selection 2, name "View".

- [ ] **Step 1: Write the failing tests** in `SegmentedControlTests` (`@Suite struct SegmentedControlTests`):
  - `theSegmentedControlIsAsTheCatalogueSays`:
    - its entry's fields equal the table;
    - it isn't among the kinds with `isAskedForOnScreens`, and its `sketchHint` is nil;
    - `LookWords.kind(named:)` of each written name is `.segmentedControl`.
  - `aNewOneReadsItsDefaults`: `LayerNode.standard(.segmentedControl)` has `content.others` empty, a frame of 353 × 32, `writtenWords == "Day / Week / Month"` and `LookWords.words(for:) == []`.
  - `anOutlineLineGivesItsSegmentsAndChoice`:
    - `segmented control: List / Grid / Map [selected map]` gives segments List, Grid, Map and selection 2;
    - `segmented control` and `segmented control: ` give the defaults;
    - `segments: A / B / C / D / E / F` gives the first five;
    - `[selected Year]` sets nothing;
    - the leaf fills across and fits down.
  - `aChoiceIsWrittenAsItsWord`:
    - ComponentShowcase's leaf gives `LookWords.words(for:) == ["selected Map"]` and `writtenWords == "List / Grid / Map / Saved"`;
    - `selected` alone, and `off`, leave a segmented control alone.
- [ ] **Step 2: Write the failing test** in `ComponentRoundTripTests` (`@Suite struct ComponentRoundTripTests`, `@MainActor`). `everyNewKindReadsBackFromItsPicture`, for each of `ComponentShowcase.leaves()`:
  - Capture the canvas picture of a free iPhone screen holding the leaf, and take its element's kind word, text and look.
  - Read `row: <kind>: <text> [<look, …>]` with `Outline.parse(_:isComplete: true)`, as plan 1's `whatThePictureWritesTheOutlineReadsBack` does.
  - The leaf read has the same kind, and every property not `.notWritten` reads as the leaf's.
- [ ] **Step 3: Run them.** Run `SegmentedControlTests` and `ComponentRoundTripTests`. Expected: FAIL to build (`ElementKind.segmentedControl` doesn't exist).
- [ ] **Step 4: Implement the case, the entry, `.selected`, `Look.named`, `hasWords`, `setWords`, the outline's leaf and the showcase leaf.** Build, and handle each exhaustive switch over `ElementKind` the compiler names from the entry, not by a case of its own. Add the two `RecipeShowcase` variants (the showcase leaf, and `standard(.segmentedControl)` at 353 × 32).
- [ ] **Step 5: Re-record and read.**
  - Re-record `ComponentKinds.txt`. `git diff -U0` shows only lines added, at the end.
  - Run `RecipeGoldenTests` with `TEST_RUNNER_LAYER_RECORD_RECIPES` and copy the two new PNGs, `NaturalSizes.txt` and `Code-kinds.txt`. `git diff -U0` shows `NaturalSizes.txt` gaining one line, and `Code-kinds.txt` gaining sections only.
  - Look at the PNGs: a grey track, the chosen segment a white pill.
- [ ] **Step 6: Run them.** Run `SegmentedControlTests`, `ComponentRoundTripTests`, `ComponentCatalogueTests`, `RecipeGoldenTests`, `RecipeAgreementTests`, `RecipeViewTests`, `RecipePrinterTests`, `PropertySpecTests`, `PropertyLookWordsTests`, `PropertyOutlineTests`, `OutlineTests`, `LookWordTests` and `AddedLeafTests`, then the full unit suite. Then run the typecheck and both harness checks. Expected: PASS, and `N files typecheck` with the segmented control written in `every-leaf-in-a-column` and `every-leaf-on-a-free-root`.
- [ ] **Step 7: Commit.** Message: `The segmented control joins the catalogue: drawn as a track with the chosen segment a white pill, written as a segmented Picker, placed from the Library, and read and written as its segments' words with the chosen one as selected <word>`

---

### Task 5: Lists and selections in the Format panel, A2UI, Siri, voice and Get Design Layout

**Files:**
- Modify: `Layer/Chrome/PropertyControls.swift` (`.list`, `.indexMenu`; `formatControl` for texts and index)
- Create: `Layer/Chrome/PropertyEditors.swift` (`ListEditing`, `ListEditor`, `IndexMenu`)
- Modify: `Layer/Components/A2UIMapping.swift` (`readsForeign`; `.options`, `.chosen`), `Layer/Components/Catalogue.swift` (`kind(forA2UIComponent:variant:)` passes over a mapping that doesn't read foreign components)
- Modify: `Layer/Components/Kinds/SegmentedControl.swift` (its `a2ui`, and `exposure: [.hostedVoice, .onDeviceVoice, .siri]`)
- Modify: `Layer/A2UI/A2UIExporter.swift` (the two forms), `Layer/A2UI/A2UIImporter.swift` (in `start(_:)`, a component whose trusted Layer look names a kind mapped to that component is read by the mapping, before any other reading)
- Modify: `Layer/Intents/LayerEntities.swift` (`case segmentedControl`, "Segmented Control"; `ElementEntity.text` is `writtenWords`), `Layer/Intents/DesignActions.swift` (`DesignDescriber.describe` says `writtenWords`)
- Modify: `Layer/Intents/ElementIntents.swift`:
  - the kind parameter's list gains "segmented control" before "or sticky note";
  - the Text parameter gains "For a list, the words separated by /, such as Day / Week / Month.";
  - the Look parameter gains ", selected Week" after "opacity 50%";
  - `node(_:text:symbol:colour:look:in:)` sets the words with `setWords`.
- Modify: `Layer/Intents/ScreenIntents.swift`:
  - "Kinds:" gains "segmented control";
  - the look sentence gains ", selected Week" after "border red";
  - a new sentence before "Or give A2UI": "Write a list's words separated by /, such as segmented control: Day / Week / Month."
- Modify: `Layer/Voice/VoiceTools.swift`:
  - `addElement`'s kind guide ends "…, avatar, text, segmented control.";
  - `setText`'s text guide becomes "The new words, exactly as they should appear. For a list, words separated by /.";
  - `styleElement`'s look guide gains "selected Week (a choice), " before "pin bottom".
- Modify: `Layer/Voice/VoiceToolbox+Elements.swift` (`addElement` sets the words with `setWords`; `setText` asks `spec.hasWords` and sets with `setWords`)
- Modify: `Layer/Intents/DesignLayoutWriter.swift` (call 22)
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test)
- Re-record: `ComponentKinds.txt` (the segmented control's "layout data" line only)
- Modify (clause h): `PropertyControlTests`, `A2UIMappingTests`; (clause i) `CatalogueLiteralTests.voiceRefusesWithTheKindsItCanAdd`; (clause l) `CatalogueLiteralTests.siriNamesEveryPropertyLookWord` (`.selected` needs the word "selected")
- Test: `LayerTests/ListAndSelectionTests.swift`; `LayerTests/ComponentRoundTripTests.swift` (A2UI)

**Interfaces:**
- Consumes: Tasks 1 and 4; plan 1's `PropertyControl`, `PropertyControls`, `A2UIMapping`, `propertiesObject`; plan 2's `Exposure` and `CatalogueLiteralTests`; plan 3's `AddElementIntent.node(_:text:symbol:colour:look:in:)` and `LayerNode.standard(_:in:symbol:)`.
- Produces:
  ```swift
  extension PropertyControl {
      case list(label: String, maximum: Int)             // rows of fields, Add and Remove
      case indexMenu(label: String, into: PropertyKey)   // a menu of the list's words
  }
  enum ListEditing {
      static func newWord(after list: [String]) -> String         // "Option <count + 1>"
      static func canAdd(_ count: Int, maximum: Int) -> Bool
      static func canRemove(_ count: Int) -> Bool                 // more than one
  }
  extension A2UIMapping { var readsForeign: Bool }               // stored, default true
  extension A2UIMapping.Form {
      case options                     // a list as [{"label": word, "value": "<index>"}]
      case chosen(in: PropertyKey)     // an index as ["<index>"]; reading, a value not an index finds its option
  }
  ```
- The mapping: `ChoicePicker`, `readsForeign: false`. Its fields:
  - `label`: `.name`, `.plain(absent: nil)`;
  - `variant`: `.fixed("mutuallyExclusive")`;
  - `displayStyle`: `.fixed("chips")`;
  - `options`: `.property(.segments)`, `.options`;
  - `value`: `.property(.selection)`, `.chosen(in: .segments)`.
- Get Design Layout: every property of the kind whose key isn't a slot or `aspect` is written under its key, held or default (call 22).
- Voice's reply when `setText`'s words leave a list empty, said with `failed` (exact text): `"<handle> needs at least one word, so its <spokenName> stay as they were."`

- [ ] **Step 1: Write the failing tests** in `ListAndSelectionTests` (`@Suite struct ListAndSelectionTests`, `@MainActor`). Voice runs on a bench as `VoiceToolsTests` builds one.
  - `theFormatPanelOffersAListAndAMenu`: the segmented control's controls are `[.list(label: "Segments", maximum: 5), .indexMenu(label: "Selected", into: .segments)]`.
  - `aListIsEditedButNeverEmptied`: `newWord(after: ["A", "B"]) == "Option 3"`; `canAdd(5, maximum: 5)` is false; `canRemove(1)` is false and `canRemove(2)` true.
  - `aSegmentedControlGoesThroughA2UI`:
    - Export a column screen holding ComponentShowcase's leaf. Its component is `ChoicePicker` with `variant` "mutuallyExclusive", `displayStyle` "chips", `label` "View", `options` `[{"label":"List","value":"0"}, …]` and `value` `["2"]`.
    - Imported with `importJSON(_:)`, it is the same leaf.
    - Imported with `trustsLayerLook: false`, it reads as today's column: a text "View", then four rows of a radio and a text, the third on.
  - `aChosenValueThatIsntAnIndexIsFoundByItsOption`: a trusted `ChoicePicker` with Layer's kind `segmentedControl`, options valued "d" and "w", and value `["w"]` reads selection 1.
  - `aForeignChoicePickerReadsAsToday`: one without Layer's kind gives the column of radios, as `A2UIImportTests` has it.
  - `siriAddsASegmentedControlWithItsSegments`: `AddElementIntent.node(.segmentedControl, text: "Day / Week", symbol: nil, colour: nil, look: "selected week", in: nil)` has segments Day, Week and selection 1.
  - `voiceAddsAndChoosesASegment`:
    - `addElement(kind: "segmented control", text: "Day / Week / Month / Year")` gives four segments;
    - `styleElement(element:, look: "selected Year")` gives selection 3.
  - `voiceRewordsTheSegmentsAndTheChoiceStaysInTheList` (spec Edge cases): then `setText(element:, text: "A / B")` gives segments A, B and selection 1.
  - `anEmptyListIsTheDefault`: `setText(element:, text: " / ")` leaves the segments as they were, and replies "E1 needs at least one word, so its segments stay as they were." (with the element's handle). An outline line `segmented control: /` gives the default segments.
  - `getDesignLayoutTellsTheSegments`: a segmented control's entry has `"segments": ["Day","Week","Month"]` and `"selection": 0`. `DesignLayoutTreeTests` still passes.
  - `aSegmentedControlIsDescribedByItsWords`: `DesignDescriber.describe` gives `segmented control “Day / Week / Month”`.
- [ ] **Step 2: Write the failing test** `everyNewKindComesBackThroughA2UI` in `ComponentRoundTripTests`. For each of `ComponentShowcase.leaves()`, on a column screen:
  - exported and imported with `importJSON(_:)`, the leaf has its kind and every property;
  - with `content` removed from each component's Layer look (the `kind` kept), every property its mapping carries comes back.
- [ ] **Step 3: Write the failing UI test** `testASegmentedControlIsEditedFromTheFormatPanel` in `SketchFlowUITests`:
  - `addAButtonAndOpenTheFormatPanel("segmented control")`; the Segments list shows three fields;
  - tap `app.buttons["Add segment"]` and expect four fields, the last "Option 4";
  - choose "Option 4" in `app.buttons["Selected"]`'s menu;
  - open Code, and expect static texts containing `Text("Option 4").tag(3)` and `selection: .constant(3)`.
- [ ] **Step 4: Run them.** Run `ListAndSelectionTests` and `ComponentRoundTripTests`. Expected: FAIL to build (`PropertyControl.list` doesn't exist).
- [ ] **Step 5: Implement the controls, the editors, the mapping and its reading, Siri, voice and Get Design Layout.** Each editor writes through `LayerNode.set(_:to:)` inside the panel's `change`. The list's fields have the accessibility labels "Segment 1", "Segment 2", …; its buttons "Add segment" and "Remove segment <n>".
- [ ] **Step 6: Re-record `ComponentKinds.txt`.** `git diff -U0` shows only the segmented control's `layout data:` line, gaining `segments` and `selection`.
- [ ] **Step 7: Run them.** Run `ListAndSelectionTests`, `ComponentRoundTripTests`, `PropertyControlTests`, `A2UIMappingTests`, `A2UIExportTests`, `A2UIImportTests`, `CatalogueLiteralTests`, `VoiceToolsTests`, `NewVoiceToolsTests`, `SiriIntentsTests`, `DesignLayoutTreeTests` and `ComponentCatalogueTests`, then the full unit suite. Then run `SketchFlowUITests/testASegmentedControlIsEditedFromTheFormatPanel`, `testAButtonsStyleIsSetFromTheFormatPanel` and `testTheLibraryHasTabsAndThingsAreDraggedFromItOntoTheCanvas`. Expected: PASS, with `A2UI-kinds.jsonl` and `DesignLayout-*.json` byte for byte. Note the three guide lines' new words in the ledger for plan 6's on-device measure.
- [ ] **Step 8: Commit.** Message: `Lists and selections reach every surface with the segmented control: an editable list and a menu of its words in the Format panel, a ChoicePicker that Layer reads back as one, Siri and voice adding it and setting its words and choice, and Get Design Layout telling both`

---

### Task 6: Slider, with numbers on every surface

**Files:**
- Modify: `Layer/Model/Design.swift` (`case slider`); Create: `Layer/Components/Kinds/Slider.swift`; Modify: `Layer/Components/Catalogue.swift` (its line)
- Modify: `Layer/Components/PropertySpec.swift` (`OutlineForm.named`, `.from(to:)`, `.to`)
- Modify: `Layer/Tree/LookWords.swift`:
  - `value <number>`, `step <number>`, `from <a> to <b>` (the pair read in order) and `<name> <words>` for every `.named` name in the catalogue, read at step 5;
  - `apply` sets bounds before what they bound (call 7);
  - `words(for:)` writes each when it isn't the default.
- Modify: `Layer/Tree/TreeValidator.swift` (`fixGenerated` runs `keepToEachOther` on each node with its kind's properties)
- Modify: `Layer/Chrome/PropertyControls.swift` (`.number`), `Layer/Chrome/PropertyEditors.swift` (`NumberEditor`: the panel's `NumberField` beside a `Stepper` moving by the type's step)
- Modify: `Layer/Components/A2UIMapping.swift` (`.number`, `.steps`); `Layer/A2UI/A2UIImporter.swift` (the `case "Slider"` reading goes: the mapping reads it)
- Modify: `Layer/Intents/DesignLayoutWriter.swift` (`progress` only for a fraction; a number keyed `value` is written `value`)
- Modify:
  - `Layer/Intents/LayerEntities.swift`: `case slider`, "Slider";
  - `Layer/Intents/ElementIntents.swift`: "slider" in the kind list; ", value 3, from 1 to 10, step 5" before ", selected Week" in the Look parameter;
  - `Layer/Intents/ScreenIntents.swift`: "slider" after "segmented control"; ", value 3, from 1 to 10, step 5" before ", selected Week".
- Modify: `Layer/Voice/VoiceTools.swift`:
  - the kind guide gains "slider";
  - the look guide's "selected Week (a choice), " becomes "value 3, from 1 to 10, selected Week (a control's value, range and choice), ".
- Modify: `LayerTests/Support/ComponentShowcase.swift` (leaf 2), `LayerTests/Support/RecipeShowcase.swift` (`slider`, `slider-standard`)
- Re-record: as Task 4, for the slider
- Modify (clause h): the Task 4 list of suites, for the slider's rows; (clause i); (clause l) `RecipeAgreementTests` row: slider | step | the code, "the stand-in slides freely"; `siriNamesEveryPropertyLookWord` (`.named` needs its name, `.from` needs "from" and "to")
- Modify (clause m): `LayerTests/A2UIImportTests.swift`:
  - `everyBasicComponentMapsToItsRow`'s Slider row becomes `("Slider", "slider")`;
  - `root.child(16)` has value 5, minimum 0 and maximum 10;
  - "slider" leaves the `nearest` set.
- Test: `LayerTests/SliderTests.swift`

**Interfaces:**
- Consumes: Tasks 1, 2, 4 and 5.
- Produces:
  ```swift
  extension OutlineForm {
      case named(String)                 // a look word `<name> <value words>`: `value 3`, `step 5`, `detail On`
      case from(to: PropertyKey)         // `from <it> to <that one>`, read and written as a pair
      case to                            // written and read by another property's `from(to:)`
  }
  extension PropertyControl { case number(label: String, step: Double, isOptional: Bool) }  // empty field: none
  extension A2UIMapping.Form {
      case number                                              // as held; read through the binding-aware reader
      case steps(minimum: PropertyKey, maximum: PropertyKey)   // Basic Slider's divisions: (max − min) ÷ step,
                                                               // rounded, at least 1; left out with no step
  }
  ```
- The entry, `Catalogue.slider`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "Slider", "slider.horizontal.below.rectangle", "slider" |
  | writtenNames | slider, range slider |
  | size, minimumSize, hasFixedHeight | `.fixed(353 × 28)`, 64 × 20, true |
  | runsAcross, fillsWrittenWidth, isAskedForOnScreens | true, true, false |
  | traits | `[.fill]` (tint `Theme.accent`) |
  | properties | `.number(.value, default: 0.5, step: 0.1, label: "Value", spokenName: "value", outline: .named("value"), within: NumberBounds(lower: .minimum, upper: .maximum))`; `.number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "range", outline: .from(to: .maximum))`; `.number(.maximum, default: 1, step: 1, label: "Maximum", spokenName: "range", outline: .to)`; `.number(.step, default: nil, range: 0.001...largestNumber, step: 0.1, label: "Step", spokenName: "step", outline: .named("step"))` |
  | natural | `.widthOffered(ideal: 353, height: 28)` |
  | recipe | `slider(value: .property(.value), minimum: .property(.minimum), maximum: .property(.maximum), step: .property(.step))`, modifiers `tint(.style(.tint))` when `differsFromKind(.tint)`, and `frame`; frame `.sizeOrFill`, `.size` |
  | a2ui | `Slider`: `label` `.name` `.plain(absent: nil)`; `min` `.property(.minimum)` `.number`; `max` `.property(.maximum)` `.number`; `value` `.property(.value)` `.number`; `steps` `.property(.step)` `.steps(minimum: .minimum, maximum: .maximum)` |
  | library | controls, 70; `slider`: "Slider", keywords range, volume, brightness, level |
  | exposure | `[.hostedVoice, .onDeviceVoice, .siri]` |

  The properties' `modelDescription`s: "Where its knob is, between its minimum and maximum."; "Its least value."; "Its greatest value."; "How far it moves at a time; none to move freely."
- ComponentShowcase leaf 2: value 30, minimum 0, maximum 100, step 5, tint #34C759, name "Volume".

- [ ] **Step 1: Write the failing tests** in `SliderTests` (`@Suite struct SliderTests`, `@MainActor`):
  - `theSliderIsAsTheCatalogueSays`: the table.
  - `numberWordsSetASlider`:
    - `slider [value 30, from 0 to 100, step 5]` gives 30, 0, 100 and 5;
    - `[value 150, from 0 to 100]` gives 100;
    - `[from 10 to 0]` gives a minimum of 0 and a maximum of 10;
    - `[value 30]` alone gives 1, kept to the default range;
    - `value lots` sets nothing.
  - `aPatternLeavesAKindWithoutItsFormAlone`: `40%` leaves a slider at 0.5, and `value 3` leaves a progress bar at 0.5 (call 7).
  - `aSlidersWordsAreWrittenWhenNotTheDefault`: a new slider writes `[]`. ComponentShowcase's writes `["value 30", "from 0 to 100", "step 5"]`.
  - `theValidatorKeepsASlidersNumbers` (Review Focus 1): a generated column holding a slider with value NaN, minimum 10, maximum 0 and step −1.
    - `TreeValidator.check` reports `.badGeometry` for it.
    - After `fixGenerated` it has minimum 0, maximum 10, step 0.001, and a value of 0.5, its default.
  - `theFormatPanelOffersNumbers`: the slider's controls are `.number(label: "Value", step: 0.1, isOptional: false)`, `("Minimum", 1, false)`, `("Maximum", 1, false)` and `("Step", 0.1, true)`.
  - `aSliderGoesThroughA2UI`:
    - ComponentShowcase's leaf exports `{"component":"Slider","label":"Volume","min":0,"max":100,"value":30,"steps":20}` (with its id and metadata);
    - imported with `trustsLayerLook: false`, it is a slider of value 30, 0 to 100, step 5.
  - `aForeignSliderIsASlider`: `{"component":"Slider","value":5,"max":10}` gives a slider with value 5, minimum 0, maximum 10 and no step, and no `.nearestKind` diagnostic. With `value` bound to `/level` in a data model holding 7, its value is 7.
  - `getDesignLayoutWritesASlidersValue`: its entry has `value` 30, `minimum` 0, `maximum` 100, `step` 5 and no `progress`. A progress bar's entry still has `progress` 0.5.
  - `voiceSetsASlidersValueAndRange`: `styleElement(element:, look: "value 30, from 0 to 100")` on a new slider gives 30 between 0 and 100. Its reply names the value and the range.
  - `siriAddsASlider`: `AddElementIntent.node(.slider, text: nil, symbol: nil, colour: nil, look: "value 3, from 1 to 10", in: nil)` gives 3 between 1 and 10.
- [ ] **Step 2: Run them.** Run `SliderTests`. Expected: FAIL to build (`ElementKind.slider` doesn't exist).
- [ ] **Step 3: Implement the case, the entry, the forms, the patterns, the validator's call, the control, the A2UI forms, Get Design Layout, Siri and voice,** then the showcase leaf and the two variants. Make the clause (m) change.
- [ ] **Step 4: Re-record and read** as Task 4's Step 5. The PNGs show a thin track tinted to the knob.
- [ ] **Step 5: Run them.** Run `SliderTests`, `ComponentRoundTripTests`, `ListAndSelectionTests`, `TreeValidatorTests`, `UnfixedIssuesTests`, `A2UIImportTests`, `A2UIMappingTests`, `DesignLayoutTreeTests`, `CatalogueLiteralTests`, `PropertyLookWordsTests`, `OutlineTests`, `VoiceToolsTests`, `RecipeGoldenTests`, `RecipeAgreementTests` and `ComponentCatalogueTests`, then the full unit suite. Then run the typecheck and both harness checks. Expected: PASS.
- [ ] **Step 6: Commit.** Message: `The slider joins the catalogue with numbers on every surface: value, from-to and step words, numbers kept between bounds that stay in order, a number field and stepper in the Format panel, the Basic Slider both ways (a foreign one now a slider), and Get Design Layout telling its value rather than a progress`

---

### Task 7: Stepper and picker menu

**Files:**
- Modify: `Layer/Model/Design.swift` (`case stepper`, `case pickerMenu`); Create: `Layer/Components/Kinds/Stepper.swift`, `Layer/Components/Kinds/PickerMenu.swift`; Modify: `Layer/Components/Catalogue.swift` (two lines)
- Modify: `Layer/Components/ComponentSpec.swift` (`modelDescription`, call 14), `SegmentedControl.swift` and `Slider.swift` (theirs)
- Modify: `Layer/A2UI/LayerCatalog.swift` (`componentNames` gains "LayerStepper"; `component(for:)`)
- Modify:
  - `Layer/Intents/LayerEntities.swift`: two cases, "Stepper" and "Picker Menu";
  - `Layer/Intents/ElementIntents.swift`: "stepper, picker menu" in the kind list; ", options A / B" after ", selected Week" in the Look parameter;
  - `Layer/Intents/ScreenIntents.swift`: "stepper, picker menu" in "Kinds:"; ", options A / B" after "selected Week";
  - `Layer/Voice/VoiceTools.swift`: the kind guide gains "stepper, picker menu".
- Modify: `LayerTests/Support/ComponentShowcase.swift` (leaves 3 and 4), `LayerTests/Support/RecipeShowcase.swift` (`stepper`, `stepper-standard`, `pickerMenu`, `pickerMenu-standard`)
- Re-record: as Task 4, for the two kinds
- Modify (clause h, i); (clause l) `RecipeAgreementTests` rows: stepper | minimum, maximum, step | the code, "the stand-in shows only its value"
- Test: `LayerTests/StepperAndPickerMenuTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 6.
- Produces:
  ```swift
  extension ComponentSpec { var modelDescription: String? }      // stored, default nil; the six set theirs
  extension LayerCatalog {
      /// A Layer component's schema made from `kind`'s mapping and properties: each field's JSON type from its form
      /// and property type (text a DynamicString, a number a DynamicNumber, a step a number above 0, an index an
      /// integer from 0, items an array of {title, symbol}, at most the list's maximum), described by the property's
      /// `modelDescription`; the component described by the kind's. Only `component` is required.
      static func component(for kind: ElementKind) -> AnyComponentAPI
  }
  ```
- `Catalogue.stepper`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "Stepper", "plusminus", "stepper" |
  | writtenNames | stepper, quantity stepper |
  | size, minimumSize, hasFixedHeight | `.fixed(353 × 32)`, 160 × 24, true |
  | traits | `[.border]` |
  | properties | `.text(placeholder: "Guests")` described "The words before its value, such as Guests."; `.number(.value, default: 2, step: 1, label: "Value", spokenName: "value", outline: .named("value"), within: NumberBounds(lower: .minimum, upper: .maximum))`; `.number(.minimum, default: 0, step: 1, label: "Minimum", spokenName: "range", outline: .from(to: .maximum))`; `.number(.maximum, default: 10, step: 1, label: "Maximum", spokenName: "range", outline: .to)`; `.number(.step, default: 1, range: 0.001...largestNumber, step: 1, label: "Step", spokenName: "step", outline: .named("step"))`. The numbers' descriptions are the slider's, but the value's is "Its number, between its minimum and maximum." |
  | natural | `.widthOffered(ideal: 353, height: 32)` |
  | recipe | `stepper(label: .property(.text), value: .property(.value), minimum: .property(.minimum), maximum: .property(.maximum), step: .property(.step))`; modifiers `font(.usual(".body"))` when `.any([.hasOwn(.fontSize), .hasOwn(.fontWeight)])`, `foregroundStyle(.style(.textColor))` when `.hasOwn(.textColor)`, `frame`; frame `.sizeOrFill`, `.size` |
  | a2ui | `LayerStepper`: `label` `.property(.text)` `.plain(absent: "")`; `value`, `min`, `max`, `step` each `.number` |
  | library | controls, 80; `stepper`: "Stepper", keywords plus, minus, count, quantity, increment |
  | modelDescription | "A stepper: its words and a number raised or lowered by its step, within a range." |

- `Catalogue.pickerMenu`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "Picker Menu", "chevron.up.chevron.down", "pickerMenu" |
  | writtenNames | picker menu, picker, menu picker, dropdown, pop-up button |
  | size, minimumSize | `.fixed(353 × 44)`, 120 × 32 |
  | traits | `[.border, .fill]` |
  | properties | `.text(placeholder: "Sort by")` described "The words before its choice, such as Sort by."; `.texts(.options, default: ["Newest", "Oldest", "Price"], maximum: 12, label: "Options", spokenName: "options", outline: .named("options"))`; `.selection(into: .options, label: "Selected", spokenName: "selected option", outline: .selected)` |
  | natural | `.widthOffered(ideal: 353, height: 44)` |
  | recipe | `labeledContent(label: .property(.text), content: [step])`, where step is `picker(label: .property(.text), options: .property(.options), selection: .property(.selection), style: .menu)` with `labelsHidden`; modifiers: the stepper's font and foregroundStyle, `tint(.style(.tint))` when `differsFromKind(.tint)`, `frame` (call 8); frame `.sizeOrFill`, `.size` |
  | a2ui | `ChoicePicker`, `readsForeign: false`: `label` `.property(.text)` `.plain(absent: "")`; `variant` fixed "mutuallyExclusive"; `options` `.options`; `value` `.chosen(in: .options)` |
  | library | inputs, 20; `pickerMenu`: "Picker Menu", keywords dropdown, menu, select, sort, popup, choose |
  | modelDescription | "A menu picker: its words, and one of its options chosen." |

  Both take `isAskedForOnScreens: false`, `runsAcross` and `fillsWrittenWidth`, and exposure `[.hostedVoice, .onDeviceVoice, .siri]`. The segmented control's description is "A segmented control: two to five segments, one chosen."; the slider's "A slider: a number set by dragging its knob between a minimum and a maximum."
- ComponentShowcase leaves 3 and 4:
  - 3, a stepper: text "Nights", value 4, minimum 2, maximum 14, step 2;
  - 4, a picker menu: text "Sort", options Price / Rating / Distance, selection 1, tint #007AFF.

- [ ] **Step 1: Write the failing tests** in `StepperAndPickerMenuTests` (`@Suite struct StepperAndPickerMenuTests`, `@MainActor`):
  - `theyAreAsTheCatalogueSays`: both tables.
  - `aStepperIsReadFromWords`: `stepper: Nights [value 4, from 2 to 14, step 2]` gives the showcase leaf's values, and `words(for:)` gives `["value 4", "from 2 to 14", "step 2"]`.
  - `aPickerMenuIsReadFromWords`: `picker menu: Sort [options Price / Rating / Distance, selected rating]` gives those options and selection 1. Its look words are `["options Price / Rating / Distance", "selected Rating"]`.
  - `layerStepperIsASchemaMadeFromItsProperties`:
    - `LayerCatalog.componentNames` contains "LayerStepper";
    - a payload holding `{"component":"LayerStepper","label":"Guests","value":2,"min":0,"max":10,"step":1}` validates;
    - one with `"colour":"red"` fails, and so does one with `"step":0`;
    - each field's `description` in the schema equals its property's `modelDescription`.
  - `aStepperGoesThroughA2UI`: the showcase leaf exports as `LayerStepper` with label "Nights", value 4, min 2, max 14 and step 2. Imported with `trustsLayerLook: false`, it is the same stepper.
  - `aPickerMenuGoesThroughA2UI`: the showcase leaf exports as `ChoicePicker` with label "Sort" and value `["1"]`. Trusted, it is a picker menu again; untrusted, today's column of radios.
  - `theFormatPanelOffersTheirControls`:
    - the stepper's are the four `.number` controls (Value, Minimum, Maximum, Step: steps 1, not optional);
    - the picker menu's are `[.list(label: "Options", maximum: 12), .indexMenu(label: "Selected", into: .options)]`.
  - `voiceAndSiriAddThem`:
    - `addElement(kind: "stepper", text: "Nights")` gives a stepper labelled "Nights";
    - `addElement(kind: "dropdown", text: "Sort")` gives a picker menu;
    - `AddElementIntent.node(.pickerMenu, text: "Sort", …, look: "options A / B, selected b", in: nil)` gives options A, B and selection 1.
- [ ] **Step 2: Run them.** Run `StepperAndPickerMenuTests`. Expected: FAIL to build.
- [ ] **Step 3: Implement the two cases and entries, `modelDescription`, `component(for:)`, Siri and voice,** then the showcase leaves and variants.
- [ ] **Step 4: Re-record and read** as Task 4's Step 5:
  - the stepper's PNG shows its label and the grey capsule with − and +;
  - the picker menu's shows its label, and its choice with chevrons in the tint.
- [ ] **Step 5: Run them.** Run `StepperAndPickerMenuTests`, `ComponentRoundTripTests`, `A2UIMappingTests`, `A2UIExportTests`, `A2UIImportTests`, `A2UIPackageTests`, `CatalogueLiteralTests`, `PropertyControlTests`, `RecipeGoldenTests`, `RecipeAgreementTests` and `ComponentCatalogueTests`, then the full unit suite. Then run the typecheck and both harness checks. Expected: PASS.
- [ ] **Step 6: Commit.** Message: `The stepper and the picker menu join the catalogue: a stepper written with its words and value and a Layer component whose schema is made from its properties, and a menu picker in labeled content so the code shows its label as the canvas does, each read and written as words, set in the Format panel, and added by Siri and voice`

---

### Task 8: List row: a symbol from the icon search, a detail, an accessory

**Files:**
- Modify: `Layer/Model/Design.swift` (`case listRow`); Create: `Layer/Components/Kinds/ListRow.swift`; Modify: `Layer/Components/Catalogue.swift`
- Modify: `Layer/Components/LibraryEntry.swift` (`LibrarySection.navigation = "Navigation"`, after `controls`)
- Modify: `Layer/Chrome/PropertyControls.swift` (`.textField`, `.symbolSearch`; `formatControl` for symbol, and for text keyed other than `text`), `Layer/Chrome/PropertyEditors.swift` (`SymbolSearch`, `SymbolSearchField`)
- Modify: `Layer/A2UI/A2UIIcons.swift` (`name(forSymbol:)`), `Layer/Components/A2UIMapping.swift` (`.part`), `Layer/A2UI/A2UIExporter.swift` (parts as child components), `Layer/A2UI/A2UIImporter.swift` (a trusted list row's parts read by id)
- Modify:
  - `Layer/Intents/LayerEntities.swift`: `case listRow`, "List Row";
  - `Layer/Intents/ElementIntents.swift`: "list row" in the kind list; the Symbol parameter becomes "For a symbol or a list row: the SF Symbol's name, such as heart.fill."; ", detail On, symbol bell, chevron/no chevron" at the end of the Look parameter's list; `node(…)` sets the symbol on any kind with a `.symbol` property;
  - `Layer/Intents/ScreenIntents.swift`: "list row" in "Kinds:"; ", detail On, symbol bell, no chevron" after "options A / B";
  - `Layer/Voice/VoiceTools.swift`: the kind guide gains "list row".
- Modify: `LayerTests/Support/ComponentShowcase.swift` (leaf 5), `LayerTests/Support/RecipeShowcase.swift` (`listRow`, `listRow-standard`, `listRow-plain`)
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test)
- Re-record: as Task 4
- Modify (clause h, i); (clause k) `PropertyControlTests.theFormatPanelOffersTodaysControls`: the Symbol kind's controls are `[.symbolSearch(label: "Symbol", isOptional: false)]`; `PropertyLookWordsTests.theWordsComeFromTheCatalogue`: the word table gains 4 (`chevron`, `disclosure`, `no chevron`, `no accessory`)
- Test: `LayerTests/ListRowTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 7; `AssetLibrary.matching(_:in:)`.
- Produces:
  ```swift
  extension PropertyControl {
      case textField(label: String)
      case symbolSearch(label: String, isOptional: Bool)   // the Library's icon search; "None" when optional
  }
  enum SymbolSearch {
      /// The symbols the Library's Icons tab finds for `search`, in its order; the whole catalogue for "".
      static func symbols(matching search: String) -> [String]
  }
  extension A2UIIcons { static func name(forSymbol symbol: String) -> String? }  // the first icon name drawn as it
  extension A2UIMapping.Form {
      /// A child component `<id>_<property key>` of type `component`, its `field` the value: a symbol as its A2UI
      /// icon name, a choice as `words[value]`. Listed in the parent's `children` in field order, and left out when
      /// the value is none or empty, a symbol has no icon name, or `words` has nothing for a choice.
      case part(component: String, field: String, words: [String: String] = [:])
  }
  ```
- `Catalogue.listRow`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "List Row", "list.bullet.rectangle", "listRow" |
  | writtenNames | list row, settings row, list item, table row |
  | size, minimumSize | `.fixed(353 × 44)`, 120 × 32 |
  | traits | `[.border]` |
  | properties | symbol: `PropertySpec(key: .symbol, type: .symbol, defaultValue: nil, placeholder: nil, label: "Symbol", spokenName: "symbol", outline: .named("symbol"))`; `.text(placeholder: "Notifications")`; detail: key `.detail`, `.text`, default `.text("")`, label "Detail", spoken "detail", `.named("detail")`; accessory: `.choice(["chevron", "none"])`, default `.text("chevron")`, label "Accessory", spoken "accessory", `.lookWords`: chevron `chevron, disclosure`, none `no chevron, no accessory` |
  | natural | `.widthOffered(ideal: 353, height: 44)` |
  | recipe | `hStack(steps, spacing: 12)`, where steps are: `label(title: .property(.text), symbol: .property(.symbol))`; `spacer`; `text(.property(.detail), fit: .top)` with `foregroundStyle(.role(.secondary))` and `lineLimit(1)`, when `.has(.detail)`; `glyph(.literal(.text("chevron.right")))` with `font(.textStyle(".footnote", at: 13))` and `foregroundStyle(.role(.tertiary))`, when `.equals(.accessory, .text("chevron"))`. Root modifiers: the stepper's font and foregroundStyle, `frame`; frame `.sizeOrFill`, `.size` |
  | a2ui | `Row`, `readsForeign: false`: `align` fixed "center"; `children` from `.property(.symbol)` `.part(component: "Icon", field: "name")`, `.property(.text)` `.part(component: "Text", field: "text")`, `.property(.detail)` `.part(component: "Text", field: "text")`, `.property(.accessory)` `.part(component: "Icon", field: "name", words: ["chevron": "arrowForward"])` |
  | library | navigation, 10; `listRow`: "List Row", text "Notifications", symbol "bell"; keywords settings, row, cell, disclosure, chevron, table |
  | modelDescription | "A list row: an optional symbol, its words, an optional detail on the right, and a chevron." |

  It takes `isAskedForOnScreens: false`, `runsAcross` and `fillsWrittenWidth`, and exposure `[.hostedVoice, .onDeviceVoice, .siri]`.
- ComponentShowcase leaf 5: symbol "bell", text "Alerts", detail "Daily", accessory none.

- [ ] **Step 1: Write the failing tests** in `ListRowTests` (`@Suite struct ListRowTests`, `@MainActor`):
  - `theListRowIsAsTheCatalogueSays`: the table. Its words key is `.text`, and `LibrarySection.allCases` puts Navigation after Controls.
  - `aListRowIsReadFromWords`:
    - `list row: Alerts [symbol bell, detail Daily, no chevron]` gives the showcase leaf, and `words(for:)` gives `["symbol bell", "detail Daily", "no chevron"]`;
    - `detail Daily` keeps its case;
    - `symbol bolt` leaves a Symbol alone.
  - `anUnknownSymbolIsKeptAndWritten` (Review Focus 5): `[symbol nope.nope]` keeps "nope.nope", and the printed lines hold `Label("Notifications", systemImage: "nope.nope")`.
  - `theFormatPanelOffersItsControls`: `[.symbolSearch(label: "Symbol", isOptional: true), .textField(label: "Detail"), .segmented(label: "Accessory", options: ["Chevron", "None"])]`.
  - `theSymbolSearchIsTheLibrarys`: `SymbolSearch.symbols(matching: "bell").first == "bell"`, and `symbols(matching: "settings")` contains "gearshape".
  - `aListRowGoesThroughA2UI`:
    - The showcase leaf exports as a `Row` with `align` "center", holding `Icon` `{"name":"notifications"}`, `Text` "Alerts" and `Text` "Daily", and no fourth child.
    - With accessory chevron, a fourth child, `Icon` `{"name":"arrowForward"}`.
    - With symbol "gearshape.2", which has no icon name, no leading `Icon`. Trusted, the symbol still comes back, from Layer's look.
    - Imported with `trustsLayerLook: false`, today's row of an icon and two texts.
  - `siriAddsAListRowWithItsSymbol`: `AddElementIntent.node(.listRow, text: "Wi-Fi", symbol: "wifi", colour: nil, look: "detail Home", in: nil)` gives text "Wi-Fi", symbol "wifi" and detail "Home".
- [ ] **Step 2: Write the failing UI test** `testAListRowsSymbolIsChosenWithTheIconSearch` in `SketchFlowUITests`:
  - `addAButtonAndOpenTheFormatPanel("list row")`;
  - type "bell" into `app.searchFields["Symbol"]`, and tap `app.buttons["bell"]`;
  - open Code, and expect a static text containing `systemImage: "bell"`.
- [ ] **Step 3: Run them.** Run `ListRowTests`. Expected: FAIL to build.
- [ ] **Step 4: Implement the case and entry, the section, the two controls, the search, the part form, Siri and voice,** then the showcase leaf and variants. Make the clause (k) change.
- [ ] **Step 5: Re-record and read** as Task 4's Step 5: the list row's PNGs show its symbol and words leading, and its detail and chevron trailing in grey.
- [ ] **Step 6: Run them.** Run `ListRowTests`, `ComponentRoundTripTests`, `PropertyControlTests`, `PropertyLookWordsTests`, `LibraryEntryTests`, `AssetLibraryTests`, `A2UIMappingTests`, `A2UIExportTests`, `A2UIImportTests`, `CatalogueLiteralTests`, `RecipeGoldenTests`, `RecipeAgreementTests` and `ComponentCatalogueTests`, then the full unit suite. Then run `SketchFlowUITests/testAListRowsSymbolIsChosenWithTheIconSearch`, `testTheLibraryHasTabsAndThingsAreDraggedFromItOntoTheCanvas` and `testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel`, the typecheck and both harness checks. Expected: PASS.
- [ ] **Step 7: Commit.** Message: `The list row joins the catalogue: a symbol chosen with the Library's icon search (which the Symbol gets too), its words, a grey detail and a chevron, written as a Label row, a Basic Row of icon and texts in A2UI that Layer reads back as one, and a Navigation section in the Library`

---

### Task 9: Tab bar, with items on every surface

**Files:**
- Modify: `Layer/Model/Design.swift` (`case tabBar`); Create: `Layer/Components/Kinds/TabBar.swift`; Modify: `Layer/Components/Catalogue.swift`
- Modify: `Layer/Chrome/PropertyControls.swift` (`.items`), `Layer/Chrome/PropertyEditors.swift` (`ItemsEditor`: each row a title field, a symbol button opening `SymbolSearchField`, and Remove; Add makes "Tab <n>" with `circle`)
- Modify: `Layer/Components/A2UIMapping.swift` (`.items`, `.integer`), `Layer/A2UI/LayerCatalog.swift` (`componentNames` gains "LayerTabBar", made by `component(for: .tabBar)`)
- Modify:
  - `Layer/Intents/LayerEntities.swift`: `case tabBar`, "Tab Bar";
  - `Layer/Intents/ElementIntents.swift`: "tab bar" in the kind list; the Text parameter gains "A tab's symbol goes in brackets: Home (house).";
  - `Layer/Intents/ScreenIntents.swift`: "tab bar" in "Kinds:"; the list sentence becomes "Write a list's words separated by /, and a tab's symbol in brackets: tab bar: Home (house) / Search (magnifyingglass).";
  - `Layer/Voice/VoiceTools.swift`: the kind guide ends "…, list row, tab bar.".
- Modify: `LayerTests/Support/ComponentShowcase.swift` (leaf 6), `LayerTests/Support/RecipeShowcase.swift` (`tabBar`, `tabBar-standard`, `tabBar-five`)
- Re-record: as Task 4
- Modify (clause h, i)
- Test: `LayerTests/TabBarTests.swift`

**Interfaces:**
- Consumes: Tasks 1 to 8.
- Produces:
  ```swift
  extension PropertyControl { case items(label: String, maximum: Int) }
  extension A2UIMapping.Form {
      case items      // [{"title": …, "symbol": …}]
      case integer    // an index as a whole number
  }
  ```
- `Catalogue.tabBar`:

  | Field | Value |
  |---|---|
  | name, symbol, promptName | "Tab Bar", "rectangle.bottomthird.inset.filled", "tabBar" |
  | writtenNames | tab bar, tabs, tab view, bottom navigation |
  | size, minimumSize, hasFixedHeight | `.fixed(353 × 56)`, 120 × 44, true |
  | traits | `[.fill]` |
  | properties | `.items(default: [Home house, Search magnifyingglass, Profile person], maximum: 5, label: "Tabs", spokenName: "tabs", outline: .words)`; `.selection(into: .items, label: "Selected", spokenName: "selected tab", outline: .selected)` |
  | natural | `.widthOffered(ideal: 353, height: 56)` |
  | recipe | `tabBar(items: .property(.items), selection: .property(.selection))`; modifiers `tint(.style(.tint))` when `differsFromKind(.tint)`, `frame`; frame `.sizeOrFill`, `.size` |
  | a2ui | `LayerTabBar`: `items` `.property(.items)` `.items`; `selection` `.property(.selection)` `.integer` |
  | library | navigation, 20; `tabBar`: "Tab Bar", keywords tabs, tab view, bottom navigation, navigation, dock |
  | modelDescription | "A tab bar: up to five tabs, each a title and an SF Symbol, one chosen. It sits at the bottom of a screen." |

  The properties' descriptions: "Its tabs, left to right, each a title and an SF Symbol." and "Which tab is chosen, counted from 0." It takes `isAskedForOnScreens: false`, `runsAcross` and `fillsWrittenWidth`, and exposure `[.hostedVoice, .onDeviceVoice, .siri]`. `staysPinned` is Task 10's.
- ComponentShowcase leaf 6: items Feed (newspaper) / Search (magnifyingglass) / Inbox (tray) / Me (person.crop.circle), selection 2.

- [ ] **Step 1: Write the failing tests** in `TabBarTests` (`@Suite struct TabBarTests`, `@MainActor`):
  - `theTabBarIsAsTheCatalogueSays`: the table.
  - `aTabBarIsReadFromWords`:
    - `tab bar: Feed (newspaper) / Search (magnifyingglass) / Inbox (tray) / Me (person.crop.circle) [selected inbox]` gives the showcase leaf;
    - its `writtenWords` is those words, and `words(for:)` is `["selected Inbox"]`;
    - `tab bar: Home / Settings / Wallet` gives house, gearshape and circle;
    - six tabs give the first five.
  - `theFormatPanelOffersItsTabs`: `[.items(label: "Tabs", maximum: 5), .indexMenu(label: "Selected", into: .items)]`.
  - `layerTabBarIsASchemaMadeFromItsProperties`:
    - a payload holding `{"component":"LayerTabBar","items":[{"title":"Home","symbol":"house"}],"selection":0}` validates;
    - six items fail, and so does an item without a title.
  - `aTabBarGoesThroughA2UI`: the showcase leaf exports as `LayerTabBar` with its four items and `selection` 2. Imported with `trustsLayerLook: false`, it is the same tab bar.
  - `voiceRenamesTheTabsAndKeepsTheirSymbols`: `setText(element:, text: "Home / Explore / Me")` on a new tab bar gives house, safari and person.
  - `siriAddsATabBar`: `AddElementIntent.node(.tabBar, text: "Feed (newspaper) / Me", …, in: nil)` gives Feed newspaper and Me person.
- [ ] **Step 2: Run them.** Run `TabBarTests`. Expected: FAIL to build.
- [ ] **Step 3: Implement the case and entry, the items control and editor, the two forms and the schema, Siri and voice,** then the showcase leaf and variants. Until Task 10, a tab bar is an ordinary leaf: unpinned, and written as Task 3's stand-in row.
- [ ] **Step 4: Re-record and read** as Task 4's Step 5: the tab bar's PNGs show a pale capsule with each symbol over its title, the chosen one tinted.
- [ ] **Step 5: Run them.** Run `TabBarTests`, `ComponentRoundTripTests`, `PropertyControlTests`, `A2UIMappingTests`, `A2UIExportTests`, `A2UIImportTests`, `A2UIPackageTests`, `CatalogueLiteralTests`, `RecipeGoldenTests`, `RecipeAgreementTests` and `ComponentCatalogueTests`, then the full unit suite. Then run the typecheck and both harness checks. Expected: PASS.
- [ ] **Step 6: Commit.** Message: `The tab bar joins the catalogue: up to five tabs of a title and a symbol, written as Home (house) / Search (magnifyingglass) and edited as rows in the Format panel, a symbol kept or guessed when only a title is given, a Layer component made from its properties, and added by Siri and voice`

---

### Task 10: The tab bar's rules: on the screen's root, pinned, one per screen; a TabView in code; foreign Tabs

**Files:**
- Create: `Layer/Tree/TabBars.swift`
- Modify: `Layer/Tree/Pinning.swift` (`keepToScreenRoot` runs `TabBars.keep` after it puts pinned children last, logging titles that don't fit with `Logger`, category "rules")
- Modify: `Layer/Tree/TreeValidator.swift` (`Issue.Kind.tabBarsMerged(dropped:)`; `fixGenerated` runs `TabBars.keep` on the root it fixes), `Layer/App/UnfixedIssue.swift` (the new kind counts for nothing there)
- Modify: `Layer/Components/Kinds/TabBar.swift` (`staysPinned: true`)
- Modify: `Layer/Code/SwiftUICodeGenerator.swift`:
  - `body()` wraps the screen in its `TabView`, a navigation title inside the chosen tab;
  - `isWritten` is false for the screen's tab bar;
  - plan 3's `pinned(of:)` leaves it out.
- Modify: `Layer/Code/SwiftUICodeGenerator+Inference.swift` (a free screen leaves it out)
- Modify: `Layer/Model/DesignStore+NewElement.swift` (`tabBar(on:)`), `Layer/App/AppModel.swift` (`addAsset`'s refusal), `Layer/Voice/VoiceToolbox+Elements.swift` (`addElement`'s refusal; `styleElement`'s `unpin` on a tab bar), `Layer/Intents/ElementIntents.swift` (`perform`'s refusal)
- Modify: `Layer/Chrome/PropertyControls.swift` (`PinToBottomToggle` is on and disabled for a kind that `staysPinned`)
- Modify: `Layer/A2UI/A2UIImporter.swift` (`Tabs` adds a tab bar to the screen's root; the merge's report)
- Modify: `LayerTests/GeneratedCodeExportTests.swift` (designs `tab-bar-in-a-column`, `tab-bar-on-a-free-root`, `tab-bar-on-each-device`)
- Modify (clause m): `LayerTests/A2UIImportTests.swift`:
  - `everyBasicComponentMapsToItsRow`'s root gains a 19th child: the tab bar, One and Two, each `circle`, pinned and last;
  - "tabs" stays in the `nearest` set.
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test)
- Re-record: `ComponentKinds.txt` (lines of the tab bar's section only; expect its `laid out:` line, now at y 742)
- Test: `LayerTests/TabBarRuleTests.swift`, `LayerTests/TabViewCodeTests.swift`

**Interfaces:**
- Consumes: plan 3's `LayerNode.pin`, `Pinning.keepToScreenRoot`, `placeOnFreeRoot`, `comesLoose(by:height:staysPinned:)`, `ComponentSpec.staysPinned`, `ScreenWriter.pinned(of:)`, `pinnedInset(_:spacing:inColumn:)`, `PinToBottomToggle`, `Look.pinned`; Task 3's `RecipePrinter.isTabBar`; Task 1's `TabSymbols`.
- Produces:
  ```swift
  enum TabBars {
      /// A screen root kept to the tab bar rules (spec §6, call 17): every tab bar below the root's own children moved
      /// to the root, keeping its place on the screen; several merged into the first in reading order, each later
      /// bar's items added unless one already there has the same title (ignoring case) and symbol, up to five, and the
      /// later bars removed; the one left pinned to the bottom and the root's last child. Unread children keep their
      /// indices. Returns the titles that didn't fit. Idempotent.
      @discardableResult static func keep(_ root: inout LayerNode) -> [String]
      /// "<screen> already has a tab bar, <bar>; change its items instead.", or without ", <bar>" when nil.
      static func refusal(screen: String, bar: String?) -> String
  }
  extension TreeValidator.Issue.Kind { case tabBarsMerged(dropped: [String]) }
  extension DesignStore {
      /// The tab bar on the screen's root, if it has one.
      func tabBar(on screenID: TreeScreen.ID) -> LayerNode?
  }
  extension SwiftUICodeGenerator.ScreenWriter {
      /// The screen's tab bar its code writes as a `TabView`: the root's visible tab bar.
      func tabBar(of root: LayerNode) -> LayerNode?
      /// `lines` as the chosen tab of a `TabView` of `bar`'s items, every other tab a `Text` of its title.
      func tabView(_ bar: LayerNode, holding lines: [String]) -> [String]
  }
  ```
- The code (call 9), in both layouts. A screen without a visible tab bar writes as before.

  ```
  TabView(selection: .constant(<selection>)) {
      Tab("<title>", systemImage: "<symbol>", value: <n>) {
          <the screen's other content, as it is written without the bar; or Text("<title>")>
      }
      …
  }
  .tint(<colour>)                // only when the bar's tint isn't its kind's
  ```
- The exact replies:
  - voice: `TabBars.refusal(screen: <screen handle>, bar: <bar handle>)`, said with `noted`, the bar selected. For example, "S1 already has a tab bar, E7; change its items instead.";
  - voice, `unpin` on a tab bar: "<handle> is a tab bar, which always stays pinned to the bottom." The rest of the look is still applied;
  - Siri and the Library: `TabBars.refusal(screen: <screen name>, bar: nil)`, as the intent's dialog (returning the bar's entity) and as `addNotice`;
  - A2UI, a merge: "It's a second tab bar, so its tabs join the first." When titles are dropped, it adds " <titles, commas, “and” before the last> didn't fit: a tab bar holds five." Reported as `.nearestKind`;
  - A2UI, `Tabs`: "Layer has no tabs, so the first tab's content is imported, with a tab bar of the tabs' titles." With more than five tabs it adds " A tab bar holds five, so the rest are left out."

- [ ] **Step 1: Write the failing tests** in `TabBarRuleTests` (`@Suite struct TabBarRuleTests`, `@MainActor`). Lay out with `TreeRules.apply` on iPhone screens: 393 × 852, so the bottom (plan 3's `Pinning.bottom`) is 798.
  - `aTabBarIsTheLastPinnedChildOfItsRoot`: a column root (spacing 24) holds `[title, tab bar, button pinned]`.
    - Its children become `[title, button, tab bar]`, both last two pinned.
    - The tab bar is (20, 742, 353, 56), and the button's maxY is 718.
  - `aTabBarInsideACardMovesToTheRoot`: on a free root, a card at (20, 200) holds a text and a tab bar at (0, 10, 353, 56).
    - The tab bar becomes the root's last child at x 20, pinned, with y 742.
    - The card keeps the text.
  - `aSecondTabBarIsMergedIntoTheFirst`:
    - `[Home house, Search magnifyingglass]` then `[Search magnifyingglass, Inbox tray, Me person, Saved bookmark, Help questionmark.circle]` give one bar: Home, Search, Inbox, Me, Saved;
    - `keep` returns `["Help"]`;
    - applying the rules again changes nothing.
  - `mergingIsReportedOnImport`: `fixGenerated` of a root with those two bars reports `.tabBarsMerged(dropped: ["Help"])`. An A2UI import of two `LayerTabBar`s gives a diagnostic naming "Help".
  - `aTabBarStaysPinned`:
    - `styleElement(element: <the bar>, look: "unpin, blue")` leaves it pinned and turns it blue, and its reply carries the line above;
    - `Pinning.comesLoose(by: CGSize(width: 0, height: -500), height: 56, staysPinned: true)` is false.
  - `aTabBarOnTheOpenCanvasStaysLoose`: a canvas top-level tab bar has no pin and stays where it is.
  - `askingForASecondTabBarSelectsTheFirst`:
    - voice's `addElement(kind: "tab bar")` on a screen with one adds nothing, selects the bar and replies `TabBars.refusal(screen: "S1", bar: <its handle>)`;
    - `model.addAsset(AssetLibrary.asset(id: "component:tabBar")!, at:)` over that screen adds nothing, selects the bar, and sets `addNotice` to "Screen 1 already has a tab bar; change its items instead.";
    - Siri's refusal returns the bar's entity with the same words.
  - `aTabBarPastedOntoAScreenWithOneJoinsIt` (Review Focus 3): `store.add(<a second bar, Inbox tray>, to: .screen(id))` leaves one bar ending in Inbox. One undo brings back the screen with its first bar alone.
  - `groupingATabBarLeavesItOnTheRoot` (Review Focus 3): grouping the tab bar with a free root's title leaves the bar on the root, pinned and last, and dissolves the group of one.
  - `aForeignTabsGivesItsFirstTabAndATabBar`:
    - `Tabs` of Home and Search gives the first tab's content, then a pinned tab bar of Home house and Search magnifyingglass, selection 0, last;
    - seven tabs give five items, with the report's extra sentence.
- [ ] **Step 2: Write the failing tests** in `TabViewCodeTests` (`@Suite struct TabViewCodeTests`). Build designs with `SwiftUIExportTests`' builders, laid out by `TreeRules.apply`.
  - `aColumnScreenWithATabBarIsATabView`: a column of a title "Feed" and a tab bar (Home, Search; selection 0).
    - The body starts `TabView(selection: .constant(0)) {`.
    - `Tab("Home", systemImage: "house", value: 0) {` holds the root's `VStack`, and `Tab("Search", systemImage: "magnifyingglass", value: 1) {` holds `Text("Search")`.
    - No line holds `HStack(spacing: 0)` or `.safeAreaInset`.
  - `theChosenTabHoldsTheContent`: with selection 1, the content is in the `value: 1` tab, and `Text("Home")` in the first.
  - `otherPinsStayInTheirInsetAboveTheBar`: a pinned button "Pay" is in a `.safeAreaInset(edge: .bottom` inside the chosen tab.
  - `aFreeScreenWithATabBarIsATabView`: a free root's title and tab bar; the inference's `items` don't include the bar.
  - `exactPositionsAreATabViewToo`: with `CodeSettings(layout: .absolute)`, the body starts `TabView(` and no line writes the bar's offset.
  - `aNavigationTitleIsInsideTheChosenTab`: with `usesNavigationTitle`, `NavigationStack {` is inside `Tab("Home", …) {`.
  - `aTintedBarTintsTheTabView`: a bar tinted #FF0000 ends the `TabView` with `.tint(` and `SwiftUICodeGenerator.color(RGBColor(hex: 0xFF0000))`, as the generator writes any colour. One in its kind's tint writes no `.tint`.
  - `aHiddenTabBarWritesNoTabView`.
- [ ] **Step 3: Write the failing UI test** `testASecondTabBarFromTheLibrarySelectsTheFirst` in `SketchFlowUITests`:
  - add a tab bar from the Library onto Screen 1, and expect its selection value `353 × 56`;
  - add another the same way, and expect the static text "Screen 1 already has a tab bar; change its items instead.";
  - the Layers panel lists one "Tab Bar".
- [ ] **Step 4: Run them.** Run `TabBarRuleTests` and `TabViewCodeTests`. Expected: FAIL to build (`TabBars` doesn't exist).
- [ ] **Step 5: Implement `TabBars`, its two callers, the validator's issue, `staysPinned`, the refusals, the switch, the `TabView` and `Tabs`.** Add the three designs to `GeneratedCodeExportTests`, each with a pinned button beside the bar; `tab-bar-on-each-device` uses the iPhone, iPad and MacBook Air. Make the clause (m) change.
- [ ] **Step 6: Re-record `ComponentKinds.txt`.** `git diff -U0` shows only lines of the tab bar's section changed, its `laid out:` line among them. Name them in the ledger.
- [ ] **Step 7: Run them.** Run `TabBarRuleTests`, `TabViewCodeTests`, `TabBarTests`, `PinTests`, `PinLayoutTests`, `PinnedDragTests`, `FormCodeTests`, `SwiftUIExportTests`, `A2UIImportTests`, `TreeRulesTests`, `TreeValidatorTests`, `UnfixedIssuesTests`, `VoiceToolsTests`, `SiriIntentsTests` and `ComponentCatalogueTests`, then the full unit suite. Then run `SketchFlowUITests/testASecondTabBarFromTheLibrarySelectsTheFirst` and `testAThingIsPinnedToTheBottomFromTheFormatPanel`, and the typecheck. Expected: PASS, every existing code golden byte for byte, and `N files typecheck`.
- [ ] **Step 8: Commit.** Message: `A tab bar lives on its screen's root, pinned and lowest, one to a screen: asking for a second selects the first and says so, a second brought by a file, a model, an import or a paste joins the first up to five tabs, the code writes the screen as a TabView with its content in the chosen tab, and a foreign Tabs gains a tab bar of its titles`

---

### Task 11: All six on every surface: code goldens, typechecking and coverage

**Files:**
- Modify: `LayerTests/Support/ComponentShowcase.swift` (`design()`)
- Create: `LayerTests/ComponentCodeTests.swift`, `LayerTests/ComponentCoverageTests.swift`; recorded `LayerTests/Goldens/Code/components-structure.swift.txt`, `components-exact.swift.txt`
- Modify: `LayerTests/GeneratedCodeExportTests.swift` (design `six-components`)

**Interfaces:**
- Consumes: everything above.
- Produces:
  ```swift
  extension ComponentShowcase {
      /// Two iPhone screens laid out by TreeRules:
      /// - "Components": a column (spacing 16, start) holding `leaves()`, each filling across;
      /// - "Components Free": a free root holding `leaves()` at their frames.
      /// The tab bar is pinned on both.
      static func design() -> TreeContent
  }
  ```

- [ ] **Step 1: Write the tests.**
  - `ComponentCodeTests` (`@Suite struct ComponentCodeTests`). `theComponentGoldensAreWhatIsWritten`:
    - writes `components-structure.swift` (every screen's code with `CodeSettings()`) and `components-exact.swift` (with `CodeSettings(layout: .absolute)`), joined as `SwiftUIExportTests` joins them;
    - each equals its golden;
    - with `LAYER_RECORD_CODE` set, it writes the two files into that folder and returns.
  - `ComponentCoverageTests` (`@Suite struct ComponentCoverageTests`, `@MainActor`), spec Verification 3:
    - `everyPropertyTypeHasAControlAnOutlineFormAndARule`: for every property of every kind:
      - its `formatControl` isn't nil, unless it is keyed `text` or is an image or a shape;
      - its outline form isn't `.notWritten`, unless it is an image or a shape;
      - `kept` of a value of the wrong case is nil.
    - `everyNewKindIsInTheShowcase`: `ComponentShowcase.leaves().map(\.kind)` is the six, in order. Every view type of their recipes is among Tasks 2 and 3's `HandMadeRecipes`.
    - `getDesignLayoutTellsEveryNewKind`: each new kind's entry holds a key for each of its properties beyond the slots.
    - `everyNewKindIsDescribedByItsWords`: `DesignDescriber.describe` names each with its `writtenWords`.
- [ ] **Step 2: Record and read the goldens.** Run `ComponentCodeTests` with `TEST_RUNNER_LAYER_RECORD_CODE="<a folder>"`, copy the two files into `LayerTests/Goldens/Code/`, and run `xcodegen generate`. Read them once:
  - each screen is a `TabView` whose chosen tab, "Inbox", holds the five other kinds in order;
  - the segmented `Picker` has four tagged texts, the slider is `Slider(value: .constant(30.0), in: 0...100, step: 5)`, the stepper `Stepper("Nights: 4", value: .constant(4), in: 2...14, step: 2)`, the picker menu is in `LabeledContent("Sort")`, and the list row is `Label("Alerts", systemImage: "bell")` with `Text("Daily")` and no chevron.
- [ ] **Step 3: Add `six-components`** (`ComponentShowcase.design()`) to `GeneratedCodeExportTests`.
- [ ] **Step 4: Run them.** Run `ComponentCodeTests`, `ComponentCoverageTests`, `ComponentRoundTripTests`, `RecipeAgreementTests`, `CatalogueLiteralTests` and `SwiftUIExportTests`, then the full unit suite. Then run the typecheck and both harness checks. Expected: PASS and `N files typecheck`.
- [ ] **Step 5: Check that no drawing, code or A2UI path decides by the new kinds.** `grep -rnE "kind == \.(segmentedControl|slider|stepper|pickerMenu|listRow|tabBar)|case \.(segmentedControl|pickerMenu|listRow)\b" Layer/Canvas Layer/Code Layer/A2UI Layer/Chrome` finds nothing. The tab bar's own rule (`Layer/Tree/TabBars.swift`) and its refusals in voice, Siri and the Library name it, as spec §6 asks.
- [ ] **Step 6: Commit.** `git add` the two suites, the support file, the two goldens, `GeneratedCodeExportTests.swift` and `Layer.xcodeproj/project.pbxproj`. Message: `The six components together: a code golden of one screen holding all six, column and free, structure and exact, every new kind typechecked in a whole design, and a check that every property type has a Format panel control, an outline form and a rule`

---

### Task 12: Measured, checked and finished

**Files:**
- Create: `LayerTests/ComponentBenchmarkTests.swift`
- Modify: `docs/benchmarks/component-catalogue.md` (an "After plan 4" column and three rows), `.superpowers/sdd/component-catalogue/progress.md`

**Interfaces:**
- Consumes: everything above.
- Produces: the BENCH lines `BENCH components column-change`, `BENCH components draw` and `BENCH components code`, each with `p50=` and `p95=` in ms. For plans 5 and 6, the names to build on are those of Tasks 1 to 11's Interfaces blocks and their seams.

- [ ] **Step 1: Write `ComponentBenchmarkTests`.** It has `@Suite("Component benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))`. It prints its BENCH lines as `StoreChangeBenchmarkTests` prints its own.
  - `columnChange`: a 100-node iPhone column screen: the root, 14 copies of each of the first five leaves of `ComponentShowcase.leaves()` (fresh ids), 28 texts between them, and the tab bar. A text's words are changed through the store, 50 runs.
  - `drawingTheSix`: `ImageRenderer` at scale 1 of a `NodeView` of a free group holding the six showcase leaves 15 times over (90 leaves, fresh ids), 3 untimed, then 30 runs.
  - `writingTheirCode`: `SwiftUICodeGenerator.files(for:settings:)` of 49 copies of `ComponentShowcase.design()`'s column screen, 10 runs, one untimed first.
- [ ] **Step 2: Measure.**
  - Make a detached worktree of the commit this plan started from, in a temporary folder, with its own DerivedData (`Layer-catalogue-plan4-baseline`).
  - On a quiet machine, run `StoreChangeBenchmarkTests`, `PropertyStoreBenchmarkTests` and `RecipeBenchmarkTests` three times each in each worktree, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`. Run `HostedWindowSuites/DragFrameBenchmarkTests` once in each, and `ComponentBenchmarkTests` three times in this plan's.
  - Fill the "After plan 4" column with the medians and the same-hour baseline beside them, and note the loads.
  - Expected:
    - every change's p95 is under 16 ms, `BENCH components column-change` included;
    - the large design's drag frame, its changes, opening and saving it, writing its code and drawing every kind each have a median p50 within the bar;
    - a drag frame builds the same node views as the baseline.

    A row over its bar is found and fixed before the plan ends, or written in the doc and the ledger with its cause, for the controller to rule on. If `columnChange` is over because plan 3's `aspectRatio` copies a whole entry for a kind holding `others`, the fix is a per-field switch beside `spec` (plan 2's call 18).
- [ ] **Step 3: Check what other targets compile.** Both harness checks pass. The typecheck prints `N files typecheck` and exits 0.
- [ ] **Step 4: Run everything once more.**
  - Run the full unit suite, then the UI tests Tasks 5, 8 and 10 named. Expected: TEST SUCCEEDED.
  - `git diff <this plan's first commit>^ -- LayerTests/Goldens` shows only added lines in `ComponentKinds.txt`, `NaturalSizes.txt` and `Code-kinds.txt`, the new PNGs, and the two new code goldens. The exceptions are the new kinds' own lines that Tasks 5, 6 and 10 re-recorded, each named in the ledger.
- [ ] **Step 5: Write the ledger.**
  - Log the plan's end with the commit.
  - Copy calls 2, 8, 9, 14 and 19 and the fallout changes, each with its clause, under Rulings.
  - Note the on-device seams for plan 6. The `addElement` kind guide gains six names; the `setText` guide gains "For a list, words separated by /."; the `styleElement` look guide gains "value 3, from 1 to 10, selected Week (a control's value, range and choice),". The estimate is about 40 tokens over plan 3's line. The six kinds aren't yet told to either screen prompt (`.screenPrompt`, `.compactScreenPrompt`), nor in `A2UIPrompt`.
  - Note what plan 5 inherits: `ComponentShowcase`, `TabBars.keep` (its bottom action bar stacks above the bar), the list row for the list section block, `LibrarySection.navigation`, and `LayerCatalog.component(for:)`.
- [ ] **Step 6: Commit and clean up.** `git add` the benchmark test, the benchmark doc, the ledger and `Layer.xcodeproj/project.pbxproj`. Message: `Plan 4 of the component catalogue measured and finished: six components across every surface at no measurable cost to editing, drawing or writing code, every golden as it was but the six's added lines, and the generated code typechecks`. Remove the baseline worktree and its DerivedData.
