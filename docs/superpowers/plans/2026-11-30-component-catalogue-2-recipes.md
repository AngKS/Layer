# Component catalogue, plan 2 of 6: recipes. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each kind describes itself once, in its own file, as a SwiftUI recipe held as data, with its natural size, its Library entry and who is told about it. The canvas draws the recipe and the code export prints it. Siri's and voice's fixed literals are held to the catalogue by tests. Nothing a person sees changes, and every golden stays as it is.

**Architecture:**
- Each kind's entry moves into `Layer/Components/Kinds/<Kind>.swift`. `ComponentSpec` gains `recipe`, `natural` and three sizing fields, `library`, `exposure`, `siriName` and `purposeNames`.
- `Recipe` is plain data in `Layer/Components/`: a root step, which is a view type and its modifiers. Each value is bound to a property, the node's style, its name or a literal. What differs today between the three code writers is data too: a frame form for each writer, and a condition on each modifier.
- One reader, `RecipeReading` (`Layer/Model/`), gives both interpreters a node's values. The canvas (`RecipeView`, `Layer/Canvas/`) draws each view type as today's stand-in. The printer (`RecipePrinter`, `Layer/Code/`) writes each view type as today's code. The three writers keep their placement and ask the printer for the body.
- `NaturalSize`, the layout engine's word inset, the Library's Components tab and voice's refusal read the entries.
- Siri's enums and descriptions, and the on-device `@Guide`, stay literals. Tests hold them to the catalogue by reading what Siri and the model read.
- Task 1 pins today's canvas pixels, code for every writer, natural sizes and the Library before anything moves.

