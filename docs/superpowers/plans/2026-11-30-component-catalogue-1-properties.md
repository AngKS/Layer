# Component catalogue, plan 1 of 6: properties. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every kind declares what it holds once, as properties in its catalogue entry. The file, the validator, the look words, the outline, the canvas picture, the Format panel and A2UI read those properties instead of deciding kind by kind. Nothing a person sees changes, and every golden stays as it is.

**Architecture:**
- `PropertySpec` and its value types live in `Layer/Components/`, beside `ComponentSpec`. `ComponentSpec` gains `properties`, the validator's two minimums and an `A2UIMapping`.
- `LayerNode.Content` becomes a keyed store. The seven values a node holds today keep their stored fields, so `content.text` and node equality cost what they cost now. Any other key goes in one dictionary, `others`, empty for the 16 kinds.
- The coding writes every property as a flat key with today's omissions, so a version 4 design is written as the same bytes.
- Each surface then loops over the kind's properties: the validator over their rules, `LookWords` over their look-word tables, the outline and the canvas picture over the same tables, the Format panel over their controls, and A2UI over the mapping.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI (the Format panel only), Swift Testing, XCUITest, XcodeGen, the official A2UI Swift package (`A2UISwiftCore`, `BasicCatalog`).

**Spec:** `docs/superpowers/specs/2026-11-30-component-catalogue-design.md`. Read Intent, Where things stand, Goals 1, 2 and 7, the Anti-goals, the Constraints, §1, §2, §5, §9, §11 and §12, My calls 2, 3 and 17, and "How the work is split" item 1.