**Tech Stack:** Swift 6 (strict concurrency), SwiftUI (`RecipeView` only), App Intents, Foundation Models (`@Generable`), Swift Testing, XCUITest, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-11-30-component-catalogue-design.md`. Read Intent, Where things stand, Goals 1, 2 and 7, the Anti-goals, the Constraints, §1, §3, §4 (natural sizes; the image's `aspect` is plan 3's), §11 (the Library only), §12, Verification 1, 3, 4 and 7, My calls 1, 4 and 5, and "How the work is split" item 2. Then read plan 1, `docs/superpowers/plans/2026-11-30-component-catalogue-1-properties.md`: its calls, its Global Constraints and every Interfaces block. This plan uses its names as they are.

**Starts when:** plan 1 is finished (its Task 9 commit), on `feature/component-catalogue`. Plan 4 starts from this plan's end.

## Calls made in this plan

"Ruling" marks a call where this plan does something the spec says otherwise, or doesn't say. Each is copied into the ledger's Rulings for the final report.

1. **Today's output is pinned before anything moves** (Task 1).
   - The canvas: every kind in about fifty variants, drawn with `ElementView` and kept as PNGs, compared pixel for pixel.
   - The code: every variant through each of the three writers in six places, kept as one text golden.
   - Natural sizes for every kind, and the Library's Components tab as literal tables.
   - They are recorded from plan 1's end and never re-recorded in this plan. If the simulator's runtime changes and only a PNG differs, every PNG is recorded again from Task 1's commit in a detached worktree, never from later code, and the ledger says so.
2. **View types follow today's drawings.** The 16 kinds use `text`, `note`, `image`, `button`, `textField`, `toggle`, `divider`, `progress`, `checkbox`, `radio` and `shape`. Drawing, group and card use `ink`, `empty` and `panel`, which the printer writes as nothing. `note` (a sticky note's paper) and the last three are beyond §3's list, which the spec leaves to the builder.
   - Why: the canvas's drawing of each view type is today's `ElementView` case, moved, and the printer's is today's shared body, moved. That is how pixels and bytes stay the same.
3. **Ruling: what no kind uses yet waits for the first kind that does.** Plan 2 defines the view types, modifiers and bindings the 16 kinds use.
   - Picker, Slider, Stepper, Label, LabeledContent, HStack, VStack, Spacer and TabBar come with plan 4's kinds. So do the modifiers `pickerStyle`, `buttonStyle` and `lineLimit`, and the reading of list properties.
   - `aspectRatio` comes with plan 3's image `aspect`.
   - The `.token` binding of §3 waits for the first recipe that binds a token: the design system project.
   - Why: as plan 1's call 3. Both interpreters switch exhaustively, so a new case makes the compiler list each place it must be handled.
4. **What differs between the writers is data, not a kind switch.**
   - `Recipe.Frame` says how the inferred and the positioned writer frame the leaf. The laid-out writer's frames come from `sizingFrames`, as now.
   - A modifier carries a `Recipe.Condition`: `notLeading`, `hasOwn(style)`, `differsFromKind(style)`, `only(targets)`, `all`, `any`. So the body's alignment, written always by two writers and only when not leading by the third, needs no switch on the kind.
5. **In this plan the canvas reads view types, not modifiers.** `RecipeView` draws each view type from its arguments and the node's resolved look, exactly as `ElementView` does today. Modifiers are what the code writes around a view. Plan 4 decides which modifiers the canvas honours, when its recipes made of parts need them. The agreement test (call 8) keeps the two honest.
6. **Finish and turn stay around the recipe.** Border, shadow, opacity and rotation are written by `finish` and `turn` and drawn by `ElementView`'s wrapper, for every leaf, as today. `finish` gives a button with no radius of its own a `Capsule()` outline; it asks whether the recipe's root is a button, not whether the kind is.
7. **One reader for both interpreters.** `RecipeReading` reads a node's values the way today's helpers do: `resolvedValue`, `resolvedButtonLook`, `content.shape ?? .rectangle` and so on. It lives in `Layer/Model/`, because it needs `LayerNode+Look.swift`, which the macOS harnesses don't compile. `Recipe` stays in `Layer/Components/`.
8. **The agreement test is black-box** (spec §3). Every property of a kind, its name, and each style the Format panel offers it are changed one at a time. The change must show on the canvas exactly when it shows in the code. Today's exceptions are listed in the test, each with its reason:
   - drawn, not written: a text field's font size, weight and text colour; a checkbox's corner radius; an image's or avatar's picture;
   - written, not drawn: a toggle's name, and an image's or avatar's name (its asset).
   - Why: it checks what a person sees, whatever the recipe's insides. A difference not in the table fails, and the table can't go stale, because each listed side must still change alone.
9. **Ruling: the sticky note's natural size stays fixed.** §4 lists the sticky note under `.measuredText`, but its natural size is 150 × 150 today and §4 moves the numbers unchanged. It is `.fixed(150 × 150)`, with a words inset of 12 for the layout engine's word check.
10. **`NaturalSizing` carries what today's numbers need.** `.labelPlus(padding:minimumWidth:height:)` measures the label at the kind's own font, as the button's is today. `.widthOffered(ideal:height:)` has the width taken when none is offered. `.asDrawn` is a drawing's own size. `designTextSize` replaces the title, body and text switches on the design's text sizes (`NaturalSize.swift:18-30`, `:36-44`).
11. **The Library's order is a section and a position.** `LibraryEntry` has an ordered `LibrarySection` and a `position` within it, and its variants keep today's ids. A variant's words and look are `PropertyValue`s set through plan 1's `LayerNode.set(_:to:)`. The wireframe templates (`AssetLibrary.swift:134-137`) stay as they are: they are screens, not kinds.
12. **`Exposure` names five audiences** and is set to today's lists: the 13 screen kinds are told everywhere; sticky note, shape and drawing only to Siri; group and card to no one. This plan reads `.siri`, `.hostedVoice` and `.onDeviceVoice`. It sets `.screenPrompt` and `.compactScreenPrompt` and tests them against today's `ScreenPrompt.kindNames`; plan 6 reads them.
13. **`siriName`** is what Shortcuts calls a kind when it isn't the catalogue's name. Only the body has one, "Body Text".
14. **The literal tests read what Siri and the model read**: the app's App Intents metadata (`Metadata.appintents/extract.actionsdata` in the app bundle) and the `@Generable` arguments' JSON schema. `ButtonLookOption` joins them: its cases must be the button look's words. Plan 1's call 13 (look words in the descriptions) is done here.
15. **Ruling: voice's refusal lists the kinds in the catalogue's order.** It is built from the kinds told to hosted voice, so "I can't add …" now says "title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio and progress". The words are today's; their order changes. Voice says this aloud, which "nothing visible changes" didn't foresee.
16. **A text field's purpose names move into its entry.** `purposeNames` (`search field`, `email field`, `password field`) replaces voice's `node.kind == .textField` (`VoiceToolbox+Elements.swift:375`).
17. **Kind files are `Layer/Components/Kinds/<Kind>.swift`**, named by the kind in UpperCamel (`TextField.swift`, `StickyNote.swift`). No other file in the app or the harnesses has these names. Both harnesses copy every `.swift` file under `Layer/Components/`, found with `find`, so plan 5's `Blocks/` needs no change.
18. **Layout reads `node.kind.spec.natural`, then measures.** If a layout row misses its bar, the fix is a per-field switch, `ElementKind.natural`, beside `spec` in `Catalogue.swift`, so a measure doesn't copy the whole entry.
19. **`ElementKindChoice` keeps its `.text` fallback** for kinds Siri isn't told about (group, card). The test makes it unreachable for every kind Siri is told about.

## Global Constraints

- **Platform:** iPadOS 27, Swift 6 strict concurrency, Swift Testing for unit tests (`@Suite`, `@Test`, `#expect`, `#require`). Regenerate the project with `xcodegen generate` after adding files, and commit `Layer.xcodeproj/project.pbxproj` with the task.
- **macOS builds:** `Layer/Tree/` and `Layer/Components/` build on macOS too, so there is no UIKit and no SwiftUI in them. `Recipe`, `NaturalSizing`, `LibraryEntry` and `Exposure` are plain data. From Task 2 both harnesses compile every file under `Layer/Components/`.
- **Type names:** `Recipe` (its parts nested: `Recipe.Step`, `.ViewType`, `.Modifier`, `.Value`, `.Condition`, `.Target`, `.Frame` …), `RecipeReading`, `RecipeView`, `RecipePrinter`, `NaturalSizing`, `DesignTextSize`, `LibraryEntry`, `LibraryVariant`, `LibrarySection` and `Exposure` are top level. None clashes with SwiftUI, App Intents or a type in the app.
- **Every `xcodebuild` command** (in this plan, in scripts and in docs) passes `-skipPackagePluginValidation`.
- **The file** stays version 4, and a version 4 design is written as the same bytes (plan 1's `encoded-*.json` goldens).
- **Goldens stay byte for byte, through every task:**
  - `LayerTests/Goldens/ComponentKinds.txt`, `Code/*.swift.txt` (`sketch-structure.swift.txt` frozen), `DesignLayout-*.json`, `SketchReadings.txt`;
  - plan 1's `Encoded/encoded-*.json`, `A2UI-kinds.jsonl` and `CanvasPicture-kinds.txt`;
  - Task 1's `Canvas/canvas-*.png` (each channel equal), `Code-kinds.txt` and `NaturalSizes.txt`, re-recorded only as call 1 allows.
- **The canvas:**
  - `NodeViewTests`' pixel tests pass unchanged.
  - The build counters (`CanvasWork.builtNodeView`, asserted in `NodeViewTests.swift:335-376` and `CanvasNeverLowersTests.swift:294-297`) stay as the tests pin them.
  - `NodeView`, `ScreenView` and `CanvasNodeView` stay `Equatable` with their `==` as they are; `NodeView.swift` doesn't change.
  - A node's recipe is read in `ElementView.body`, when its view is built, never per frame.
- **Code export:** every kind still typechecks (`GeneratedCodeExportTests` and `scripts/check-generated-swiftui.sh`).
- **Budgets and measuring (Tasks 1, 3 and 10):**
  - A simple layout update's p95 stays under 16 ms (`StoreChangeBudgetTests`).
  - The large design's drag frame (`BENCH large drag`, 0.588 / 0.598 ms in `docs/benchmarks/semantic-tree.md`), its changes and opening, writing its code, and drawing every kind show no measurable regression. That means each median p50 is within 5% of the baseline's, or within the baseline's own run-to-run spread if that is wider, measured in the same hour.
  - Timed runs happen only while no other `xcodebuild` runs and the 1-minute load is under 20. Record the loads in the ledger.
- **No prompt, `@Guide` or intent text changes** in this plan, so the compact screen prompt and the on-device voice profile keep their sizes.
- **Nothing visible changes,** except call 15's word order.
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
  - A run that executes 0 tests counts as a failure.
- **The test-fallout policy.** A test written before this plan may be changed only if it:
  - (a) calls an API this plan replaces, and only the call changes. The APIs are `AssetLibrary.Component`'s `text`, `buttonLook` and `isOn` (to `properties`), and the private helpers of `SwiftUICodeGenerator+Leaves.swift` that move into `RecipePrinter`;
  - (b) pins voice's refusal word for word (call 15).

  Each change is listed in its task, or recorded in the ledger with its clause. Every other failure is a bug to fix, not a test to change.
- **The ledger** is `.superpowers/sdd/component-catalogue/progress.md`, as in plan 1. Each task adds a line to its Log, and every ruling above goes under Rulings.
- **Commits:** plain sentences in the repo's style, no prefixes. `git add` the task's files by name.

## Review Focus

1. **Odd values on any kind.** A progress value of NaN or none, values a kind doesn't show (a text with `isOn` and `value`), a symbol name SF Symbols doesn't have, empty words. Each is drawn and written exactly as before, and nothing traps. Owned by Task 1's variants `progress-nan`, `progress-none`, `text-stray`, `symbol-unknown` and `text-empty`, which Tasks 7 and 8 must keep passing.
2. **A design with its own tokens.** Other text sizes and another card fill and radius are measured, drawn and written as before; a title drawn at 34 is still written `.largeTitle.bold()`. Owned by Task 1's variants `title-large`, `body-small-tokens` and `card-tokens`, and Task 3's `aKindTakesTheDesignsTextSize`.
3. **Finish and turn around the new body.** The outline's shape (a circle for a round avatar, a capsule for a button with no radius of its own), shadow, opacity and rotation keep their place and order. Owned by Task 1's variants `button-finished`, `avatar-circle` and `text-turned`, and Task 7's `aButtonWithNoRadiusOfItsOwnIsOutlinedAsACapsule`.
4. **A frame of no size, or a sliver.** At 0 × 0, 1 × 300 and 300 × 1 every kind draws and is written without trapping. Owned by Task 7's `everyKindIsWrittenAtAnySize` and Task 8's `everyKindDrawsAtAnySizeWithoutTrapping`.
5. **A Library id from an older drag, or one no kind has.** `component:label` still makes a text reading "Label"; `component:symbol` and `component:nothing` make nothing, as today. Owned by Task 4's `aComponentIDIsReadAsBefore`.

## File Structure

New files:
- `Layer/Components/Kinds/<Kind>.swift`, 18 of them: each kind's entry as `extension Catalogue { static let <kind> = ComponentSpec(…) }` (Task 2).
- `Layer/Components/NaturalSizing.swift`: `NaturalSizing`, `DesignTextSize` (Task 3).
- `Layer/Components/LibraryEntry.swift`: `LibraryEntry`, `LibraryVariant`, `LibrarySection` (Task 4).
- `Layer/Components/Exposure.swift`: `Exposure` (Task 5).
- `Layer/Components/Recipe.swift`: `Recipe` and its parts (Task 6).
- `Layer/Model/RecipeReading.swift`: a node's values for a recipe (Task 6).
- `Layer/Code/RecipePrinter.swift`: each view type and modifier as SwiftUI source (Task 7).
- `Layer/Canvas/RecipeView.swift`: each view type drawn as Layer's stand-in (Task 8).
- Test support: `LayerTests/Support/RecipeShowcase.swift` (Task 1), `LayerTests/Support/IntentMetadata.swift` (Task 5).
- Tests, one suite each: `RecipeGoldenTests`, `RecipeBenchmarkTests`, `NaturalSizingTests`, `LibraryEntryTests`, `CatalogueLiteralTests`, `RecipeTests`, `RecipePrinterTests`, `RecipeViewTests` and `RecipeAgreementTests`, each in `LayerTests/<Suite>.swift`.
- Goldens: `LayerTests/Goldens/Canvas/canvas-*.png`, `LayerTests/Goldens/Code-kinds.txt`, `LayerTests/Goldens/NaturalSizes.txt`. Resource names are flat in the test bundle, so none may share a name with a fixture.

Changed files are listed in each task. `Catalogue.swift` keeps the exhaustive `spec` switch and the catalogue-wide lookups.

---

### Task 1: Today's canvas, code, natural sizes and Library pinned, and the baseline measured

**Files:**
- Create: `LayerTests/Support/RecipeShowcase.swift`, `LayerTests/RecipeGoldenTests.swift`, `LayerTests/RecipeBenchmarkTests.swift`
- Create (recorded): `LayerTests/Goldens/Canvas/canvas-<variant>.png` for each variant, and `canvas-showcase-screen.png`; `LayerTests/Goldens/Code-kinds.txt`; `LayerTests/Goldens/NaturalSizes.txt`
- Modify: `LayerTests/AssetLibraryTests.swift` (two tests), `docs/benchmarks/component-catalogue.md` (plan 2's rows and columns)

**Interfaces:**
- Consumes: plan 1's `PropertyShowcase` (`id(_:)`, `leaves()`, `design()`); `StoreChangeBenchmarkTests.largeDesign(screens:)` (made `static` by plan 1); the three writers `SwiftUICodeGenerator.inferredLeaf(_:margin:contentWidth:screenWidth:)`, `positionedLeaf(_:)` and `laidOutLeaf(_:frames:)`.
- Produces, for the tests of every later task:
  ```swift
  enum RecipeShowcase {
      struct Variant {
          var name: String             // unique; the PNG is "canvas-<name>.png"
          var node: LayerNode
          var isLaidOut = false
          var tokens = DesignTokens.standard
      }
      static func variants() -> [Variant]   // the table below, in order
      /// An image library holding one 4 × 4 red picture, made with `ImageLibrary.add(ImageImport.prepare(_:)!)`.
      @MainActor static func library() -> (library: ImageLibrary, picture: UUID)
      /// The six places a variant is written, in order.
      static let writerPlaces = ["inferred filling", "inferred centred", "inferred inset", "positioned",
                                 "laid out fitting", "laid out framed"]
      /// The variant's lines from the writer `place` names (below), its rotation the node's.
      static func written(_ variant: Variant, in place: String) -> [String]
      /// The variant drawn by `ElementView(node:isLaidOut:tokens:)`, framed to its size, at scale 2, with `library()`.
      @MainActor static func picture(of variant: Variant) throws -> CGImage
  }
  ```
  - The writer places, each at the variant's own height: `inferred filling` at x 20, 353 wide; `inferred centred` at x 96.5, 200 wide; `inferred inset` at x 40, 200 wide, each with margin 20, content width 353 and screen width 393. `positioned` at the node's frame. `laid out fitting` with frames `[]`, and `laid out framed` with `[".frame(maxWidth: .infinity, minHeight: 44)"]`.
- The variants. The first 16 are `PropertyShowcase.leaves()` as they are, named `title`, `body`, `image`, `button-bordered`, `textField`, `divider`, `symbol`, `text-trailing`, `stickyNote`, `toggle-off`, `avatar`, `checkbox-off`, `radio-off`, `progress`, `shape-star` and `text-stray`. Then, each from the showcase leaf named, changed as said:

  | Name | From | Changed |
  |---|---|---|
  | `title-leading` | title | alignment leading |
  | `title-laid-out` | title | laid out |
  | `title-large` | a new title "Hello", no size of its own | tokens' title size 34 |
  | `body-trailing` | body | alignment trailing |
  | `body-laid-out` | body | laid out |
  | `body-own-15` | body | its own font size 15 |
  | `body-small-tokens` | a new body | tokens' body size 13 |
  | `button-filled` | button-bordered | look filled, no tint of its own |
  | `button-plain` | button-bordered | look plain |
  | `button-radius` | button-bordered | its own corner radius 8, text colour #112233 |
  | `button-finished` | button-filled | border 2 #FF0000, a shadow, opacity 0.5 |
  | `textField-centre` | textField | alignment centre |
  | `symbol-ink` | symbol | no tint of its own |
  | `symbol-unknown` | symbol | symbol "not.a.symbol" |
  | `text-empty` | text-trailing | text "" |
  | `text-laid-out` | text-trailing | alignment leading, laid out |
  | `text-turned` | text-trailing | rotation 15 |
  | `toggle-on`, `checkbox-on`, `radio-on` | the three | on |
  | `progress-none`, `progress-nan` | progress | value nil; value `.nan` |
  | `shape-rectangle`, `shape-rounded`, `shape-ellipse`, `shape-capsule` | shape-star | that shape; filled, outlined, filled, outlined |
  | `image-picture` | image | imageID `library().picture` |
  | `avatar-circle` | avatar | frame 48 × 48, border 1 |
  | `card`, `card-tokens` | a new card, 200 × 100 | none; tokens' card fill #112233 and radius 20 |
  | `group`, `drawing` | a new group; a new drawing, not locked | none |

- [ ] **Step 1: Check the starting point.** Run `xcodegen generate`, then the full unit suite. Expected: TEST SUCCEEDED. Add to the ledger's Log the time and plan 1's last commit.

- [ ] **Step 2: Write `RecipeShowcase`** as the Interfaces block says.

- [ ] **Step 3: Write `RecipeGoldenTests`** (`@MainActor @Suite struct RecipeGoldenTests`). Its header says how to record: run the suite with `TEST_RUNNER_LAYER_RECORD_RECIPES` set to a folder on this Mac, then copy what it writes into `LayerTests/Goldens/` (the PNGs into `Goldens/Canvas/`). When `LAYER_RECORD_RECIPES` is set, each test writes its files and returns.
  - `everyKindIsDrawnAsRecorded`:
    - each variant's `picture(of:)` has the size and every channel of every pixel of `canvas-<name>.png`, both drawn into the same RGBA context to compare;
    - `ScreenView(screen:device:tokens:showsName: false)` of `PropertyShowcase.design()`'s screen, at scale 1, equals `canvas-showcase-screen.png` the same way;
    - a failure names the variant and the first pixel that differs.
  - `everyKindIsWrittenAsRecorded`:
    - the text is a section `## <variant> | <place>` and its lines for each variant and each of `writerPlaces`;
    - then `## screen structure` and `## screen exact`: `SwiftUICodeGenerator.code(for:in:settings:)` of the showcase screen, with `CodeSettings()` and `CodeSettings(layout: .absolute)`;
    - it equals `Code-kinds.txt` line by line, a difference naming its section, as `ComponentCatalogueTests` does.
  - `everyKindsNaturalSizeIsAsRecorded`. One line per kind in `ElementKind.allCases`, from `LayerNode.standard(kind)`:
    - `NaturalSize.of` with width nil, 120 and 400 (`TextMeasure.shared`, standard tokens);
    - `takesTheWidthOffered` and `keepsItsShape`;
    - `fontSize(of:tokens:)` with the standard tokens and with text sizes 34 / 13 / 19, and `isMeasuredDifferently` between the two;
    - whether `LayoutEngine.layOut` of a column 60 wide holding the node, its text "Supercalifragilisticexpialidocious", reports `.textTooWide` for it.

    It equals `NaturalSizes.txt` line by line.

- [ ] **Step 4: Pin the Library** in `AssetLibraryTests`:
  - `theComponentsTabIsAsItWas`:
    - `AssetLibrary.components.map { "\($0.id) | \($0.name) | \($0.section) | \($0.keywords.joined(separator: ", ")) | \($0.kind.rawValue)" }` equals today's 16 rows (`AssetLibrary.swift:98-117`), in order, written out as a literal;
    - `AssetLibrary.matching("", in: .components).map(\.name)` equals the 16 names in that order.
  - `everyComponentIsMadeAsBefore`: for each id, `element(forComponent:)` has today's kind, `content.text`, `content.buttonLook`, `content.isOn`, `style.cornerRadius` and frame size, as a literal table. For example, `button.bordered` is a button reading "Cancel", bordered; `searchField` is a text field reading "Search" with radius 24; `label` is a text reading "Label".

- [ ] **Step 5: Record.** Run `RecipeGoldenTests` with `TEST_RUNNER_LAYER_RECORD_RECIPES="<a folder>"`, copy the files into place, and run `xcodegen generate`. Read them once:
  - there is one PNG per variant, plus the screen's;
  - `canvas-toggle-on.png` shows the knob trailing, and `canvas-group.png` and `canvas-drawing.png` are blank;
  - `Code-kinds.txt` has a section per variant and place, and the sections of drawing, group and card are empty;
  - `NaturalSizes.txt` has 18 lines.

- [ ] **Step 6: Run them.** Run `RecipeGoldenTests` without the variable, and `AssetLibraryTests`. Expected: PASS, 3 tests and the library suite.

- [ ] **Step 7: Write `RecipeBenchmarkTests`.** It has `@Suite("Recipe benchmark", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LAYER_BENCHMARK"] != nil))`.
  - `writingALargeDesignsCode`: `SwiftUICodeGenerator.files(for:settings:)` of `StoreChangeBenchmarkTests.largeDesign(screens: 49)`, with `CodeSettings()`, then with `CodeSettings(layout: .absolute)`. 10 runs each, one untimed first.
  - `drawingEveryKind`: `ImageRenderer` at scale 1 of a `NodeView` of a free group holding the showcase's 15 screen leaves six times over (90 leaves, fresh ids), 3 untimed, then 30 runs.
  - They print `BENCH recipes code`, `BENCH recipes code-exact` and `BENCH recipes draw`, each with `p50=` and `p95=` in ms, as `StoreChangeBenchmarkTests` prints its own.

- [ ] **Step 8: Measure the baseline.** On a quiet machine, run `RecipeBenchmarkTests`, `StoreChangeBenchmarkTests` and `StoreChangeBudgetTests` three times each, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`.
  - In `docs/benchmarks/component-catalogue.md`, add two columns, "Plan 2 baseline (plan 1's end)" and "After plan 2". Add rows for writing the large design's code, its exact code, and drawing every kind.
  - Fill the baseline column with the medians of the three runs, for those rows and for plan 1's `StoreChangeBenchmarkTests` rows. Note the loads.
  - Expected: every change's p95 under 16 ms, and the drag frame near plan 1's "After" figure.

- [ ] **Step 9: Commit.** `git add` the new tests, the support file, the goldens, `AssetLibraryTests.swift`, the benchmark doc and `Layer.xcodeproj/project.pbxproj`. Message: `Today's canvas and code pinned before recipes: every kind drawn as PNGs and written by each of the three writers, the natural sizes and the Library's Components tab as goldens, and the baseline for writing code and drawing measured`

---

### Task 2: One file per kind

**Files:**
- Create: `Layer/Components/Kinds/Title.swift`, `Body.swift`, `Image.swift`, `Button.swift`, `TextField.swift`, `Divider.swift`, `Symbol.swift`, `Text.swift`, `StickyNote.swift`, `Toggle.swift`, `Avatar.swift`, `Checkbox.swift`, `Radio.swift`, `Progress.swift`, `Shape.swift`, `Drawing.swift`, `Group.swift`, `Card.swift`
- Modify: `Layer/Components/Catalogue.swift` (the entries leave; `spec`, `propertyTypes`, `anyProperty` and `kind(forA2UIComponent:variant:)` stay)
- Modify: `Tools/ScreenBenchmarkHarness/run.sh` and `Tools/SketchBenchmarkHarness/run.sh` (every `.swift` file under `Layer/Components/`, found with `find`, in place of plan 1's `Layer/Components/*.swift`)

**Interfaces:**
- Produces: each entry under its name as now (`Catalogue.title` …), one per file with its doc comment. The `ElementKind.spec` doc comment says adding a kind takes its case, its file in `Kinds/` and its line in this switch.
- Seam: later tasks add each kind's new fields in its own file.

- [ ] **Step 1: Move each entry** into its file, unchanged but for its place. `Catalogue.swift` keeps `enum Catalogue`, the `spec` switch and plan 1's catalogue-wide lookups. Run `xcodegen generate`.

- [ ] **Step 2: Change the harnesses.** The screen harness copies each file `find "$R/Layer/Components" -name '*.swift'` gives into its staging folder. The sketch harness passes the same list to `swiftc`, through a bash 3.2 array.

- [ ] **Step 3: Check nothing changed.** Run `ComponentCatalogueTests`, `PropertySpecTests` and `RecipeGoldenTests`, then the full unit suite. Run `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check`. Expected: PASS, both harnesses build and print as before. `grep -c "= ComponentSpec(" Layer/Components/Catalogue.swift` prints 0, and `ls Layer/Components/Kinds | wc -l` prints 18.

- [ ] **Step 4: Commit.** Message: `Each kind's catalogue entry is in a file of its own under Components/Kinds, with the exhaustive switch kept in Catalogue.swift, and both benchmark harnesses compile every file under Components`

---

### Task 3: Natural sizes from the catalogue

**Files:**
- Create: `Layer/Components/NaturalSizing.swift`
- Modify: `Layer/Components/ComponentSpec.swift` (four fields), each file in `Layer/Components/Kinds/`
- Modify: `Layer/Tree/NaturalSize.swift:14-31` (`fontSize`), `:36-44` (`isMeasuredDifferently`), `:52-74` (`of`), `:79-84`, `:89-94`
- Modify: `Layer/Tree/LayoutEngine.swift:448-454, 464-465` (the inset comes from the entry; `stickyNoteTextInset` goes)
- Test: `LayerTests/NaturalSizingTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// A kind's size when it is laid out and nothing else decides (spec §4).
  enum NaturalSizing: Equatable, Sendable {
      /// Its words, measured at its font, wrapped to the width offered.
      case measuredText
      /// Its label measured on one line at its kind's own font size and weight (not the node's), plus `padding`
      /// across, at least `minimumWidth`; `height` tall.
      case labelPlus(padding: CGFloat, minimumWidth: CGFloat, height: CGFloat)
      /// The width offered, or `ideal` when none is; `height` tall.
      case widthOffered(ideal: CGFloat, height: CGFloat)
      case fixed(CGSize)
      /// Its own frame's size: ink.
      case asDrawn
      /// Whether its natural width is the width offered: measured text and `widthOffered`.
      var takesTheWidthOffered: Bool { get }
  }
  /// Which of the design's text sizes a kind is measured and drawn at, when the node has no size of its own.
  enum DesignTextSize: Equatable, Sendable {
      case title, body, text
      func points(in sizes: DesignTokens.TextSizes) -> CGFloat
  }
  // ComponentSpec
  var natural: NaturalSizing                  // no default: every entry says
  var keepsItsShape = false                   // a stretch leaves it at its size (Ruling M3)
  var wordsInset: CGFloat? = nil              // how far in from each side its words sit; nil: no words to check
  var designTextSize: DesignTextSize? = nil
  ```
- Each kind (the numbers of `NaturalSize.swift:53-73`, unchanged):

  | Kinds | natural | keepsItsShape | wordsInset | designTextSize |
  |---|---|---|---|---|
  | title, body, text | `.measuredText` | | 0 | `.title`, `.body`, `.text` |
  | stickyNote | `.fixed(150 × 150)` (call 9) | | 12 | |
  | button | `.labelPlus(padding: 40, minimumWidth: 44, height: 50)` | | | |
  | textField | `.widthOffered(ideal: 280, height: 48)` | | | |
  | divider | `.widthOffered(ideal: 1, height: 1)` | | | |
  | progress | `.widthOffered(ideal: 333, height: 6)` | | | |
  | image | `.widthOffered(ideal: 333, height: 200)` | | | |
  | symbol | `.fixed(44 × 44)` | true | | |
  | toggle | `.fixed(51 × 31)` | true | | |
  | checkbox, radio | `.fixed(24 × 24)` | true | | |
  | avatar | `.fixed(48 × 48)` | true | | |
  | shape | `.fixed(100 × 100)` | | | |
  | drawing | `.asDrawn` | | | |
  | group, card | `.fixed(.zero)` | | | |

- `NaturalSize`'s functions keep their names and signatures and read these fields. `defaultSizing(for:)` is left to plan 3.
- Seam: plan 3's image `aspect` sets a height from the width in the layout engine, beside `.widthOffered`. Plan 4's kinds take `.widthOffered`.

- [ ] **Step 1: Write the failing tests** in `NaturalSizingTests` (`@Suite struct NaturalSizingTests`):
  - `everyKindSizesAsTheTableSays`: each kind's `natural`, `keepsItsShape`, `wordsInset` and `designTextSize` equal the table.
  - `aKindTakesTheWidthOfferedByItsSizing`: the kinds whose `natural.takesTheWidthOffered` holds are exactly title, body, text, textField, divider, progress and image.
  - `aKindTakesTheDesignsTextSize`:
    - with text sizes 34 / 13 / 19, a title, body and text with no size of their own measure at 34, 13 and 19, and a button at 17;
    - `isMeasuredDifferently` holds for a title between the standard tokens and these, and not for a button;
    - `DesignTextSize.body.points(in: DesignTokens.TextSizes()) == 15`.
  - `aButtonIsMeasuredAtItsKindsFont`: a button with its own font size 30 has the natural width of the same words at 17 semibold, plus 40.

- [ ] **Step 2: Run them.** Run `NaturalSizingTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the sizing, the fields and the two readers.** `LayoutEngine`'s word check returns false when `wordsInset` is nil and otherwise uses twice the inset.

- [ ] **Step 4: Run them.** Run `NaturalSizingTests`, `RecipeGoldenTests`, `LayoutEngineTests`, `NodeViewTests` and `TreeValidatorTests`, then the full unit suite. Expected: PASS, with `NaturalSizes.txt` unchanged.

- [ ] **Step 5: A quick check of layout.** On a quiet machine, run `StoreChangeBenchmarkTests` once. Compare with Task 1's baseline. Expected: each p50 within the bar. If one isn't, add `ElementKind.natural` (call 18), measure again, and say so in the ledger. The full measure is Task 10's.

- [ ] **Step 6: Commit.** Message: `Natural sizes come from each kind's entry: measured words, a label plus padding, the width offered or a fixed size, with the design's text size, the word inset and whether a stretch keeps its shape; the numbers are as they were`

---

### Task 4: The Library's components from the catalogue

**Files:**
- Create: `Layer/Components/LibraryEntry.swift`
- Modify: `Layer/Components/ComponentSpec.swift` (`library`), the 13 kind files that have one, `Layer/Components/Catalogue.swift` (`libraryComponents`)
- Modify: `Layer/Chrome/AssetLibrary.swift:86-127` (`Component` and `components` from the catalogue; `element(forComponent:)` sets properties)
- Test: `LayerTests/LibraryEntryTests.swift`

**Interfaces:**
- Consumes: `PropertyKey`, `PropertyValue` and `ComponentSpec.property(_:)` (plan 1 Task 2); `LayerNode.set(_:to:)` (plan 1 Task 5).
- Produces:
  ```swift
  /// A kind's place in the Library's Components tab (spec §11).
  struct LibraryEntry: Equatable, Sendable {
      var section: LibrarySection
      var position: Int                  // its place in its section, smallest first
      var variants: [LibraryVariant]     // in the order the tab lists them
  }
  struct LibraryVariant: Equatable, Sendable {
      var id: String                     // what a drag carries after "component:"; never changes
      var name: String
      var keywords: [String]
      var properties: [PropertyKey: PropertyValue] = [:]   // set on a new node through `set(_:to:)`
      var cornerRadius: CGFloat? = nil
  }
  /// The tab's headings, in the order they are shown.
  enum LibrarySection: String, CaseIterable, Sendable {
      case text = "Text", buttons = "Buttons", inputs = "Inputs", controls = "Controls", media = "Media", notes = "Notes"
  }
  // ComponentSpec
  var library: LibraryEntry? = nil
  // Catalogue
  /// Every variant of every kind with an entry, by section, then position, then the entry's order.
  static let libraryComponents: [(kind: ElementKind, section: LibrarySection, variant: LibraryVariant)]
  // AssetLibrary.Component keeps id, name, section (the heading's text), keywords and kind; `text`, `buttonLook`
  // and `isOn` become `properties: [PropertyKey: PropertyValue]`; `cornerRadius` stays.
  ```
- Each entry, from today's list (keywords as `AssetLibrary.swift:98-117`):

  | Kind | section, position | variants (id: name, words or look) |
  |---|---|---|
  | title | text, 10 | `title`: Title |
  | body | text, 20 | `body`: Body Text |
  | text | text, 30 | `label`: Label, text "Label" |
  | button | buttons, 10 | `button`: Button; `button.bordered`: Secondary Button, "Cancel", bordered; `button.plain`: Link Button, "Learn more", plain |
  | textField | inputs, 10 | `textField`: Text Field, "Email"; `searchField`: Search Field, "Search", radius 24 |
  | toggle, checkbox, radio, progress, divider | controls, 10, 20, 30, 40, 50 | one each, as today |
  | image, avatar | media, 10, 20 | one each |
  | stickyNote | notes, 10 | one |

  Symbol, shape, drawing, group and card have none: symbols and shapes have their own tabs.
- Seam: plan 4 gives its six kinds entries. Plan 5's blocks reuse `LibraryEntry` in a Blocks section.

- [ ] **Step 1: Write the failing tests** in `LibraryEntryTests` (`@Suite struct LibraryEntryTests`):
  - `everyVariantIsAsTheTableSays`: `Catalogue.libraryComponents.map { "\($0.variant.id) \($0.section.rawValue)" }` lists the 16 ids in today's order, each in its section.
  - `aVariantSetsOnlyWhatItsKindHolds`: every key of every variant's `properties` is one of its kind's properties, and every value is kept by that property's rule (`PropertySpec.kept`).
  - `noTwoComponentsShareAnIDOrAPlace`: the ids are unique, and so are (section, position) pairs.
  - `aComponentIDIsReadAsBefore` (Review Focus 5): `element(forComponent: "label")` is a text reading "Label"; `"symbol"`, `"nothing"` and `""` give nil.

- [ ] **Step 2: Run them.** Run `LibraryEntryTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the entries, the list and the Library.** `AssetLibrary.components` is `Catalogue.libraryComponents` mapped to `Component`. `element(forComponent:)` makes `LayerNode.standard(kind)`, sets each property through `set(_:to:)`, then the radius. Then `grep -n "Component(id:" Layer/Chrome/AssetLibrary.swift` finds nothing.

- [ ] **Step 4: Run them.** Run `LibraryEntryTests` and `AssetLibraryTests`, then the full unit suite. Then run the UI tests `SketchFlowUITests/testTheLibraryHasTabsAndThingsAreDraggedFromItOntoTheCanvas` and `SketchFlowUITests/testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel`. Expected: PASS, with Task 1's two Library tests unchanged.

- [ ] **Step 5: Commit.** Message: `The Library's Components tab lists each kind's catalogue entry: the same sections, names, keywords, variants and order, each variant's words and look set as properties`

---

### Task 5: Who is told about each kind, and the literals held to the catalogue

**Files:**
- Create: `Layer/Components/Exposure.swift`
- Modify: `Layer/Components/ComponentSpec.swift` (`exposure`, `siriName`, `purposeNames`), every kind file, `Layer/Components/Catalogue.swift` (`kinds(exposedTo:)`, `writtenKindNames(exposedTo:)`)
- Modify: `Layer/Voice/VoiceToolbox+Elements.swift:24-26` (the refusal), `:370-379` (`kindNames(of:)`, the purpose names)
- Create: `LayerTests/Support/IntentMetadata.swift`
- Test: `LayerTests/CatalogueLiteralTests.swift`

**Interfaces:**
- Produces:
  ```swift
  /// Who is told about a kind (spec §1, §10, §12).
  struct Exposure: OptionSet, Sendable {
      let rawValue: Int
      static let screenPrompt: Exposure          // the full (hosted) screen prompt
      static let compactScreenPrompt: Exposure   // the on-device screen prompt
      static let hostedVoice: Exposure
      static let onDeviceVoice: Exposure
      static let siri: Exposure                  // `ElementKindChoice` and the intents' descriptions
      static let everywhere: Exposure            // all five
  }
  // ComponentSpec
  var exposure: Exposure = []
  var siriName: String? = nil                    // what Shortcuts calls it, when not `name` (call 13)
  var siriDisplayName: String { get }            // siriName ?? name
  /// Written names that say what it is for, not what it is: voice doesn't find a node by them (call 16).
  var purposeNames: [String] = []
  // Catalogue
  static func kinds(exposedTo audience: Exposure) -> [ElementKind]            // in `allCases` order
  /// The first written name of each kind exposed to `audience` that has written names, in `allCases` order.
  static func writtenKindNames(exposedTo audience: Exposure) -> [String]
  // VoiceToolbox
  /// "I can't add “<kind>”. The kinds are <writtenKindNames(exposedTo: .hostedVoice), commas, “and” before the last>."
  static func cantAdd(_ kind: String) -> String
  /// What a person may call `node`: its kind's written names but its purpose names, its kind's name, and a
  /// container's name, as `fits` reads them today.
  static func kindNames(of node: LayerNode) -> [String]
  ```
- Each kind's values:
  - title, body, image, button, textField, divider, symbol, text, toggle, avatar, checkbox, radio, progress: `exposure: .everywhere`;
  - stickyNote, shape, drawing: `exposure: .siri`; group, card: `[]`;
  - body: `siriName: "Body Text"`;
  - textField: `purposeNames: ["search field", "email field", "password field"]`.
- Test support:
  ```swift
  /// The app's App Intents metadata, as Siri and Shortcuts read it: `Metadata.appintents/extract.actionsdata` in
  /// `Bundle.main` (the app hosting the tests).
  enum IntentMetadata {
      /// `actions[intent].descriptionMetadata.descriptionText.key`
      static func intentDescription(_ intent: String) throws -> String
      /// `actions[intent].parameters`, the one whose `name` is `parameter`: its `parameterDescription.key`
      static func parameterDescription(_ intent: String, _ parameter: String) throws -> String
      /// `enums`, the one whose `identifier` is `identifier`: each case's `identifier` and `displayRepresentation.title.key`
      static func enumCases(_ identifier: String) throws -> [(identifier: String, title: String)]
      /// The names in a written list: the text after `opening` up to the next full stop, split at ", ", " or " and " and ".
      static func listedNames(in text: String, after opening: String) -> [String]
  }
  ```
- Seam: plan 4 gives its kinds exposures, and the tests then make it add them to `ElementKindChoice` and to the descriptions. Plan 6 reads `.screenPrompt` and `.compactScreenPrompt` in `ScreenPrompt`, and makes the hosted `addElement` description from the catalogue if hosted and on-device voice come to differ.

- [ ] **Step 1: Write the failing tests** in `CatalogueLiteralTests` (`@Suite struct CatalogueLiteralTests`):
  - `siriOffersTheKindsTheCatalogueGivesIt`:
    - `IntentMetadata.enumCases("ElementKindChoice")`: the identifiers are the raw values of `Catalogue.kinds(exposedTo: .siri)` as a set, and each title is its kind's `siriDisplayName`;
    - every case's `element.rawValue` is its own raw value, so the `.text` fallback is never taken;
    - for each kind not exposed to Siri, `ElementKindChoice(rawValue: kind.rawValue) == nil`.
  - `siriButtonStylesAreTheButtonLooks`: `ButtonLookOption.allCases.map(\.rawValue)` equals the words of `PropertySpec.buttonLook`'s choice, in order.
  - `addElementNamesTheKindsSiriCanAdd`: `listedNames` in `parameterDescription("AddElementIntent", "kind")` after "What to add: ", as a set, equals the lower-cased `siriDisplayName` of each Siri kind with written names (14: shape and drawing have none).
  - `buildScreenNamesTheKindsAScreenIsWrittenWith`: `listedNames` in `intentDescription("BuildScreenIntent")` after "Kinds: ", as a set, equals the first written name of each Siri kind that belongs on screens and has written names (13).
  - `siriNamesEveryPropertyLookWord`: in `parameterDescription("AddElementIntent", "look")` and in `intentDescription("BuildScreenIntent")`, each split into words at anything but letters, digits and `%`:
    - for every property of every Siri kind written `.lookWords`, each value's first word is one of the words (`on`, `off`, `filled`, `bordered`, `plain`);
    - for one written `.percent`, the word `percentage` or a word ending in `%` is.
  - `onDeviceVoiceIsToldTheKindsTheCatalogueGivesIt`: `HostedLanguageModel.jsonSchema(of: AddElementTool.Arguments.generationSchema)`, its `properties.kind.description`: `listedNames` after "One of: ", as a set, equals `writtenKindNames(exposedTo: .onDeviceVoice)`.
  - `everyKindToldToVoiceCanBeAdded`: `kinds(exposedTo: .onDeviceVoice)` ⊆ `kinds(exposedTo: .hostedVoice)`, and each of the latter belongs on screens and is `LookWords.kind(named:)` of its first written name.
  - `theScreenPromptsAreToldTheKindsTheyListToday`: `kinds(exposedTo: .screenPrompt)` and `kinds(exposedTo: .compactScreenPrompt)` both equal `ScreenPrompt.kindNames.compactMap(LookWords.kind(named:))`.
  - `voiceRefusesWithTheKindsItCanAdd` (call 15): `VoiceToolbox.cantAdd("spaceship")` equals "I can't add “spaceship”. The kinds are title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio and progress."
  - `aFieldIsntCalledByWhatItIsFor`: `VoiceToolbox.kindNames(of: LayerNode.standard(.textField))` holds "text field", "field" and "Text Field", and none of the three purpose names.

- [ ] **Step 2: Run them.** Run `CatalogueLiteralTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement `Exposure`, the fields, the two lookups and voice's two changes.** `addElement`'s guard returns `failed(Self.cantAdd(kind))`, and `fits` reads `kindNames(of:)`. No literal in `Layer/Intents/` or `VoiceTools.swift` changes. If a test finds a literal that disagrees with today's catalogue, stop and report it; don't edit the literal.

- [ ] **Step 4: Run them.** Run `CatalogueLiteralTests`, `ComponentCatalogueTests`, `VoiceToolsTests`, `VoiceAgentTests`, `NewVoiceToolsTests` and `PencilVoiceTests`, then the full unit suite. Expected: PASS. A test that pins the old refusal is changed under clause (b) and listed in the ledger.

- [ ] **Step 5: Commit.** Message: `Each kind says who is told about it: Siri's kinds, its button styles, the intents' kind and look lists and the on-device addElement list are held to the catalogue by tests that read the app's App Intents metadata and the tool's schema; voice's refusal and a field's purpose names come from the entries`

---

### Task 6: Recipes as data

**Files:**
- Create: `Layer/Components/Recipe.swift`, `Layer/Model/RecipeReading.swift`
- Modify: `Layer/Components/ComponentSpec.swift` (`recipe`), every kind file
- Test: `LayerTests/RecipeTests.swift`

**Interfaces:**
- Consumes: `PropertyKey`, `PropertyValue`, `ComponentSpec.property(_:)`, `Catalogue.anyProperty(_:)`, `Content.value(of:)` (plan 1); `LayerNode+Look.swift`'s resolved values.
- Produces (in `Recipe.swift`):
  ```swift
  /// How a kind is drawn on the canvas and written as SwiftUI, as plain data (spec §3).
  struct Recipe: Equatable, Sendable {
      var root: Step
      var frame: Frame
      /// Every property its values bind: for tests, and plan 4's agreement checks.
      var boundProperties: Set<PropertyKey> { get }

      struct Step: Equatable, Sendable { var view: ViewType; var modifiers: [Modified] = [] }
      struct Modified: Equatable, Sendable { var modifier: Modifier; var when: Condition = .always }

      enum ViewType: Equatable, Sendable {
          case text(Value, fit: TextFit)            // title, body, text
          case note(Value)                          // a sticky note: its paper and its words
          case image(ImageSource)                   // symbol, image, avatar
          case button(label: Value, look: Value)    // its modifiers apply to its label
          case textField(prompt: Value)
          case toggle(isOn: Value, label: Value)
          case divider
          case progress(Value)
          case checkbox(isOn: Value)
          case radio(isOn: Value)
          case shape(kind: Value, filled: Value)
          case ink                                  // a drawing, drawn when locked; never written
          case panel(fill: Value)                   // a card's fill; its code is the container walk's
          case empty                                // a group: nothing of its own
      }
      enum ImageSource: Equatable, Sendable {
          case systemName(Value, fallback: String)
          /// Drawn from `picture`, else `placeholder`; written as the asset `name` gives, else `fallback`.
          case asset(name: Value, picture: Value, fallback: String, placeholder: Placeholder)
      }
      struct Placeholder: Equatable, Sendable { var symbol: String; var scale: Double }
      /// How the canvas fits words to a frame it isn't laid out in. Laid out, words are whole and top-aligned.
      enum TextFit: Equatable, Sendable { case oneShrinkingLine, centred, top }

      enum Value: Equatable, Sendable {
          case property(PropertyKey)       // what the node holds, else its spec's default
          case style(StyleInput)           // the node's resolved style
          case name                        // the node's own name; none when empty
          case literal(PropertyValue)
      }
      enum StyleInput: Equatable, Sendable { case tint, fill, textColor, fontSize, fontWeight, textAlignment, cornerRadius }

      /// A modifier the code writes around a view (call 5).
      enum Modifier: Equatable, Sendable {
          case font(FontForm)
          /// A text colour value is written as the node's own colour; for a kind whose `textColour` is `.onFill`
          /// with none of its own, `.white` on a filled look and its tint otherwise.
          case foregroundStyle(Value)
          case multilineTextAlignment(Value)
          case tint(Value)
          case padding(CGFloat, acrossOnly: Bool)               // `.padding(12)`, `.padding(.horizontal, 16)`
          case background(Value, cornerRadius: Value)           // in `.rect(cornerRadius:)`
          case clipShape(cornerRadius: Value)                   // `.circle` when the leaf is circular
          case resizable, scaledToFit, scaledToFill, labelsHidden
          case frame                                            // where the writer's frame goes: one per recipe
      }
      enum FontForm: Equatable, Sendable {
          case titleStyles                    // Title, Title 2 or Large Title by the size drawn, in the kind's weight
          case textStyle(String, at: CGFloat) // `.subheadline` at 15, `.body` at 17
          case usual(String)                  // `.headline`, unless the node has its own size or weight
      }
      enum Target: Hashable, Sendable { case canvas, inferred, positioned, laidOut }
      indirect enum Condition: Equatable, Sendable {
          case always
          case notLeading                     // its resolved text alignment isn't leading
          case hasOwn(StyleInput)             // the node has its own value, not its kind's
          case differsFromKind(StyleInput)    // its resolved value isn't its kind's
          case only(Set<Target>)
          case all([Condition]), any([Condition])
      }
      /// How the inferred and positioned writers frame it. Laid out, `sizingFrames` frames it.
      struct Frame: Equatable, Sendable {
          var inferred: Inferred
          var positioned: Positioned
          enum Inferred: Equatable, Sendable {
              case none            // nothing (toggle, sticky note)
              case size            // .frame(width:height:)
              case sizeOrFill      // filling: .frame(maxWidth: .infinity, minHeight: h); else .frame(width:height:)
              case widthOrNone     // filling: nothing; else .frame(width:)
              case widthOrFill     // filling: .frame(maxWidth: .infinity); else .frame(width:)
              case alignedWidth    // .frame(width:, alignment: <resolved>)
              case title           // centred and centre-aligned: .multilineTextAlignment(.center) now and
                                   // .frame(maxWidth: .infinity) after the finish; else .frame(width:, alignment: <own, else leading>)
          }
          enum Positioned: Equatable, Sendable { case none, size, alignedSize, width }
          static let unwritten: Frame         // none, none: ink, panel, empty
      }
  }
  ```
- Produces (in `RecipeReading.swift`):
  ```swift
  /// A node's values, as a recipe binds them. The canvas and the printer read through it, so they read the same.
  struct RecipeReading {
      let node: LayerNode
      let tokens: DesignTokens
      func text(_ value: Recipe.Value) -> String?       // nil when nothing is held and there is no default (a symbol)
      func bool(_ value: Recipe.Value) -> Bool
      func number(_ value: Recipe.Value) -> Double      // a progress value as `resolvedValue` gives it
      func colour(_ value: Recipe.Value) -> RGBColor
      func shape(_ value: Recipe.Value) -> ShapeKind    // `content.shape ?? .rectangle`
      func image(_ value: Recipe.Value) -> UUID?
      func alignment(_ value: Recipe.Value) -> TextAlignmentChoice
      func points(_ value: Recipe.Value) -> CGFloat     // a font size or corner radius, with the tokens
      func weight(_ value: Recipe.Value) -> FontWeightChoice
      func isOwn(_ input: Recipe.StyleInput) -> Bool
      func holds(_ condition: Recipe.Condition, at target: Recipe.Target) -> Bool
  }
  ```
- Each kind's recipe. The modifiers are written where today's code writes them; Task 1's golden decides their exact order:

  | Kind | root view | modifiers (condition) | inferred, positioned |
  |---|---|---|---|
  | title | `text(.property(.text), fit: .oneShrinkingLine)` | font `.titleStyles`; foregroundStyle text colour (`hasOwn`); alignment (`notLeading` and not inferred); frame | `.title`, `.alignedSize` |
  | body | `text(…, fit: .centred)` | font `.textStyle(".subheadline", at: 15)`; foregroundStyle (`hasOwn`); alignment (inferred or laid out, or `notLeading`); frame | `.widthOrFill`, `.alignedSize` |
  | text | `text(…, fit: .top)` | font `.textStyle(".body", at: 17)`; foregroundStyle (`hasOwn`); alignment (`notLeading`); frame | `.alignedWidth`, `.alignedSize` |
  | stickyNote | `note(.property(.text))` | positioned only: font `.usual(".body")`, foregroundStyle (`hasOwn`), alignment (`notLeading`), padding 12; frame; positioned only: background in its tint at its radius | `.none`, `.alignedSize` |
  | image, avatar | `image(.asset(name: .name, picture: .property(.imageID), fallback: "photo" / "avatar", placeholder: ("photo", 0.26) / ("person.fill", 0.45)))` | resizable; scaledToFill; frame; clipShape at its radius | `.size`, `.size` |
  | button | `button(label: .property(.text), look: .property(.buttonLook))` | font `.usual(".headline")`; foregroundStyle text colour; frame | `.sizeOrFill`, `.size` |
  | textField | `textField(prompt: .property(.text))` | alignment (`notLeading`, inferred or laid out); padding 16 across; frame | `.sizeOrFill`, `.size` |
  | divider | `divider` | frame | `.widthOrNone`, `.width` |
  | symbol | `image(.systemName(.property(.symbol), fallback: "questionmark.square.dashed"))` | resizable; scaledToFit; frame; foregroundStyle tint (`differsFromKind(.tint)`) | `.size`, `.size` |
  | toggle | `toggle(isOn: .property(.isOn), label: .name)` | labelsHidden; tint (`differsFromKind(.tint)`); frame | `.none`, `.size` |
  | checkbox, radio | `checkbox(isOn: .property(.isOn))`, `radio(…)` | resizable; scaledToFit; frame | `.size`, `.size` |
  | progress | `progress(.property(.value))` | tint (`differsFromKind(.tint)`); frame | `.widthOrNone`, `.width` |
  | shape | `shape(kind: .property(.shape), filled: .property(.isOn))` | frame | `.size`, `.size` |
  | drawing, group, card | `ink`, `empty`, `panel(fill: .style(.fill))` | none | `.unwritten` |

  A control's symbol and colour by its state, a button's look, a text field's system background at its radius and a shape's path belong to their view types, as in today's shared bodies. The printer writes a button's look, a text field's background and a control's colour after the modifiers.
- Seam: plan 4 adds view types (`picker`, `slider`, `stepper`, `label`, `labeledContent`, `hStack`/`vStack` holding `[Step]`, `spacer`, `tabBar`), modifiers, reading for its property types, and recipes for its kinds. Plan 3 adds `aspectRatio`.

- [ ] **Step 1: Write the failing tests** in `RecipeTests` (`@Suite struct RecipeTests`):
  - `everyKindHasTheRecipeTheTableSays`: each kind's root view type (its case, matched by pattern) and its `frame` are the table's.
  - `aRecipeBindsOnlyWhatItsKindHolds`: every kind's `recipe.boundProperties` ⊆ its properties' keys. Title's is `[.text]`, button's `[.text, .buttonLook]` and shape's `[.shape, .isOn]`.
  - `everyWrittenRecipeHasOneFrame`: every recipe but `ink`, `panel` and `empty` holds `.frame` exactly once.
  - `aRecipeReadsWhatTheNodeHelpersRead`: for every showcase leaf (`PropertyShowcase.leaves()`) and `progress-nan`, reading each bound value gives `content.text`, `content.isOn`, `resolvedValue`, `resolvedButtonLook.rawValue`, `content.shape ?? .rectangle`, `content.symbol`, `content.imageID` and the name; `colour(.style(.tint))` is `resolvedTint`; `alignment(.style(.textAlignment))` is `resolvedTextAlignment`.
  - `aConditionHoldsWhereItSays`:
    - `.notLeading` holds for a trailing text and not a leading one;
    - `.hasOwn(.textColor)` holds only with an own text colour;
    - `.differsFromKind(.tint)` doesn't hold for a progress bar tinted `Theme.accent`, and holds for #FF0000;
    - `.only([.positioned])` holds at `.positioned` and not at `.canvas`;
    - `.any` and `.all` combine them.

- [ ] **Step 2: Run them.** Run `RecipeTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement `Recipe`, `RecipeReading` and each kind's recipe.** Nothing reads the recipes yet, so nothing else changes.

- [ ] **Step 4: Run them.** Run `RecipeTests` and `ComponentCatalogueTests`, then the full unit suite. Run `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check`. Expected: PASS, and both harnesses build.

- [ ] **Step 5: Commit.** Message: `Each kind describes itself as a SwiftUI recipe held as data: a view type with its modifiers, each value bound to a property, the node's style or its name, how the inferred and positioned writers frame it, and when each modifier is written`

---

### Task 7: The printer, and the three writers on it

**Files:**
- Create: `Layer/Code/RecipePrinter.swift`
- Modify: `Layer/Code/SwiftUICodeGenerator+Leaves.swift:57-144` (`inferredLeaf`), `:158-218` (`positionedLeaf`), `:225-275` (`laidOutLeaf`), `:281-287` (`sizesItself`), `:289-451` (the fonts and shared bodies move to the printer), `:459-481` (`finish` asks the recipe)
- Modify: `Layer/Code/SwiftUICodeGenerator.swift:343` (a button keeps its place), `:459-464` (`isText`)
- Test: `LayerTests/RecipePrinterTests.swift`

**Interfaces:**
- Consumes: `Recipe` and `RecipeReading` (Task 6); `SwiftUICodeGenerator.Leaf`, `literal(_:)`, `number(_:)`, `color(_:)` and `assetName(_:)`.
- Produces:
  ```swift
  /// Writes a recipe as SwiftUI source: each view type as the native view Layer exports, and each modifier whose
  /// condition holds at `target`, with `frames` (unindented) where the recipe's `.frame` is. Nothing for `ink`,
  /// `panel` and `empty`. Never given `.canvas`. It switches over `Recipe.ViewType` and `Recipe.Modifier` with no
  /// `default`, so a new case doesn't compile until it is written (spec §3).
  enum RecipePrinter {
      static func lines(_ recipe: Recipe, for leaf: SwiftUICodeGenerator.Leaf, at target: Recipe.Target,
                        frames: [String]) -> [String]
      /// Whether SwiftUI's view for `recipe` takes, by itself, the length the engine gives one that fits: text and a
      /// toggle both ways, a divider and a progress bar, and a text field across.
      static func sizesItself(_ recipe: Recipe, across: Bool) -> Bool
      /// Whether its view is words placed by their alignment: `text` and `note`.
      static func isWords(_ recipe: Recipe) -> Bool
  }
  // SwiftUICodeGenerator, in the leaves file
  static func inferredFrames(_ leaf: Leaf, fillsWidth: Bool, centred: Bool) -> (frames: [String], tail: [String]?)
  static func positionedFrames(_ leaf: Leaf) -> [String]
  ```
- The writers after this task:
  - `inferredLeaf` reads `inferredFrames` for its frame form, prints at `.inferred`, then adds `finish`, `turn`, and the tail, else `placement(of:…)`.
  - `positionedLeaf` prints at `.positioned` with `positionedFrames`, then `finish`, `turn` and the offset.
  - `laidOutLeaf` prints at `.laidOut` with its frames, then `finish` and `turn`.
  - None of the three switches on the kind. Their signatures, `Leaf`, `placement`, `turn` and `assetName` don't change.
  - The fonts' rules move with them: `.textStyle` is chosen laid out by the size and weight drawn, and otherwise only when the node has no size or weight of its own. `.titleStyles` is chosen by the size drawn in every writer.
- Seam: plan 4's view types each add a printer case; plan 3 adds `aspectRatio`; plan 3's pinned children and plan 4's tab bar are the container walk's, not the printer's.

- [ ] **Step 1: Write the failing tests** in `RecipePrinterTests` (`@Suite struct RecipePrinterTests`):
  - `aModifierIsWrittenOnlyWhereItsConditionHolds`: a text leaf with a hand-made recipe whose `.padding` holds `.only([.positioned])`, and whose `.multilineTextAlignment` holds `.notLeading`. Printed at `.positioned` it has the padding line, and at `.laidOut` it doesn't. Leading, neither has an alignment line; trailing, both do.
  - `theFramesGoWhereTheRecipeSays`: a button printed with frames `[".frame(width: 10, height: 10)"]` has that line inside its label, indented eight spaces, before its background. A symbol has it after `.scaledToFit()`.
  - `aButtonWithNoRadiusOfItsOwnIsOutlinedAsACapsule` (Review Focus 3), each through `laidOutLeaf` with a border of width 1:
    - a button with no radius of its own has `Capsule()` in its overlay, and with its own radius 8, `RoundedRectangle(cornerRadius: 8)`;
    - a 48 × 48 avatar has `Circle()`.
  - `whatSizesItselfIsAsBefore`: `sizesItself(kind.spec.recipe, across:)` is true both ways for title, body, text, toggle, divider and progress, true across only for the text field, and false otherwise. `isWords` holds for title, body, text and sticky note only.
  - `everyKindIsWrittenAtAnySize` (Review Focus 4): every kind at 0 × 0, 1 × 300 and 300 × 1, through each writer place of `RecipeShowcase`, doesn't trap. Drawing, group and card give `[]`.

- [ ] **Step 2: Run them.** Run `RecipePrinterTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement the printer and move the writers onto it.**
  - Today's shared bodies and font helpers move into the printer, as they are.
  - `finish` asks whether the root is a `.button`. `isText` becomes `RecipePrinter.isWords(kind.spec.recipe)`, and the `.button` check at `SwiftUICodeGenerator.swift:343` asks the root too.
  - Change a recipe's modifiers or conditions where `Code-kinds.txt` shows today's code needs it. Keep Task 6's tests passing.
  - Then `grep -n "switch element.kind\|case .title\|kind == .button\|kind == .avatar\|element.kind ==" Layer/Code/SwiftUICodeGenerator+Leaves.swift` and `grep -n "case .title, .body\|child.kind == .button" Layer/Code/SwiftUICodeGenerator.swift` find nothing.

- [ ] **Step 4: Run them.** Run `RecipePrinterTests`, `RecipeGoldenTests`, `RecipeTests`, `SwiftUIExportTests`, `CustomDevicesAndTokensTests` and `FirstMilestoneTests`, then the full unit suite. Run `LAYER_SIMULATOR="Layer iPad Pro 11 (catalogue)" LAYER_DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" scripts/check-generated-swiftui.sh`. Then run the UI test `SketchFlowUITests/testAButtonsStyleIsSetFromTheFormatPanel`. Expected: PASS; `Code-kinds.txt` and the `Code/*.swift.txt` goldens byte for byte; the script prints `N files typecheck` and exits 0.

- [ ] **Step 5: Commit.** Message: `The code export prints each leaf from its recipe: one printer writes every view type and modifier where its condition holds, and the inferred, Exact and laid-out writers keep their own frames and placement around it; every code golden is byte for byte`

---

### Task 8: The canvas draws recipes

**Files:**
- Create: `Layer/Canvas/RecipeView.swift`
- Modify: `Layer/Canvas/PhoneScreenView.swift:26-36` (`textFit` reads the recipe), `:51-65` and `:67-211` (`content`, `label` and the alignments move into `RecipeView`)
- Test: `LayerTests/RecipeViewTests.swift`

**Interfaces:**
- Consumes: `Recipe` and `RecipeReading` (Task 6); `ShapeElementView`, `InkPicture`, `ImageLibrary`, `SystemSymbol`, `Theme`.
- Produces:
  ```swift
  /// A leaf's recipe drawn on the canvas, filling the frame it is given: each view type as Layer's stand-in, in the
  /// node's resolved look (call 5). Read when the node's view is built, never per frame. It switches over
  /// `Recipe.ViewType` with no `default`, so a new view type doesn't compile until it is drawn.
  struct RecipeView: View {
      let step: Recipe.Step
      let reading: RecipeReading
      let isLaidOut: Bool
      @Environment(ImageLibrary.self) private var images
      var body: some View
  }
  ```
- `ElementView` after this task:
  - Its `init`, its wrapper (border, shadow, opacity; `PhoneScreenView.swift:38-49`) and `ElementShadow` stay as they are.
  - What it wraps is `RecipeView(step: node.kind.spec.recipe.root, reading: RecipeReading(node: node, tokens: tokens), isLaidOut: isLaidOut)`.
  - `ElementView.TextFit` and `textFit(for:isLaidOut:)` keep their names. Not laid out, `textFit` reads the root's `Recipe.TextFit`: `.oneShrinkingLine` is one line that shrinks to 0.4, centred; `.centred` and any other view type are centred; `.top` is top-aligned. Laid out, words are whole and top-aligned, as now.
- Seam: plan 4 adds a stand-in for each of its view types (§6), and decides which modifiers the canvas honours.

- [ ] **Step 1: Write the failing tests** in `RecipeViewTests` (`@MainActor @Suite struct RecipeViewTests`):
  - `everyKindDrawsAtAnySizeWithoutTrapping` (Review Focus 4): each `RecipeShowcase` variant's node at 0 × 0, 1 × 300 and 300 × 1, drawn by `ElementView` inside a 320 × 320 frame through `ImageRenderer`, gives a picture.
  - `aTextsFitComesFromItsRecipe`: for every kind, `ElementView.textFit(for: kind, isLaidOut: false)` is one shrinking line centred for a title, top for a text, and centred otherwise; laid out, it is whole and top-aligned for every kind.
  - `aRecipeViewDrawsWhatElementViewDrew`: for `toggle-on`, `button-plain` and `image-picture`, a bare `RecipeView` of the node's root, framed to the node's size and drawn at scale 2 with `library()`, has the same pixels as the PNG of that variant (none of them has a border, shadow or opacity).

- [ ] **Step 2: Run them.** Run `RecipeViewTests`. Expected: FAIL to build.

- [ ] **Step 3: Implement `RecipeView` and move `ElementView` onto it.**
  - Each `ElementView.content` case moves, as it is, into the view type that draws it. The sticky note's paper and shadow go into `note`, the card's fill into `panel`, and the locked drawing into `ink`.
  - Read a value through `reading` wherever the code read the node.
  - Then `grep -n "switch node.kind\|case .title\|node.kind ==" Layer/Canvas/PhoneScreenView.swift Layer/Canvas/RecipeView.swift` finds nothing.

- [ ] **Step 4: Run them.** Run `RecipeViewTests`, `RecipeGoldenTests`, `NodeViewTests`, `HostedWindowSuites/NodeViewWorkTests` and `AssetLibraryTests`, then the full unit suite. Then run `HostedWindowSuites/DragFrameBenchmarkTests` with `TEST_RUNNER_LAYER_BENCHMARK=1`, and the UI test `SketchFlowUITests/testThingsAreAddedFromTheBarAndStyledFromTheFormatPanel`. Expected: PASS. Every PNG is equal channel for channel. The build counters hold, and a drag frame still builds 2 node views for a line.

- [ ] **Step 5: Commit.** Message: `The canvas draws each leaf from its recipe: one view draws every view type as the stand-in it was, read when the node's view is built, and every kind is drawn pixel for pixel as before`

---

### Task 9: The canvas and the code agree

**Files:**
- Test: `LayerTests/RecipeAgreementTests.swift`

**Interfaces:**
- Consumes: `RecipeShowcase` (Task 1); the printer and the canvas (Tasks 7 and 8).
- Produces: the test, and its table of today's differences (call 8), which plans 4 and 5 run against their kinds.

- [ ] **Step 1: Write the tests** in `RecipeAgreementTests` (`@MainActor @Suite struct RecipeAgreementTests`):
  - `whatAKindShowsReachesTheCanvasAndTheCodeAlike`:
    - For each kind but drawing, group and card, the base is its first showcase leaf with every bool property on.
    - Two nodes are made from the base, differing in one input only:
      - each property, two values by its type: text "Alpha" / "Beta"; bool on / off; fraction 0.2 / 0.8; symbol "bolt" / "heart"; shape star / ellipse; image `library().picture` / none; choice its first and second words;
      - its name, "Alpha" / "Beta";
      - the styles the Format panel offers it: tint #FF3B30 / #007AFF with the `.fill` trait; corner radius 0 / 12 with `.cornerRadius`; alignment leading / trailing with `.textAlignment`; and, for a kind with text, font size 13 / 22, weight regular / bold and text colour #FF3B30 / #007AFF.
    - The canvas changed when `RecipeShowcase.picture(of:)` of the two differs in any pixel. The code changed when `written(_:in:)` differs in any of the six writer places.
    - Expect `canvasChanged == codeChanged`, except the pairs in the table, where exactly the listed side changes:

      | Kind | input | changes only |
      |---|---|---|
      | textField | font size, weight, text colour | the canvas |
      | checkbox | corner radius | the canvas |
      | image, avatar | `imageID` | the canvas |
      | image, avatar | name | the code |
      | toggle | name | the code |

    - A failure names the kind, the input and which side changed.
  - `everyKindIsDrawnAndWritten`: every kind but group and drawing draws a picture with a pixel that isn't white. Every kind but drawing, group and card is written by each writer place with at least one line.

- [ ] **Step 2: Run them.** Run `RecipeAgreementTests`. Expected: PASS. A disagreement Task 1's goldens show to be today's output joins the table, with its reason in a comment and a line in the ledger. Any other disagreement is a bug in Task 7 or Task 8: fix it.

- [ ] **Step 3: Run the full unit suite.** Expected: TEST SUCCEEDED.

- [ ] **Step 4: Commit.** Message: `A test changes each property, name and Format panel style of every kind one at a time and checks the change shows on the canvas exactly when it shows in the code, with today's few differences listed and held`

---

### Task 10: Measured, checked and finished

**Files:**
- Modify: `docs/benchmarks/component-catalogue.md` (the "After plan 2" column), `.superpowers/sdd/component-catalogue/progress.md`

**Interfaces:**
- Consumes: everything above.
- Produces nothing new. For plans 3 to 6, the names to build on are those of Tasks 2 to 9's Interfaces blocks and their seams.

- [ ] **Step 1: Measure.**
  - Make a detached worktree of Task 1's commit in a temporary folder, with its own DerivedData (`Layer-catalogue-plan2-baseline`).
  - On a quiet machine, run `RecipeBenchmarkTests`, `StoreChangeBenchmarkTests` and `StoreChangeBudgetTests` three times each in each worktree, taking turns, with `TEST_RUNNER_LAYER_BENCHMARK=1`. Run `HostedWindowSuites/DragFrameBenchmarkTests` once in each.
  - Fill the "After plan 2" column with the medians and the same-hour baseline beside them.
  - Expected:
    - every change's p95 is under 16 ms;
    - the large-design drag frame, its changes, opening it, writing its code (both layouts) and drawing every kind each have a median p50 within the bar;
    - a drag frame builds the same node views as the baseline.

    A row over its bar is found and fixed before the plan ends, or written in the doc and the ledger with its cause, for the controller to rule on.

- [ ] **Step 2: Check what other targets compile.**
  - `Tools/SketchBenchmarkHarness/run.sh check` and `Tools/ScreenBenchmarkHarness/run.sh check` pass.
  - `LAYER_SIMULATOR="Layer iPad Pro 11 (catalogue)" LAYER_DERIVED_DATA="$HOME/Library/Developer/Xcode/DerivedData/Layer-component-catalogue" scripts/check-generated-swiftui.sh` prints `N files typecheck` and exits 0.

- [ ] **Step 3: Check that the per-kind decisions are gone.** Each finds nothing:
  - `grep -n "switch node.kind\|case .title\|node.kind ==" Layer/Canvas/PhoneScreenView.swift Layer/Canvas/RecipeView.swift`;
  - `grep -n "switch element.kind\|case .title\|kind == .button\|element.kind ==" Layer/Code/SwiftUICodeGenerator+Leaves.swift Layer/Code/RecipePrinter.swift`;
  - `grep -n "switch node.kind\|switch kind\|case .title" Layer/Tree/NaturalSize.swift`;
  - `grep -n "case .stickyNote\|stickyNoteTextInset" Layer/Tree/LayoutEngine.swift`;
  - `grep -n "Component(id:" Layer/Chrome/AssetLibrary.swift`;
  - `grep -n "kind == .textField\|The kinds are title" Layer/Voice/VoiceToolbox+Elements.swift`;
  - `grep -c "= ComponentSpec(" Layer/Components/Catalogue.swift` prints 0.

- [ ] **Step 4: Run everything once more.** Run the full unit suite, then the UI tests Tasks 4, 7 and 8 named. Expected: TEST SUCCEEDED. `git diff <plan 1's last commit> -- LayerTests/Goldens` shows only Task 1's new files.

- [ ] **Step 5: Write the ledger.**
  - Log the plan's end with the commit.
  - Copy calls 3, 9 and 15, any row of Task 9's table added in Step 2 there, and the fallout changes with their clauses, under Rulings.
  - Note what plans 3 and 4 inherit: the seams in Tasks 3 to 8; the agreement test and its table; the literal tests, which fail until a new kind is added to `ElementKindChoice` and the descriptions or left out of `.siri`.

- [ ] **Step 6: Commit and clean up.** `git add` the benchmark doc and the ledger. Message: `Plan 2 of the component catalogue measured and finished: recipes draw and write every kind as before, at the cost they did, with natural sizes, the Library and who is told about each kind read from the entries`. Remove the baseline worktree and its DerivedData.