**Starts when:** now, on `feature/component-catalogue` at 01a3027 (the spec's commit). Plans 2 and 3 start from this plan's end.

## Calls made in this plan

"Ruling" marks a call where this plan does something the spec says otherwise, or doesn't say. Each is copied into the ledger's Rulings for the final report.

1. **The seven values keep their fields.** `LayerNode.Content` keeps `text`, `symbol`, `shape`, `imageID`, `isOn`, `value` and `buttonLook` as stored fields. The keyed store reads and writes them by key (`content[.isOn]`). Only a key beyond these seven goes in `others`.
   - Why: layout reads `content.text` on every measure, and node views compare nodes on every update. A stored field costs nothing extra, and an empty dictionary adds one cheap comparison. Every call site keeps compiling (spec §2: "typed accessors keep their names").
2. **A value reads as absent where the file leaves it out.** An empty text, `isOn` true, and a nil field read as no value: `content[.text] == nil`. What an absent value means is its spec's `defaultValue`: an empty text, on, a progress of 0.5, a filled button, a rectangle.
   - Why: the coding then has one rule, "write what is held", and keeps today's omissions.
3. **Ruling: four property types wait for plan 4.** Plan 1 defines the seven types the 16 kinds use: `text`, `bool`, `fraction`, `symbol`, `shape`, `image`, `choice`.
   - `texts`, `items`, `number(range:step:)` and `index(into:)` come with plan 4's six kinds, the first that use them. So do their storage, validator rules (clamping, an index kept in its list, a list never empty and cut at its maximum), outline forms, Format panel controls and A2UI fields.
   - The spec's split puts "generic validation" in plan 1. Here plan 1 makes validation a loop over property rules, and plan 4 adds the rules for its types.
   - Why: a rule no kind uses can't be tested against a real kind. Every surface switches exhaustively over `PropertyType`, so a new case makes the compiler list each place plan 4 must handle.
4. **Ruling: two of the spec's `PropertySpec` fields wait for their first reader.**
   - `modelDescription` and "whether voice may set it" join `PropertySpec` in the plan whose surface first reads them: A2UI schemas made from properties (plan 4), the screen prompts (plan 6).
   - Plan 1 adds two fields the spec doesn't list, because plan 1's surfaces read them. `placeholder` is what an outline line without words fills in, as the kind's placeholder and a symbol's `star` do today. `spokenName` is what voice calls the property when it says what a command changed ("on or off setting", as today).
5. **Words go to the kind's words property, else to `text`.** An outline line's words fill the kind's first property written as words: `text`, or a symbol's `symbol`. A kind with none (image, toggle, divider, …) keeps them in `text`, as today. So `toggle: Wi-Fi` still keeps "Wi-Fi", and the canvas picture still tells it. (Spec §5: "Words fill the kind's first text property, as today.")
6. **A value this build can't read keeps the node raw.** A choice word that isn't one of its words, or a shape this build doesn't know, fails the node's read. The node is then kept whole as an `UnreadChild`, as today's typed enums make it. A key this build doesn't know is kept in `UnknownKeys`.
   - Why: a newer Layer may add a button look. This build must not drop it on save (anti-goal: a file loses content).
7. **Property look words apply only to a kind that has the property.** `off` on a text no longer writes `isOn: false`, and `40%` on a button no longer writes `value`.
   - Style words (`blue`, `bold`, `18pt`, `text grey`) stay kind-free: spec §5 keeps them "as now".
   - This is the change the spec asks for ("applied without checking the kind" is listed as the problem). It moves no golden.
8. **Ruling: the canvas picture tells what the catalogue says the kind shows.** The hard-coded sets at `CanvasPicture+Capture.swift:120-127` go (§5).
   - The fill colour is told for kinds with the `.fill` trait, and a bool property's word always.
   - So a shape gains `colour …` and `on`/`off`. An avatar, whose tint is never drawn, loses `colour …`.
   - This changes what models are told about shapes and avatars, which "nothing visible changes" didn't foresee. The picture's golden is re-recorded once, in Task 6, on those two lines only.
9. **Symbols are kept as written.** The spec's "an unknown symbol name falls back as `SystemSymbol.resolve` does now" stays where it happens today. A node keeps the name it was given, and only what is drawn resolves it. `SystemSymbol` needs UIKit, which `Layer/Tree/` can't use, so the validator changes no symbol.
10. **The Format panel's property section shows today's three controls.** Bool, fraction and choice properties get the toggle, the progress slider and the segmented picker, in today's place with today's labels.
    - Text stays in its own section.
    - Symbol, shape and image show nothing new. A symbol search would be a visible change; plan 4 adds it with the list row's symbol, along with the controls for its new types.
11. **Get Design Layout keeps its keys.** `DesignLayoutWriter` writes `on`, `progress`, `buttonStyle` and `shape` as now: they are a published data format, pinned by `DesignLayout-*.json`. It asks whether the kind has the property instead of a trait or a kind.
12. **A2UI: Layer's own components by the mapping; other renderers' readings stay.**
    - The exporter writes every leaf from its kind's `A2UIMapping`.
    - The importer reads Layer's own five leaf components (`LayerToggle`, `LayerRadio`, `LayerProgress`, `LayerSymbol`, `LayerShape`) by the mapping alone.
    - The Basic components keep the readings that make sense of other renderers' A2UI: a heading Text is a title, an icon-only Button is a symbol, a CheckBox is a row. They take from the mapping the kind an Image's variant names, and the button-look words.
    - Layer's five components now read their fields with the importer's binding-aware readers, as the Basic components already do. So one import changes: a `LayerProgress` value bound to the data model, or written as text ("0.5"), is now read, as a Slider's is. Before, it was ignored.
    - `LayerCatalog`'s eight hand-written schemas stay (spec "Left to the builder").
13. **Siri's and voice's look-word descriptions stay literals.** App Intents descriptions and `@Guide` text are fixed when the app is built (spec Constraints). Plan 1 changes how their words are read (`LookWords`, from the tables), not their text. The test that holds their look words to the catalogue joins plan 2's literal tests.
14. **`Look` keeps its names.** `Look.isOn`, `.value` and `.buttonLook` become computed over `Look.properties`, so the outline and its tests keep reading them. `Look.Part`'s three property cases become `.property(PropertyKey)`.
15. **A value on a kind without its property is still held to its key's rule.** The validator checks a value by the node's kind's spec, else by the first spec the catalogue declares for that key (`Catalogue.anyProperty`). Today's `value` rule applies to every kind, and still does.
16. **Today's output is pinned before anything moves** (Task 1). The bytes a version 4 design is written as, the A2UI export of every kind and the canvas picture of every kind become goldens, recorded from 01a3027's code.

## Global Constraints

- **Platform:** iPadOS 27, Swift 6 strict concurrency, Swift Testing for unit tests (`@Suite`, `@Test`, `#expect`, `#require`). Regenerate the project with `xcodegen generate` after adding files, and commit `Layer.xcodeproj/project.pbxproj` with the task.
- **macOS builds:** `Layer/Tree/` and `Layer/Components/` build on macOS too, so there is no UIKit and no SwiftUI in them. The screen and sketch harnesses compile them. From Task 2 both harnesses copy `Layer/Components/*.swift`, so a new file there needs no other change.
- **Type names:** `PropertyKey`, `PropertyValue`, `PropertyType`, `PropertySpec`, `OutlineForm`, `ValueWords`, `A2UIMapping` and `PropertyControl` are top level. None clashes with SwiftUI.
- **Every `xcodebuild` command** (in this plan, in scripts and in docs) passes `-skipPackagePluginValidation`.
- **The file:**
  - It stays version 4, and `design.json` is encoded with `.sortedKeys`.
  - A version 4 design is written as the same bytes before and after this plan (Task 1's `encoded-*.json` goldens).
- **Goldens stay byte for byte, through every task:**
  - `LayerTests/Goldens/ComponentKinds.txt` (`ComponentCatalogueTests`);
  - `LayerTests/Goldens/Code/*.swift.txt` (`SwiftUIExportTests`), `sketch-structure.swift.txt` frozen;
  - `LayerTests/Goldens/DesignLayout-*.json` and `SketchReadings.txt`;
  - Task 1's `Goldens/Encoded/encoded-*.json` and `Goldens/A2UI-kinds.jsonl`;
  - Task 1's `Goldens/CanvasPicture-kinds.txt`, except its one re-record in Task 6 (call 8).
- **The canvas:** `NodeViewTests`' pixel tests pass unchanged. The build counters (`CanvasWork.builtNodeView`, asserted in `NodeViewTests` and `CanvasNeverLowersTests`) stay as the tests pin them.
- **Hot paths:** `content.text`, `.symbol`, `.shape`, `.imageID`, `.isOn`, `.value` and `.buttonLook` stay stored fields. Nothing in layout, measuring or a node view's equality looks a key up in a dictionary.
- **Budgets and measuring (Tasks 1, 3 and 9):**
  - A simple layout update's p95 stays under 16 ms.
  - Node equality, reading every text, opening and saving, and the large-design drag frame show no measurable regression. That means each median p50 is within 5% of the baseline's, or within the baseline's own run-to-run spread if that is wider, measured in the same hour.
  - Timed runs happen only while no other `xcodebuild` runs and the 1-minute load is under 20. Record the loads in the ledger.
- **Nothing visible changes,** except calls 7, 8 and 12's bound progress.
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
- **The test-fallout policy.** A test written before this plan may be changed only if it:
  - (a) calls an API this plan replaces, and only the call changes. The APIs are `ComponentSpec.Traits.onState`, `.value` and `.buttonLooks`, and `ComponentSpec.onName` (to `spec.property(_:)` and its `label`); `Look.Part.isOn`, `.value`, `.buttonLook` and `Look.Part.allCases` (to `.property(_:)` and `Look.Part.ordered(_:)`); and `LayerLook.ContentFields`.
  - (b) classes `LayerNode`'s fields (`SkippedWorkTests`, `TreeRevertTests`), which ask for a new field to be classed: `content.others` is layout-free and reverted key by key.
  - (c) pins a shape's or an avatar's canvas-picture words (call 8).
  - (d) asserts that a property look word changes a kind without that property (call 7).

  Each change is listed in its task, or recorded in the ledger with its clause. Every other failure is a bug to fix, not a test to change.
- **The ledger** is `.superpowers/sdd/component-catalogue/progress.md`. Each task adds a line to its Log, and every ruling above goes under Rulings.
- **Commits:** plain sentences in the repo's style, no prefixes. `git add` the task's files by name.

## Review Focus

1. **Values left on a kind that doesn't have the property.** An outline's `toggle: Wi-Fi` keeps text on a toggle, and a kind changed by hand keeps the old kind's values. They are kept and saved, never shown, still held to their key's rule, and never set by look words. Owned by:
   - Task 3: `valuesOnAKindWithoutThePropertyAreKeptAndWritten`;
   - Task 4: `aFractionOnAnotherKindIsStillHeldToItsRule`;
   - Task 5: `aLookWordLeavesAKindWithoutThePropertyAlone`.
2. **A2UI from another renderer, or written by hand.** Layer's own components may come with missing fields, wrong types, unknown shapes or Image variants Layer doesn't name. Each reads as it did, the catalogue's validation still reports it, and nothing crashes. Owned by Task 8: `aLayerComponentWithMissingOrWrongFieldsReadsAsBefore`.
3. **A file from a newer Layer.** It may hold a button look or shape this build doesn't know, or a property key it doesn't know on a kind it does. Nothing may be lost on save: the unknown key is kept and written back, and a node with an unknown choice word is kept whole as an unread child. Owned by Task 3: `aButtonLookThisBuildDoesntKnowKeepsTheNodeWhole`, `aKeyThisBuildDoesntKnowIsKeptAndWrittenBack`.
4. **Undo of a property change made beside another edit.** Undo takes back only the key its step changed, in `others` as in the seven fields. Owned by Task 3: `undoTakesBackOnlyThePropertyItsStepChanged`.
5. **A number that isn't one, on any path.** A progress value of NaN or 5 from code, A2UI, look words or the panel. It never traps, and is told and drawn within 0 to 100%. Owned by:
   - Task 4: `aFractionIsKeptBetweenNoneAndAll`;
   - Task 5: `aPercentageIsKeptBetweenNoneAndAll`;
   - Task 6: `aValueThatIsntANumberIsToldAsNoProgress`.

## File Structure

New files:
- `Layer/Components/PropertySpec.swift`: `PropertyKey`, `PropertyValue`, `PropertyType`, `OutlineForm`, `ValueWords`, `PropertySpec` and its factories for the seven properties there are (Task 2).
- `Layer/Components/PropertySpec+Rules.swift`: what a value is kept as, and when it is bad (Task 4).
- `Layer/Components/A2UIMapping.swift`: the A2UI component a kind is written as, field by field (Task 8).
- `Layer/Tree/LayerNode+Properties.swift`: the keyed store on `Content`, a node's held keys, `LayerNode.set(_:to:)` and `writtenWords` (Tasks 3, 5 and 6).
- `Layer/Tree/LayerNode+PropertyCoding.swift`: properties read and written as flat keys, and as A2UI's metadata object (Tasks 3 and 8).
- `Layer/Chrome/PropertyControls.swift`: `PropertyControl`, which control a property gets, and the Format panel's property section (Task 7).
- Tests, one suite each: `PropertyGoldenTests`, `PropertyStoreBenchmarkTests`, `PropertySpecTests`, `PropertyStoreTests`, `PropertyRulesTests`, `PropertyLookWordsTests`, `PropertyOutlineTests`, `PropertyControlTests` and `A2UIMappingTests`, each in `LayerTests/<Suite>.swift`. Also `LayerTests/Support/PropertyShowcase.swift`.
- Goldens: `LayerTests/Goldens/Encoded/encoded-*.json` (five), `LayerTests/Goldens/A2UI-kinds.jsonl` and `LayerTests/Goldens/CanvasPicture-kinds.txt`. Resource names are flat in the test bundle, so none may share a name with a fixture.
- `docs/benchmarks/component-catalogue.md`: the numbers for this project, started here.

Changed files, by task, are listed in each task. Plan 2 moves each kind's entry into `Layer/Components/Kinds/<Kind>.swift`; until then entries stay in `Catalogue.swift`.

---

### Task 1: Today's output pinned, and the baseline measured

**Files:**
- Create: `LayerTests/Support/PropertyShowcase.swift`, `LayerTests/PropertyGoldenTests.swift`, `LayerTests/PropertyStoreBenchmarkTests.swift`
- Create (recorded): `LayerTests/Goldens/Encoded/encoded-design-profile.json`, `encoded-design-sketch.json`, `encoded-design-sketched-milestone.json`, `encoded-design-structures.json`, `encoded-showcase.json`; `LayerTests/Goldens/A2UI-kinds.jsonl`; `LayerTests/Goldens/CanvasPicture-kinds.txt`
- Create: `docs/benchmarks/component-catalogue.md`
- Modify: `LayerTests/StoreChangeBenchmarkTests.swift:122` (`largeDesign(screens:)` from `private static` to `static`, so the new benchmark can build it)

**Interfaces:**
- Produces, for the tests of every later task:
  ```swift
  enum PropertyShowcase {
      static func id(_ n: Int) -> UUID            // "00000000-0000-0000-0000-" + n as 12 digits
      static func leaves() -> [LayerNode]         // the 16 below, in order, fixed sizing, each at its frame
      static func root() -> LayerNode             // id(100): a column (spacing 12, .start) of leaves(), each sized .fit
      static func design() -> TreeContent         // screen id(200) "Showcase", iPhone, free root id(201) holding
                                                  // every leaf but the sticky note, the root as `TreeManifest.decode`
                                                  // keeps one (the iPhone's bounds, fixed sizing); the sticky note on
                                                  // the canvas at scale 1
  }
  ```

  | n | Kind | What it holds and how it looks | Frame |
  |---|---|---|---|
  | 1 | title | "Welcome back", 30 pt, bold | each leaf at (20, 60 + 48 × (n − 1)), 200 × 40, except the sticky note at (500, 0), 150 × 150 |
  | 2 | body | "Two lines\nof words", text colour #8E8E93 | |
  | 3 | image | name "Cover", imageID `id(300)` | |
  | 4 | button | "Sign in", bordered, tint #FF3B30 | |
  | 5 | textField | "Email" | |
  | 6 | divider | nothing | |
  | 7 | symbol | "heart.fill", tint #007AFF | |
  | 8 | text | "Label", trailing | |
  | 9 | stickyNote | "Note" | |
  | 10 | toggle | off, name "Wi-Fi", text "Wi-Fi" (as an outline leaves it) | |
  | 11 | avatar | name "Alex" | |
  | 12 | checkbox | off, name "Agree" | |
  | 13 | radio | off | |
  | 14 | progress | value 0.25 | |
  | 15 | shape | star, off, tint #34C759 | |
  | 16 | text | "Stray", `isOn` false, `value` 0.3 (values its kind doesn't have) | |

- Produces: the BENCH lines `BENCH properties equality`, `BENCH properties text`, `BENCH properties decode` and `BENCH properties encode`, each with `p50=` and `p95=` in ms.

- [ ] **Step 1: Check the starting point.** Run `xcodegen generate`, then the full unit suite. Expected: TEST SUCCEEDED. Add to the ledger's Log the time and that 01a3027 is green.

- [ ] **Step 2: Write `PropertyShowcase`** as the Interfaces block and table say.

- [ ] **Step 3: Write `PropertyGoldenTests`** (`@Suite struct PropertyGoldenTests`, `@MainActor`). The file's header says how to record: run the suite with `TEST_RUNNER_LAYER_RECORD_PROPERTIES` set to a folder on this Mac, then copy what it writes into `LayerTests/Goldens/` (the `encoded-*` files into `Goldens/Encoded/`). When `LAYER_RECORD_PROPERTIES` is set, each test writes its file and returns.
  - `aDesignIsWrittenAsTheSameBytes`:
    - For each fixture `design-profile`, `design-sketch`, `design-sketched-milestone` and `design-structures`: `TreeManifest.encode` of `TreeManifest.decode(fixture)`'s content and file name equals the bytes of `encoded-<fixture>.json`.
    - `TreeManifest.encode(PropertyShowcase.design(), fileName: "Showcase")` equals `encoded-showcase.json`.
    - The showcase decoded from its bytes equals `PropertyShowcase.design()`.
  - `everyKindIsExportedToA2UIAsRecorded`: `A2UIExporter.jsonLines(for: PropertyShowcase.root(), surfaceID: "showcase")` equals `A2UI-kinds.jsonl`.
  - `thePictureOfEveryKindIsAsRecorded`:
    - An `AppModel(document: LayerDocument())` gets the screen's leaves through `store.addFreeScreen(_:name: "Showcase")` and the sticky note through `store.addCanvasNode(_:)`.
    - `CanvasPicture.capture(from: model, handles: VoiceHandles()).text(.full)` equals `CanvasPicture-kinds.txt`.

- [ ] **Step 4: Record.** Run `PropertyGoldenTests` with `TEST_RUNNER_LAYER_RECORD_PROPERTIES="<a folder>"`, copy the seven files into place, and run `xcodegen generate`. Read each file once:
  - the A2UI lines hold one component per showcase leaf, plus the button's `_label`;
  - the picture lists the toggle as "Wi-Fi", and shows `off` on the toggle, checkbox and radio, and `25%` on the progress bar.

- [ ] **Step 5: Run them.** Run `PropertyGoldenTests` without the variable. Expected: PASS, 3 tests.

- [ ] **Step 6: Write `PropertyStoreBenchmarkTests`.** It has `@Suite("Property store benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))`.
  - The design is `StoreChangeBenchmarkTests.largeDesign(screens: 49)`, 4,994 nodes. Two copies are each decoded from its encoding, so they are equal and share no storage.
  - `nodeEquality`: the two copies compared with `==`, 50 runs.
  - `readingEveryText`: the sum of `content.text.utf8.count` over every node of one copy, 50 runs.
  - `openingAndSaving`: `TreeManifest.decode` and `TreeManifest.encode` of the design, 10 runs each, one untimed first.
  - Each prints its `BENCH` line with p50 and p95 in ms, as `StoreChangeBenchmarkTests` prints its own.

- [ ] **Step 7: Measure the baseline.** On a quiet machine, run `PropertyStoreBenchmarkTests`, then `StoreChangeBenchmarkTests`, three times each, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`.
  - Create `docs/benchmarks/component-catalogue.md` with a table of rows and two columns: "Baseline (01a3027 and Task 1's tests)" and "After plan 1".
  - The rows: equality, reading every text, opening, saving, then from `StoreChangeBenchmarkTests` the 100-node screen's changes, the large design's changes with their reads, the large design's drag frame, and opening a large design.
  - Fill the baseline column with the medians of the three runs, and note the loads.
  - Expected: every `p95` of a change under 16 ms. The drag frame on the large design is near the sweep's 0.598 ms.

- [ ] **Step 8: Commit.** `git add` the new tests, the support file, the seven goldens, `StoreChangeBenchmarkTests.swift`, the benchmark doc and `Layer.xcodeproj/project.pbxproj`. Message: `Today's output pinned before properties: a version 4 design's bytes, every kind's A2UI export and canvas picture as goldens, and the property store's baseline measured`

---

### Task 2: Property types and the catalogue's properties

**Files:**
- Create: `Layer/Components/PropertySpec.swift`
- Modify: `Layer/Components/ComponentSpec.swift:16` (`placeholder` becomes computed) and the new fields; `Layer/Components/Catalogue.swift` (each entry's `properties` and minimums, and `propertyTypes`, `anyProperty`)
- Modify: `Tools/ScreenBenchmarkHarness/run.sh:32` and `Tools/SketchBenchmarkHarness/run.sh:21-22` (copy `Layer/Components/*.swift` in place of the two named files)
- Test: `LayerTests/PropertySpecTests.swift`

**Interfaces:**
- Produces (in `PropertySpec.swift`):
  ```swift
  /// A property's stable name: its key in the catalogue and its JSON key on the node.
  struct PropertyKey: RawRepresentable, Hashable, Comparable, Sendable, CodingKey, ExpressibleByStringLiteral {
      let rawValue: String
      init(rawValue: String)
      init(stringLiteral value: String)
      // CodingKey: stringValue is rawValue; intValue is nil.
      static let text: PropertyKey, symbol: PropertyKey, shape: PropertyKey, imageID: PropertyKey,
                 isOn: PropertyKey, value: PropertyKey, buttonLook: PropertyKey
      /// The seven a node had fields for before properties, in the order the file has always listed them.
      /// Each keeps a stored field in `LayerNode.Content`.
      static let slots: [PropertyKey]      // [.text, .symbol, .shape, .imageID, .isOn, .value, .buttonLook]
  }
  /// A property's value as a node holds it: one case for each way it is written in the file.
  enum PropertyValue: Equatable, Sendable {
      case text(String)      // text, symbol and choice properties
      case bool(Bool)
      case number(Double)    // fraction properties
      case shape(ShapeKind)
      case image(UUID)
  }
  enum PropertyType: Equatable, Sendable {
      case text, bool, fraction, symbol, shape, image
      case choice([String])  // its words, in the order the Format panel shows them
  }
  /// How the outline writes a property, and how look words set it.
  enum OutlineForm: Equatable, Sendable {
      case words                       // the line's words: `button: Sign in`
      case lookWords([ValueWords])     // look words in brackets; each value's first word is the one written
      case percent                     // `40%`
      case notWritten                  // a picture, a shape's kind
  }
  struct ValueWords: Equatable, Sendable { var value: PropertyValue; var words: [String] }
  struct PropertySpec: Equatable, Sendable {
      var key: PropertyKey
      var type: PropertyType
      var defaultValue: PropertyValue?   // what it reads as when nothing is held; nil: nothing
      var placeholder: PropertyValue?    // what a new one, or an outline line without words, starts with
      var label: String                  // its name in the Format panel
      var spokenName: String             // what voice calls it when it says what a command changed
      var outline: OutlineForm
  }
  extension PropertySpec {
      static func text(placeholder: String) -> PropertySpec
      static let symbolName: PropertySpec, picture: PropertySpec, shapeKind: PropertySpec
      static func isOn(label: String) -> PropertySpec
      static let progress: PropertySpec, buttonLook: PropertySpec
  }
  ```
- Produces (on `ComponentSpec` and `Catalogue`):
  ```swift
  var properties: [PropertySpec] = []
  var minimumFontSize: CGFloat? = nil        // the least its text is raised to in a generated tree
  var minimumHeight: CGFloat? = nil          // the least a fixed height is raised to in a generated tree
  var placeholder: String { get }            // its `text` property's placeholder words, else ""
  func property(_ key: PropertyKey) -> PropertySpec?
  /// The key an outline line's words fill: its first property written as words, else `.text` (call 5).
  var wordsKey: PropertyKey { get }
  // Catalogue
  /// The type each key has wherever it is declared: what the coding reads it as. Built once.
  static let propertyTypes: [PropertyKey: PropertyType]
  /// The first spec for `key` in `ElementKind.allCases` order: the rule for a value on a kind without it (call 15).
  static func anyProperty(_ key: PropertyKey) -> PropertySpec?
  ```
- The seven properties (exact values):

  | Factory | key | type | defaultValue | placeholder | label | spokenName | outline |
  |---|---|---|---|---|---|---|---|
  | `text(placeholder:)` | text | text | `.text("")` | `.text(<placeholder>)` | "Text" | "text" | `.words` |
  | `symbolName` | symbol | symbol | nil | `.text("star")` | "Symbol" | "symbol" | `.words` |
  | `picture` | imageID | image | nil | nil | "Image" | "picture" | `.notWritten` |
  | `shapeKind` | shape | shape | `.shape(.rectangle)` | nil | "Shape" | "shape" | `.notWritten` |
  | `isOn(label:)` | isOn | bool | `.bool(true)` | nil | `<label>` | "on or off setting" | `.lookWords` below |
  | `progress` | value | fraction | `.number(0.5)` | nil | "Progress" | "value" | `.percent` |
  | `buttonLook` | buttonLook | `.choice(["filled", "bordered", "plain"])` | `.text("filled")` | nil | "Button style" | "button style" | `.lookWords` below |

  - `isOn`'s words: `true` is `on, checked, ticked, selected`; `false` is `off, unchecked, unticked, unselected`.
  - `buttonLook`'s words: `filled` is `filled, solid, primary`; `bordered` is `bordered, outlined, secondary`; `plain` is `plain, borderless, link, text only`.
- Each kind's properties, in order:
  - title, body, textField, text, stickyNote: `[.text(placeholder:)]` with the kind's placeholder today;
  - button: `[.text(placeholder: "Continue"), .buttonLook]`;
  - image, avatar: `[.picture]`;
  - symbol: `[.symbolName]`;
  - toggle, checkbox, radio: `[.isOn(label: "On")]`, `"Checked"`, `"Selected"`;
  - shape: `[.shapeKind, .isOn(label: "Filled")]`;
  - progress: `[.progress]`;
  - divider, drawing, group, card: `[]`.
- Minimums: title, body and text have `minimumFontSize: 11`; button and textField have `minimumHeight: 44`. No other kind has either.
- Seam for later plans:
  - `ComponentSpec` gains `recipe` (plan 2), `natural` (plan 2), `library` (plan 2), `exposure` (plan 2, read by plans 2 and 6) and `modelDescription` (plan 6).
  - `PropertySpec` gains `modelDescription` and `voiceSets` (call 4).
  - `PropertyType` gains `texts`, `items`, `number(range:step:)` and `index(into:)` (plan 4); `PropertyValue` gains a case for lists and one for items.
  - Plan 3's image `aspect` is a `.choice` property.

- [ ] **Step 1: Write the failing tests** in `PropertySpecTests` (`@Suite struct PropertySpecTests`):
  - `everyKindHoldsWhatItShowsToday`: `ElementKind.allCases.map { $0.spec.properties.map(\.key) }` equals the list above, kind by kind.
  - `eachPropertyIsAsTheTableSays`: for every kind, every spec equals its factory's value in the table. The four `isOn` labels are "On", "Checked", "Selected" and "Filled".
  - `aKindsPlaceholderIsItsTextsPlaceholder`: every `kind.placeholder` is the same string it is today (title "Title", button "Continue", textField "Placeholder", text "Text", stickyNote "Note", body its sentence, every other kind ""). `ElementKind.symbol.spec.property(.symbol)?.placeholder == .text("star")`.
  - `wordsGoWhereTheOutlinePutsThemToday`: `wordsKey` is `.symbol` for symbol and `.text` for every other kind.
  - `aKeyHasOneTypeWhereverItIsDeclared`: every spec for a key has the type `Catalogue.propertyTypes[key]`. `Set(Catalogue.propertyTypes.keys) == Set(PropertyKey.slots)`.
  - `eachLookWordMeansOneThing`: over every kind's `.lookWords`, no word names two (key, value) pairs. A choice's words in its type and its look words name the same values.
  - `theMinimumsAreTheValidatorsToday`: the kinds with `minimumFontSize == 11` are exactly title, body and text; those with `minimumHeight == 44` are exactly button and textField.

- [ ] **Step 2: Run them.** Run `PropertySpecTests`. Expected: FAIL to build (`PropertySpec` doesn't exist).

- [ ] **Step 3: Implement `PropertySpec.swift`, the `ComponentSpec` fields and each entry.** Move each entry's `placeholder:` into its `text` property. `Catalogue.propertyTypes` is a `static let` built from `ElementKind.allCases`. Change the two `run.sh` files to copy `"$R"/Layer/Components/*.swift` (`"$REPO_ROOT"/Layer/Components/*.swift`).

- [ ] **Step 4: Run them.** Run `PropertySpecTests` and `ComponentCatalogueTests`, then the full unit suite. Expected: PASS, with `ComponentKinds.txt` unchanged.

- [ ] **Step 5: Check the harnesses build.** Run `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check`. Expected: both build, and their checks print as they did.

- [ ] **Step 6: Commit.** Message: `Each kind declares its properties in the catalogue: the seven values a node holds, with their defaults, placeholders, Format panel labels, spoken names and outline forms, and the validator's minimums`

---

### Task 3: The keyed content store and flat-key coding

**Files:**
- Modify: `Layer/Tree/LayerNode.swift:120-130` (`Content` gains `others`)
- Create: `Layer/Tree/LayerNode+Properties.swift`, `Layer/Tree/LayerNode+PropertyCoding.swift`
- Modify: `Layer/Tree/LayerNode+Coding.swift:12-16, 33-39, 48, 74-80` (the content keys leave `CodingKeys`; properties are read and written by the new coding)
- Modify: `Layer/Tree/TreeRevert.swift:15-24, 41-78` (`content.others` reverted key by key)
- Modify (clause b): `LayerTests/SkippedWorkTests.swift:191-196` (`"content.others"` joins `layoutFree`) and its `changes()` (`"content.others": { $0.content.others["detail"] = .text("Fri") }`); `LayerTests/TreeRevertTests.swift:95-131` (the same change)
- Test: `LayerTests/PropertyStoreTests.swift`

**Interfaces:**
- Consumes: `PropertyKey`, `PropertyValue`, `PropertyType`, `PropertySpec`, `Catalogue.propertyTypes` (Task 2).
- Produces:
  ```swift
  extension LayerNode.Content {
      var others: [PropertyKey: PropertyValue]    // stored; every key beyond the seven slots. Empty for the 16 kinds
      /// The value held for `key`, nil when none is (call 2). Setting a slot writes its field; nil clears it (an empty
      /// text, on, nil). A value of the wrong case for a slot, or a choice word its field can't hold, is ignored.
      subscript(key: PropertyKey) -> PropertyValue? { get set }
      /// Every key holding a value: the slots in `PropertyKey.slots` order, then `others` by key.
      var heldKeys: [PropertyKey] { get }
      /// What `spec` reads as here: the value held, else its default.
      func value(of spec: PropertySpec) -> PropertyValue?
  }
  extension LayerNode.Content {
      /// Reads each key of `types` present in the object `decoder` reads. A value of the wrong shape, or a choice
      /// word not among its words, throws, as a typed field does (call 6). `ink` is never read.
      init(properties decoder: any Decoder, types: [PropertyKey: PropertyType] = Catalogue.propertyTypes) throws
      /// Writes every held value as a flat key of the object `encoder` writes.
      func encodeProperties(to encoder: any Encoder) throws
  }
  extension LayerNode {
      /// The node's own keys (`CodingKeys`, now `CaseIterable`), which no property key may be.
      static let ownKeys: Set<String>
  }
  ```
- Seam: `content.others` is classed layout-free. Plan 3's image `aspect` is the first property layout reads beyond `text`. Plan 3 re-classes `content.others` as read by layout, and teaches `LayoutEngine.laysOutAlike` to compare it.

- [ ] **Step 1: Write the failing tests** in `PropertyStoreTests` (`@Suite struct PropertyStoreTests`):
  - `theSlotsReadAsTheFileWritesThem`:
    - `Content()[.text] == nil`, and text "Hi" reads `.text("Hi")`.
    - `isOn` true reads nil, and false reads `.bool(false)`.
    - `value` nil reads nil, and 0.3 reads `.number(0.3)`.
    - `buttonLook` `.plain` reads `.text("plain")`; `shape` `.star` reads `.shape(.star)`; `imageID` u reads `.image(u)`.
    - `symbol` "" reads `.text("")`.
  - `settingASlotWritesItsField`:
    - `[.isOn] = .bool(false)` makes `isOn` false; `= nil` makes it true.
    - `[.buttonLook] = .text("bordered")` makes `.bordered`; `.text("glass")` leaves it as it was.
    - `[.text] = .bool(true)` leaves `text` as it was.
  - `anyOtherKeyIsHeldInOthers`: `content["detail"] = .text("Fri")` gives `others == ["detail": .text("Fri")]` and `heldKeys == ["detail"]`. A node holding text, off and `detail` lists `[.text, .isOn, "detail"]`.
  - `aPropertyBeyondTheSlotsIsAFlatKey`:
    - Use a test `Decodable` that calls `Content(properties:types:)` with `["detail": .text, "amount": .fraction]` and writes back with `encodeProperties(to:)`.
    - `{"detail":"Fri","amount":2}` reads `others == ["detail": .text("Fri"), "amount": .number(2)]`.
    - It writes `{"amount":2,"detail":"Fri"}` with sorted keys.
  - `noPropertyKeyIsANodesOwnKey`: `Set(Catalogue.propertyTypes.keys.map(\.rawValue)).isDisjoint(with: LayerNode.ownKeys)`. `ownKeys` holds `id`, `kind`, `children`, `frame` and `style` (spot check).
  - `aButtonLookThisBuildDoesntKnowKeepsTheNodeWhole`: a group whose children are `[text, {"id":…,"kind":"button","buttonLook":"glass"}]` decodes to one child and one `UnreadChild` at index 1. Its encoding contains `"buttonLook":"glass"`.
  - `aKeyThisBuildDoesntKnowIsKeptAndWrittenBack`: `{"id":…,"kind":"text","segments":["Day"]}` keeps `unknownKeys["segments"]`, and its encoding contains `"segments":["Day"]`.
  - `valuesOnAKindWithoutThePropertyAreKeptAndWritten`: showcase leaf 16 (text, `isOn` false, `value` 0.3) round-trips through `JSONEncoder` and `JSONDecoder` equal, and its JSON has `"isOn":false` and `"value":0.3`.
  - `undoTakesBackOnlyThePropertyItsStepChanged`: `LayerNode.reverting(current, after:, to: before)`, where `before.others` is `[:]`, `after.others` is `["detail": .text("A")]`, and `current.others` is `["detail": .text("A"), "amount": .number(2)]`. The result's `others == ["amount": .number(2)]`.

- [ ] **Step 2: Run them.** Run `PropertyStoreTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the store, the coding and the revert.**
  - `others` is a stored field of `Content` in `LayerNode.swift`.
  - The node's coding:
    - decodes `content = try Content(properties: decoder)`;
    - reads its unknown keys with `UnknownKeys(from:besidesNamed:)`, given `ownKeys` and every key of `Catalogue.propertyTypes`;
    - encodes with `content.encodeProperties(to:)` where the seven `encode` lines were.
  - Each value is written as the typed field wrote it: a `String`, `Bool`, `Double`, `ShapeKind` or `UUID`.
  - `TreeRevert` names `content.others` among its fields. It reverts `others` key by key: a key whose value the step changed goes back, and the rest stay.
  - Class `content.others` in the two test files, as Files says (clause b).

- [ ] **Step 4: Run them.** Run `PropertyStoreTests`, `PropertyGoldenTests`, `LayerNodeTests`, `TreeContentTests`, `TreeRevertTests` and `SkippedWorkTests`, then the full unit suite. Expected: PASS, with every encoded golden byte for byte.

- [ ] **Step 5: A quick check of the hot paths.** On a quiet machine, run `PropertyStoreBenchmarkTests` once. Compare with Task 1's baseline in the doc. Expected: each p50 within the bar (Global Constraints). If one isn't, find why before committing; the full measure is Task 9's.

- [ ] **Step 6: Commit.** Message: `A node's content is a keyed store: the seven values keep their fields and read by key, any other key is held in others, every property is written as a flat key with today's omissions, and undo takes back one key at a time`

---

### Task 4: Validation by property rules

**Files:**
- Create: `Layer/Components/PropertySpec+Rules.swift`
- Modify: `Layer/Tree/TreeValidator.swift:52-57, 74-93, 107-113, 194-206, 213-253` (the per-kind checks and the progress rule)
- Test: `LayerTests/PropertyRulesTests.swift`

**Interfaces:**
- Consumes: `PropertySpec`, `Catalogue.anyProperty(_:)`, `ComponentSpec.minimumFontSize` and `minimumHeight` (Task 2); `Content.subscript` and `heldKeys` (Task 3).
- Produces:
  ```swift
  extension PropertySpec {
      /// `value` brought into this property's rule; nil when it can't be: the wrong case, a fraction that isn't finite,
      /// a choice word not among its words. A fraction is clamped to 0...1.
      func kept(_ value: PropertyValue) -> PropertyValue?
      /// Whether `value` is a number outside this property's rule: in plan 1, a fraction that isn't finite or is
      /// outside 0...1. The validator reports it as `.badGeometry`, as it does today.
      func isBad(_ value: PropertyValue) -> Bool
  }
  ```
- The validator's rules after this task:
  - A held value is checked by the node's kind's spec for its key, else by `Catalogue.anyProperty` (call 15).
  - `check` reports `.badGeometry` when `isBad` holds. `fixGenerated` sets each held key to `kept` (nil removes it).
  - The text check reads `spec.minimumFontSize`. The control check reads `spec.minimumHeight`. `smallestControlHeight` stays, since `SketchedNode` reads it.
- Seam: plan 4 adds the rules for `number` (clamped to its range), `index` (kept within its list) and lists (never empty, cut at their maximum). `isBad` grows with them.

- [ ] **Step 1: Write the failing tests** in `PropertyRulesTests` (`@Suite struct PropertyRulesTests`):
  - `aFractionIsKeptBetweenNoneAndAll`: `PropertySpec.progress.kept(.number(5)) == .number(1)`; `.number(-1)` gives `.number(0)`; `.number(.nan)` and `.number(.infinity)` give nil. `isBad(.number(1.5))` and `isBad(.number(.nan))` hold; `isBad(.number(0.4))` doesn't.
  - `aChoiceKeepsOnlyItsWords`: `PropertySpec.buttonLook.kept(.text("plain")) == .text("plain")`, `kept(.text("glass")) == nil`, and `isBad(.text("glass"))` is false.
  - `aValueOfTheWrongCaseIsNotKept`: `PropertySpec.isOn(label: "On").kept(.text("yes")) == nil`.
  - `aFractionOnAnotherKindIsStillHeldToItsRule`: a text with `content.value = 5`. `TreeValidator.check` reports `.badGeometry` for it. After `fixGenerated` the value is 1; with `.nan` it is nil.
  - `aStickyNotesSmallTextIsLeftAsItIs`: a sticky note at 8 pt gets no `.smallText` from `check`, and `fixGenerated` leaves 8, as today.

- [ ] **Step 2: Run them.** Run `PropertyRulesTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the rules and the validator's loop.**

- [ ] **Step 4: Run them.** Run `PropertyRulesTests`, `TreeValidatorTests`, `UnfixedIssuesTests` and `A2UIImportTests`, then the full unit suite. Expected: PASS, with `TreeValidatorTests` unchanged.

- [ ] **Step 5: Commit.** Message: `The validator holds each property to its rule, a fraction kept from none to all whatever kind it is on, and reads the least text size and control height from each kind's entry`

---

### Task 5: Look words on properties

**Files:**
- Modify: `Layer/Tree/LookWords.swift:6-104` (`Look`), `:108-172` (the tables, the reading, the writing)
- Modify: `Layer/Tree/LayerNode+Properties.swift` (`LayerNode.set(_:to:)`)
- Modify: `Layer/Voice/VoiceToolbox.swift:548-590` (`words(for:)` becomes internal; property parts are said by `spokenName`, in `Look.Part.ordered` order)
- Test: `LayerTests/PropertyLookWordsTests.swift`

**Interfaces:**
- Consumes: `PropertySpec.outline`, `spokenName` (Task 2); `Content.subscript` (Task 3); `PropertySpec.kept(_:)` (Task 4).
- Produces:
  ```swift
  struct Look {
      // width, tint, textColor, fontSize, fontWeight, cornerRadius, alignment, hasShadow, borderColor,
      // borderWidth, opacity: as today
      /// The property values the words asked for, by key. Applied only to a node whose kind has the property (call 7).
      var properties: [PropertyKey: PropertyValue] = [:]
      var isOn: Bool? { get set }            // over properties[.isOn] (call 14)
      var value: Double? { get set }
      var buttonLook: ButtonLook? { get set }
      enum Part: Hashable, Sendable {
          case width, tint, textColor, fontSize, fontWeight, cornerRadius, alignment, hasShadow, borderColor,
               borderWidth, opacity
          case property(PropertyKey)
          /// `parts` in the order voice says them: today's order, with property parts where isOn, value and
          /// buttonLook were, in `PropertyKey.slots` order, then by key.
          static func ordered(_ parts: Set<Part>) -> [Part]
      }
      // parts, without(_:) and withoutNumbers keep their meaning; withoutNumbers leaves every property alone.
  }
  enum LookWords {
      /// Every property look word in the catalogue: what it sets. Built once from every kind's `.lookWords`.
      static let propertyWordTable: [String: (key: PropertyKey, value: PropertyValue)]
      /// The keys a percentage sets: those written `.percent`.
      static let percentKeys: [PropertyKey]
      /// The look words that give a node's properties back, in its kind's order. A bool's word is always written; a
      /// choice's when it isn't the default; a percentage always, rounded to a whole number, and "0%" for a value that
      /// isn't finite (as `wholePoints` would say it).
      static func words(for node: LayerNode) -> [String]
  }
  extension LayerNode {
      /// Sets a property the node's kind has, kept by its rule; leaves a key the kind doesn't have alone. Whether it
      /// set anything.
      @discardableResult mutating func set(_ key: PropertyKey, to value: PropertyValue?) -> Bool
  }
  ```
- The reading order stays today's:
  1. width;
  2. weight;
  3. the property word table, where the on/off and button-look words were;
  4. alignment, shadow, opacity, border;
  5. a percentage for each of `percentKeys`, where `%` was;
  6. points, radius, text colour, colour.
- Seam: plan 4 adds its patterns at step 5 (`value 3`, `from 1 to 10`, `selected Week`), and plan 3 adds `square` and `16:9`. Each sets `properties[key]`, which the kind resolves when the look is applied.

- [ ] **Step 1: Write the failing tests** in `PropertyLookWordsTests` (`@Suite struct PropertyLookWordsTests`):
  - `everyLookWordSetsWhatItSetBefore`: a table of (word, kind, expected) applied to `LayerNode.standard(kind)`:
    - each of `on, checked, ticked, selected` on a toggle, checkbox, radio and shape gives `isOn` true;
    - each of `off, unchecked, unticked, unselected` gives false;
    - `filled, solid, primary` on a button give `.filled`; `bordered, outlined, secondary` give `.bordered`; `plain, borderless, link, text only` give `.plain`;
    - `40%` on a progress bar gives 0.4.
  - `aPercentageIsKeptBetweenNoneAndAll`: `140%` gives 1, and `-5%` gives 0.
  - `aLookWordLeavesAKindWithoutThePropertyAlone` (clause d): `off` on a text, `40%` on a button and `bordered` on a toggle each leave the node equal to what it was.
  - `theWordsComeFromTheCatalogue`: `LookWords.propertyWordTable.count == 18`, and `LookWords.percentKeys == [.value]`.
  - `aNodesPropertiesAreWrittenAsLookWords`:
    - a toggle off gives `["off"]`, and on gives `["on"]`;
    - a button with no look gives `[]`, filled gives `[]`, and bordered gives `["bordered"]`;
    - a progress bar with none gives `["50%"]`, 0.254 gives `["25%"]`, and `.nan` gives `["0%"]`;
    - a shape off gives `["off"]`, and a text gives `[]`.
  - `voiceSaysAChangedPropertyAsBefore`: `VoiceToolbox.words(for: [.look(.property(.buttonLook)), .look(.hasShadow), .look(.property(.isOn)), .look(.alignment), .look(.property(.value))])` equals `["text alignment", "on or off setting", "value", "button style", "shadow"]`.

- [ ] **Step 2: Run them.** Run `PropertyLookWordsTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement `Look`, the tables, `words(for:)`, `set(_:to:)` and voice's words.** `Look.apply(to:)` sets each of `properties` through `node.set(_:to:)`. Every other field applies as today.

- [ ] **Step 4: Run them.** Run `PropertyLookWordsTests`, `OutlineTests`, `LookWordsEverywhereTests`, `LookWordTests`, `VoiceToolsTests`, `VoiceAgentTests`, `NewVoiceToolsTests` and `ParsersTakeTokensTests`, then the full unit suite. Expected: PASS. `OutlineTests.lookWordsReadTodaysVocabulary` is unchanged (call 14).

- [ ] **Step 5: Commit.** Message: `Look words read each property's words from the catalogue and set a property only on a kind that has it; voice names a changed property by its spoken name, in the same order as before`

---

### Task 6: The outline and the canvas picture on properties

**Files:**
- Modify: `Layer/Tree/Outline.swift:177-210` (`leaf`: the words go to the kind's words key)
- Modify: `Layer/Voice/CanvasPicture+Capture.swift:37-40` (the text), `:116-128` (the look)
- Modify: `Layer/Tree/LayerNode+Properties.swift` (`writtenWords`)
- Re-record (clause c): `LayerTests/Goldens/CanvasPicture-kinds.txt`
- Test: `LayerTests/PropertyOutlineTests.swift`

**Interfaces:**
- Consumes: `ComponentSpec.wordsKey`, `PropertySpec.placeholder` (Task 2); `Content.subscript` (Task 3); `LookWords.words(for:)` (Task 5); `LayerNode.hasFill` (`Layer/Model/LayerNode+Look.swift`).
- Produces:
  ```swift
  extension LayerNode {
      /// The words its words key holds, as the outline and the picture write them; "" when none.
      var writtenWords: String { get }
  }
  ```
- The outline's leaf after this task:
  - Its words go to `kind.spec.wordsKey`. Words not given fill that property's placeholder, or "" for a kind whose words key isn't its own property.
  - Its looks apply through `Look` (Task 5).
  - It keeps every other behaviour: sizing, `source`, and `Look.withoutNumbers` when it doesn't read numbers.
- The picture after this task:
  - The text is `writtenWords`, trimmed of spaces and newlines.
  - The look is `colour <name>` when `node.hasFill`, then the text colour, size and weight as today, then `LookWords.words(for: node)`.
  - `isFilled` and the two kind lists are gone.
- Seam: plan 4 writes a list as words separated by ` / `, and an item as a title with its symbol in brackets. Plan 5 writes a placed block as its block.

- [ ] **Step 1: Write the failing tests** in `PropertyOutlineTests` (`@Suite struct PropertyOutlineTests`, `@MainActor`):
  - `whatThePictureWritesTheOutlineReadsBack`:
    - Capture the picture of the showcase as Task 1's golden test does. For each showcase leaf whose kind has written names, take its element (the sticky note's is among `loose`): kind word, text and look.
    - Read the line `row: <kind>: <text> [<look, …>]` with `Outline.parse(_:isComplete: true)`. The text has its newlines as spaces, as the picture's line writes it. Leave out `: <text>` when the text is empty, and the brackets when the look is.
    - It is read as a one-line row, where the one-primary-action rule leaves a button's look alone.
    - The leaf read has the same kind. For every property of the kind not written `.notWritten`, it holds the same value as the showcase leaf; the body's text is "Two lines of words".
    - The toggle's text is "Wi-Fi".
  - `anOutlineLinesWordsFillTheKindsWordsProperty`:
    - `symbol: bolt` gives symbol "bolt" and text "";
    - `symbol` gives symbol "star";
    - `button` gives text "Continue";
    - `image: Skyline` gives text "Skyline", as today.
  - `aValueThatIsntANumberIsToldAsNoProgress`: a progress bar whose `content.value` is `.nan` has `0%` in its picture's look, and nothing traps.
  - `thePictureTellsAFillWhereTheKindShowsOne` (call 8): a shape's look holds `colour green` and `off`, and an avatar's holds no `colour`.

- [ ] **Step 2: Run them.** Run `PropertyOutlineTests`. Expected: FAIL (`writtenWords` doesn't exist).

- [ ] **Step 3: Implement the leaf, `writtenWords` and the picture.**

- [ ] **Step 4: Re-record the picture's golden.** Run `PropertyGoldenTests` with `TEST_RUNNER_LAYER_RECORD_PROPERTIES`, and copy only `CanvasPicture-kinds.txt`. Check with `git diff` that exactly two lines changed:
  - the shape's line gains `colour green` and `off`;
  - the avatar's line loses `colour accent`.

  Record the diff in the ledger under clause (c).

- [ ] **Step 5: Run them.** Run `PropertyOutlineTests`, `PropertyGoldenTests`, `OutlineTests`, `CanvasPictureTests`, `VoiceAgentTests`, `PencilVoiceTests`, `BuildScreenTests`, `UnfixedIssuesTests` and `ScreenStreamParsingTests`, then the full unit suite. Expected: PASS.

- [ ] **Step 6: Commit.** Message: `The outline puts a line's words in the kind's words property, and the canvas picture tells each node's words and property looks from the same tables, with a fill colour where the kind shows one: shapes now say their colour and whether they are filled, avatars no longer a colour they don't show`

---

### Task 7: The Format panel and Get Design Layout on properties, and three traits retired

**Files:**
- Create: `Layer/Chrome/PropertyControls.swift`
- Modify: `Layer/Chrome/StylePanel.swift:71-81` (`hasOnState`, `hasValue` and `hasButtonLooks` go), `:191-210` (the three controls become `PropertyControls`)
- Modify: `Layer/Intents/DesignLayoutWriter.swift:184, 188, 201-203` (`on`, `progress`, `buttonStyle` and `shape` written for a kind with `.isOn`, `.value`, `.buttonLook` and `.shape`, as now)
- Modify: `Layer/Components/ComponentSpec.swift:70-97` (`Traits.onState`, `.value` and `.buttonLooks`, and `onName`, are removed), `Layer/Components/Catalogue.swift` (the traits lists, the `onName`s)
- Modify (clause a): `LayerTests/ComponentCatalogueTests.swift:82` (`hasOnState: \(kind.spec.property(.isOn) != nil)`)
- Modify: `LayerUITests/SketchFlowUITests.swift` (one new test)
- Test: `LayerTests/PropertyControlTests.swift`

**Interfaces:**
- Consumes: `PropertySpec`, `ComponentSpec.property(_:)` (Task 2); `Content.value(of:)` (Task 3); `LayerNode.set(_:to:)` (Task 5).
- Produces:
  ```swift
  /// One property's control in the Format panel.
  enum PropertyControl: Equatable {
      case toggle(label: String)
      case percentSlider(label: String)
      case segmented(label: String, options: [String])   // each choice word capitalised: "Filled"
      /// A fraction from the panel's slider, to the nearest hundredth, as today.
      static func panelFraction(_ value: Double) -> Double
  }
  extension PropertySpec {
      /// Its control in the panel's property section; nil for text (its own section) and for symbol, shape and
      /// image (none yet, call 10).
      var formatControl: PropertyControl? { get }
  }
  /// The property section's controls for `node`, in its kind's order, where the three controls were. Each sets
  /// through `LayerNode.set(_:to:)`, inside the panel's own `change`.
  struct PropertyControls: View
  ```
- Seam:
  - Plan 4 adds controls for its types: an editable list, a stepper with a number field, a menu of a list's words. It also adds the symbol search.
  - Plan 5 shows a block container's live properties, and plan 3 the "Pin to bottom" switch, in this section.

- [ ] **Step 1: Write the failing tests** in `PropertyControlTests` (`@Suite struct PropertyControlTests`):
  - `theFormatPanelOffersTodaysControls`: `kind.spec.properties.compactMap(\.formatControl)` is:
    - `[.toggle(label: "On")]` for toggle, `"Checked"` for checkbox, `"Selected"` for radio, `"Filled"` for shape;
    - `[.percentSlider(label: "Progress")]` for progress;
    - `[.segmented(label: "Button style", options: ["Filled", "Bordered", "Plain"])]` for button;
    - `[]` for every other kind.
  - `aProgressSetFromThePanelIsToTheNearestHundredth`: `PropertyControl.panelFraction(0.456) == 0.46`.
  - `aSettingIsSetThroughItsProperty`:
    - on a checkbox, `set(.isOn, to: .bool(false))` makes it off;
    - on a button, `set(.buttonLook, to: .text("bordered"))` makes it bordered;
    - on a text, `set(.isOn, to: .bool(false))` returns false and changes nothing.
  - `getDesignLayoutAsksTheCatalogue`: `DesignLayoutWriter`'s entry for a shape has `on` and `shape`, a button `buttonStyle`, a progress bar `progress` 0.5, and a text none of them. This checks the same keys `ComponentKinds.txt` prints, from the properties.

- [ ] **Step 2: Write the failing UI test** `testAButtonsStyleIsSetFromTheFormatPanel` in `SketchFlowUITests`:
  - `addAButtonAndOpenTheFormatPanel()`, then tap `app.buttons["Bordered"]`;
  - open Code, and expect a static text containing `strokeBorder(`;
  - tap `app.buttons["Plain"]`, and expect that text gone.

- [ ] **Step 3: Run them.** Run `PropertyControlTests`. Expected: FAIL to build.

- [ ] **Step 4: Implement `PropertyControls`, the panel, the writer and the removals.** The panel's toggle, row and picker keep their labels, places and accessibility as now. Then `grep -rn "onState\|buttonLooks\|onName\|traits.contains(.value)" Layer LayerTests` finds nothing.

- [ ] **Step 5: Run them.** Run `PropertyControlTests`, `ComponentCatalogueTests`, `DesignLayoutTreeTests`, `FormatPanelLayoutTests` and `FormatPanelEditTests`, then the full unit suite. Then run these UI tests:
  - `SketchFlowUITests/testAButtonsStyleIsSetFromTheFormatPanel`;
  - `testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel`;
  - `testAGroupHasAFormatPanelOfItsOwn`;
  - `testATypedFormatNumberIsAppliedWhenTheCanvasIsTapped`.

  Expected: PASS, with `ComponentKinds.txt` and `DesignLayout-*.json` unchanged.

- [ ] **Step 6: Commit.** Message: `The Format panel builds its on/off, progress and button style controls from the node's properties, Get Design Layout asks the catalogue which a kind has, and the onState, value and buttonLooks traits are gone`

---

### Task 8: The A2UI mapping

**Files:**
- Create: `Layer/Components/A2UIMapping.swift`
- Modify: `Layer/Components/ComponentSpec.swift` (`a2ui`), `Layer/Components/Catalogue.swift` (each leaf's mapping, `kind(forA2UIComponent:variant:)`)
- Modify: `Layer/A2UI/A2UIExporter.swift:124-127` (the label child), `:137-182` (every leaf from its mapping), `:250-260` (`content(of:)` becomes `propertiesObject`)
- Modify: `Layer/A2UI/A2UIImporter.swift:852-919` (`leaf`), `:1093-1115` (the button's variant), `:1310` and `:1411-1431` (`ContentFields` goes)
- Modify: `Layer/Tree/LayerNode+PropertyCoding.swift` (`propertiesObject`, and the metadata's reading)
- Test: `LayerTests/A2UIMappingTests.swift`

**Interfaces:**
- Consumes: properties and `Content(properties:types:)` (Tasks 2, 3); `Layer/Document/JSONValue.swift`'s `JSONValue`.
- Produces:
  ```swift
  /// The A2UI component a kind is written as, and where each of its properties goes in it.
  struct A2UIMapping: Sendable {
      var component: String
      var variant: String? = nil
      var fields: [Field] = []
      struct Field: Sendable { var name: String; var source: Source; var form: Form = .plain(absent: nil) }
      enum Source: Sendable {
          case property(PropertyKey)
          case name               // the node's name; an empty one counts as none
          case fixed(JSONValue)   // the same for every node
      }
      enum Form: Sendable {
          case plain(absent: JSONValue?)    // as held; `absent` written for none (nil: the field is left out)
          case prefixed(String)             // text after a prefix; none is the prefix alone
          case fraction                     // kept to 0...1; none, or one that isn't finite, is 0
          /// A choice in the component's words. `words` maps ours to theirs and `absent` is written for none.
          /// Reading, a word not in `words` is `otherwise`.
          case words([String: String], absent: String, otherwise: String)
          case textChild                    // a Text child `<id>_label`, as the Basic Button holds its words
      }
  }
  // ComponentSpec
  var a2ui: A2UIMapping? = nil     // nil for group, card and drawing
  // Catalogue
  /// The first kind written as `component` with `variant`. A variant no kind names reads as the kind with none.
  static func kind(forA2UIComponent component: String, variant: String?) -> ElementKind?
  extension LayerNode.Content {
      /// What `encodeProperties(to:)` writes, as A2UI's `@metadata.extensions.layer.content`; a number that isn't
      /// finite is left out.
      var propertiesObject: [String: Any] { get }
  }
  ```
- Each leaf's mapping, exactly what the exporter writes today:

  | Kinds | component | variant | fields |
  |---|---|---|---|
  | title | Text | | `text`: `.property(.text)`, `.prefixed("# ")` |
  | body, text, stickyNote | Text | | `text`: `.property(.text)`, `.plain(absent: "")` |
  | button | Button | | `child`: `.property(.text)`, `.textChild`; `variant`: `.property(.buttonLook)`, `.words(["filled": "primary", "bordered": "default", "plain": "borderless"], absent: "primary", otherwise: "bordered")`; `action`: `.fixed({"event": {"name": "layer.none"}})` |
  | textField | TextField | | `label`: `.property(.text)`, `.plain(absent: "")`; `value`: `.fixed("")` |
  | checkbox | CheckBox | | `label`: `.name`, `.plain(absent: "")`; `value`: `.property(.isOn)`, `.plain(absent: true)` |
  | toggle, radio | LayerToggle, LayerRadio | | as checkbox |
  | progress | LayerProgress | | `value`: `.property(.value)`, `.fraction` |
  | symbol | LayerSymbol | | `name`: `.property(.symbol)`, `.plain(absent: "square.dashed")` |
  | shape | LayerShape | | `shape`: `.property(.shape)`, `.plain(absent: "rectangle")`; `filled`: `.property(.isOn)`, `.plain(absent: true)` |
  | image | Image | | `url`: `.fixed("")`; `description`: `.name`, `.plain(absent: nil)` |
  | avatar | Image | avatar | as image |
  | divider | Divider | | none |

- The importer after this task (call 12):
  - A component in `LayerCatalog.componentNames` whose kind has a mapping (the five leaves) is read by the mapping alone. Each field goes through the importer's binding-aware reader for its type: `string`, `bool` or `number`. A `.name` field goes to `node.name` when it isn't empty.
  - `Image` takes its kind from `kind(forA2UIComponent:variant:)`, except the `icon` variant, which stays a symbol.
  - `Button`'s look reads the mapping's words, with `otherwise` for a word not in them.
  - Every other reading is today's.
  - Layer's look reads `content` with `Content(properties:)`. A key that can't be read drops the whole content with today's report.
- Seam: plan 4 maps its six kinds: Basic `Slider`, `ChoicePicker` and `Row`, and Layer's `LayerStepper` and `LayerTabBar` with schemas made from their properties. Plan 5 adds `block` and its properties to a container's metadata.

- [ ] **Step 1: Write the failing tests** in `A2UIMappingTests` (`@Suite struct A2UIMappingTests`):
  - `everyLeafKindIsMappedInLayersCatalogue`:
    - every kind but drawing, group and card has a mapping;
    - a component that starts with `Layer` is in `LayerCatalog.componentNames`, and any other is a Basic Catalog 1.0 component (`BasicCatalog.makeCatalog(version: .v10).components`);
    - every `.property(key)` source is one of its kind's properties.
  - `theButtonsActionIsTheImportersOwn`: the button's fixed `action` names `A2UIImporter.layerActionName`.
  - `everyMappedPropertyComesBackFromItsComponent`:
    - Export `PropertyShowcase.root()`, then remove `content` from each component's `@metadata.extensions.layer` and keep its `kind`.
    - Import with `importJSON(_:)` (trusted).
    - Every leaf has its kind, and every property its mapping carries equals the showcase leaf's. The body's text keeps its newline.
  - `layersOwnComponentsAreReadByTheirMappingAlone`: with `trustsLayerLook: false`, `LayerToggle {label "Wi-Fi", value false}`, `LayerRadio {value true}`, `LayerProgress {value 0.25}`, `LayerSymbol {name "bolt"}` and `LayerShape {shape "star", filled false}` give a toggle named "Wi-Fi" that is off, a radio that is on, 0.25, "bolt", and a star that is off.
  - `aLayerComponentWithMissingOrWrongFieldsReadsAsBefore`, each with `trustsLayerLook: false`:
    - `LayerShape {shape "blob"}` gives a shape with `shape == nil`;
    - `LayerToggle {label "A"}` without a value gives `isOn` true;
    - `LayerProgress {value "lots"}` gives `value == nil`;
    - `Image {url "", variant "hero"}` gives an image;
    - each of the four is reported `.invalidComponent` by the catalogue's validation, as today, and nothing crashes.
  - `layersLookHoldsWhatTheFileHolds`: for each showcase leaf, `content.propertiesObject` equals the node's file JSON reduced to the keys of `Catalogue.propertyTypes`.

- [ ] **Step 2: Run them.** Run `A2UIMappingTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the mapping, the exporter and the importer.** The exporter's switch keeps only the containers; a leaf with no mapping is still written as a `Divider`, which keeps the switch total for drawings. The `if node.kind == .button` label is now any mapping's `.textChild`.

- [ ] **Step 4: Run them.** Run `A2UIMappingTests`, `PropertyGoldenTests`, `A2UIExportTests`, `A2UIImportTests`, `HostedModelTests` and `BuildScreenTests`, then the full unit suite. Then run the UI test classes `A2UIImportUITests` and `ShareA2UIUITests`. Expected: PASS, with `A2UI-kinds.jsonl` byte for byte.

- [ ] **Step 5: Commit.** Message: `Each kind's A2UI component and fields come from its catalogue mapping: the exporter writes every leaf from it, the importer reads Layer's own components by it alone, and Layer's look carries a node's properties as the file does`

---

### Task 9: Measured, checked and finished

**Files:**
- Modify: `docs/benchmarks/component-catalogue.md` (the "After plan 1" column), `.superpowers/sdd/component-catalogue/progress.md`

**Interfaces:**
- Consumes: everything above.
- Produces nothing new. For plans 2 to 6, the names to build on are those of Tasks 2 to 8's Interfaces blocks and their seams.

- [ ] **Step 1: Measure.**
  - Make a detached worktree of Task 1's commit in a temporary folder, with its own DerivedData (`Layer-catalogue-baseline`).
  - On a quiet machine, run `PropertyStoreBenchmarkTests` and `StoreChangeBenchmarkTests` three times each in each worktree, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`.
  - Fill the "After plan 1" column with the medians and the same-hour baseline beside them.
  - Expected:
    - every change's p95 is under 16 ms;
    - equality, reading every text, opening, saving, the large-design drag frame and opening a large design each have a median p50 within the bar.

    A row over its bar is found and fixed before the plan ends, or written in the doc and the ledger with its cause, for the controller to rule on.

- [ ] **Step 2: Check what other targets compile.**
  - `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check` pass.
  - `LAYER_SIMULATOR="Layer iPad Pro 11 (catalogue)" LAYER_DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" scripts/check-generated-swiftui.sh` prints `N files typecheck` and exits 0.

- [ ] **Step 3: Check that the per-kind decisions are gone.** Each finds nothing:
  - `grep -n "isFilled\|\[.toggle, .checkbox, .radio\]\|kind == .progress\|kind == .button, let style" Layer/Voice/CanvasPicture+Capture.swift`;
  - `grep -rn "ContentFields\|case \"LayerToggle\"\|case \"LayerProgress\"\|case \"LayerSymbol\"\|case \"LayerShape\"" Layer/A2UI`;
  - `grep -rn "onState\|buttonLooks\|onName" Layer`;
  - `grep -n "isText\|isControl" Layer/Tree/TreeValidator.swift`;
  - `grep -n "kind == .symbol" Layer/Tree/Outline.swift`.

- [ ] **Step 4: Run everything once more.** Run the full unit suite, then the UI tests Tasks 7 and 8 named. Expected: TEST SUCCEEDED. Every golden in the Global Constraints is byte for byte: `git diff 01a3027 -- LayerTests/Goldens` shows only Task 1's new files and Task 6's two lines.

- [ ] **Step 5: Write the ledger.**
  - Log the plan's end with the commit.
  - Copy calls 3, 4, 8 and 13 and the fallout changes, each with its clause, under Rulings.
  - Note what plan 2 inherits: the seams in Tasks 2, 3, 5, 6, 7 and 8; `Catalogue.swift` still holding every entry; `PropertySpec`'s factories ready to move into each kind's file.

- [ ] **Step 6: Commit and clean up.** `git add` the benchmark doc and the ledger. Message: `Plan 1 of the component catalogue measured and finished: the property store costs what the fields did, every golden is as it was, and the per-kind decisions it replaced are gone`. Remove the baseline worktree and its DerivedData.
