# One catalogue for every component: design

Date: 2026-11-30. Status: written for the user's review. Branch: `feature/component-catalogue` (worktree
`.claude/worktrees/component-catalogue`, from main cf84d76).

Sources:
- the user's request on 2026-11-29: "make the design system and overall generated UI look much better and also
  support more swiftUI UI components";
- their question on 2026-11-30: "how can we better unify the component definition, so that all downstream actions
  from the canvas drawing, code export, outline format, siri and voice can all be pre-defined and looked up to in
  the catalouge";
- their report from testing: "the design layouts still feels very rigid without much form", with a screenshot
  (described under Intent);
- their three choices: **"lets do C"**, **"let's do 2"**, **"lets try out 1"** (see Decided by the user);
- the roadmap in `docs/magic-pen-expansion.md` §2 (components to add) and §4 (styling and tokens);
- two read-only surveys of the code on 2026-11-30, summarised under Where things stand. File and line references
  are to main cf84d76.

## Intent

Layer's catalogue (`Layer/Components/Catalogue.swift`, `ComponentSpec.swift`) already says what each kind is
called, how large it starts, where a sketch of it goes and how it usually looks. Everything else still decides kind
by kind, each in its own place: the canvas drawing, three code writers, the A2UI exporter and importer, the outline
reader, the picture of the canvas told to models, the Format panel, the Library, Siri's kind list, voice's kind
list, natural sizes and the validator. Adding a kind means finding and editing all of them, and nothing makes the
canvas and the exported code agree.

The user wants one definition per component that every one of those surfaces looks up. They chose the strongest
form of that (approach C): each kind declares its **properties** once, and describes itself once as a **SwiftUI
recipe** held as plain data. The canvas draws the recipe and the code export prints it.

They also want more SwiftUI components, and they want generated screens to have more form. Their report from
testing: they asked for an image gallery, "supposedly a grid-like image gallery below the profile", on a user
profile screen. What came back:
- **one image, not a gallery.** Voice and typed edits add one element per `addElement` call. A gallery is six
  adds and a "group into grid", and the model stopped after one.
- **an image narrower than everything else.** An added leaf keeps the catalogue's 333 pt width while the button
  and divider fill the 353 pt column. Generated leaves fill (`defaultSizing`); added ones don't.
- **mixed alignment.** The title sits on the leading edge, the bio is centred: the catalogue's body default
  (`.center`) comes from sketching.
- **no composition.** A small avatar alone on the left, where a profile usually opens with a centred header.

Every generated screen is the same skeleton: one full-width column, 24 between sections, 12 inside them, every leaf
stretched edge to edge, nothing pinned (`Layer/Tree/Outline.swift:25`, `:214-246`). The models write reasonable
content; it is all poured into one mould.

So this project builds the catalogue the user asked for, then uses it to add six components and six **blocks**:
named compositions of components (an image gallery, a profile header and so on) that every surface can place in
one step. The visual design system (colour and type tokens, presets, native-looking controls, dark mode) is the
next project and builds on this one.

## Where things stand

The surveys found these, and the design depends on them.

**Storage.** A node's content fields are flat keys on the node's JSON, not nested: `text`, `symbol`, `shape`,
`imageID`, `isOn`, `value`, `buttonLook` (`Layer/Tree/LayerNode+Coding.swift:12-16`, decoded :33-39, encoded
:74-80; `text` is left out when empty, `isOn` written only when false). Unknown node keys are kept
(`UnknownKeys`, :48, :58-59). A child that can't be read, such as one of a kind this build doesn't know, is kept as
raw JSON at its index (`UnreadChild`, :146-178). The file is version 4 (`Layer/Tree/TreeContent.swift:140`); older
versions are refused, and there is no migration machinery.

**Per-kind decisions outside the catalogue.**
- Canvas: one switch draws every kind (`Layer/Canvas/PhoneScreenView.swift:67-205`); border, shadow and opacity
  wrap it (:38-49); `NodeView` places and rotates (`Layer/Canvas/NodeView.swift:201-205`).
- Code: three writers. `inferredLeaf` for free screens and containers, `positionedLeaf` for Exact, `laidOutLeaf`
  for children of stacks, grids and overlays (`Layer/Code/SwiftUICodeGenerator+Leaves.swift:57-144`, :158-218,
  :225-275). Shared bodies for image, button, text field, symbol, controls, progress, toggle and shape (:321-451);
  title, body, text, divider and sticky note are written inline in each switch. All end with `finish` and `turn`.
- Natural sizes: `NaturalSize.of` repeats sizes per kind (`Layer/Tree/NaturalSize.swift:53-73`), plus
  `takesTheWidthOffered` (:79-84) and `keepsItsShape` (:89-94).
- Validator: text kinds get a minimum font size, button and text field a minimum height
  (`Layer/Tree/TreeValidator.swift:52-55`, :107-113).
- Outline: kind names come from `writtenNames` (`Layer/Tree/LookWords.swift:110-115`). Looks (`on`, `filled`,
  `40%`, `bold`, `text grey`) are parsed into one flat `Look` and applied without checking the kind (:122-172,
  :27-49). Containers are hard-coded (`Outline.swift:157-175`).
- Canvas picture for models: hard-coded kind sets, such as which kinds show a fill colour
  (`Layer/Voice/CanvasPicture+Capture.swift:120-127`).
- Screen prompt: only the kind names come from the catalogue (`Layer/Sketch/ScreenPrompt.swift:73-77`); the looks
  sentence, rules and six examples are written in. `A2UIPrompt.swift` is written in entirely.
- A2UI: one exporter switch (`Layer/A2UI/A2UIExporter.swift:139-182`); the importer maps component names in
  `leaf(_:_:type:at:)` (`A2UIImporter.swift:852-919`) and containers in `start(_:)` (:822-848); Layer's eight own
  components have hand-written schemas (`Layer/A2UI/LayerCatalog.swift:36-77`).
- Format panel: reads `ComponentSpec.Traits` (`Layer/Chrome/StylePanel.swift:71-81`); shows on/off, a progress
  slider and button looks from traits.
- Library: its Components tab is a hard-coded list of 16 (`Layer/Chrome/AssetLibrary.swift:84-118`).
- Siri: `ElementKindChoice` is a hand-written enum of 16 (`Layer/Intents/LayerEntities.swift:317-346`); its
  conversion falls back to `.text`. `AddElementIntent` (`ElementIntents.swift:21-33`) and `BuildScreenIntent`
  (`ScreenIntents.swift:76-85`) list kinds and look words in their descriptions.
- Voice: the kind list is written into the `@Guide` of `addElement` (`Layer/Voice/VoiceTools.swift:225`) and the
  refusal message (`VoiceToolbox+Elements.swift:25`). Hosted tool schemas are made from the same `@Generable`
  arguments (`Layer/Providers/HostedLanguageModel.swift:73`, :172-174).
- Sketch: a kind is offered when asking a model to read a sketch on a screen unless `isAskedForOnScreens` is false;
  it defaults to true (`ComponentSpec.swift:33`, `Layer/Sketch/SketchInterpreter.swift:87`).

**Adding a leaf.** `LayerNode.standard` (`Layer/Model/DesignStore+NewElement.swift:21-28`) gives the catalogue's
new size with `.fixed` sizing on both axes and no alignment. The Library, voice `addElement` and Siri all use it
and append to a laid-out root as is. Only the outline, the A2UI importer and a sketch joining a laid-out parent use
`defaultSizing` (fill width for kinds with `fillsWrittenWidth`).

**Pinning.** The screen root has a fixed height, and a stack spreads leftover room by `justify`, so
`spaceBetween` or `end` can push children down (`Layer/Tree/LayoutEngine.swift:355-358`, :414-425). A
`.fill`-height child takes the leftover room (:323-327). There is no way to pin one child to the bottom while the
others stay at the top, short of restructuring the root.

**A2UI Basic Catalog 1.0** (package checkout at 07735d6, `catalogs/basic/v1/catalog.json`) has, among its 18
components: `Slider` (label, min, max, value, steps), `ChoicePicker` (label, variant mutuallyExclusive or
multipleSelection, options of label and value, value, displayStyle checkbox or chips), `Tabs` (tabs of title and
child), `List` (children, direction, align), `Row`, `Column`, `Card`, `Icon`, `Text`, `Image`. Today the importer
reads a `Slider` as a progress bar and only the first tab of `Tabs`.

**Tests that pin today's output.**
- `LayerTests/Goldens/ComponentKinds.txt`, compared line by line by `ComponentCatalogueTests`
  (`LayerTests/ComponentCatalogueTests.swift:139-177`); re-record with `TEST_RUNNER_LAYER_RECORD_KINDS`.
- Code goldens, byte for byte: `LayerTests/Goldens/Code/*.swift.txt` (`SwiftUIExportTests.swift:806-829`); re-record
  with `TEST_RUNNER_LAYER_RECORD_CODE`; `sketch-structure.swift.txt` is frozen.
- `GeneratedCodeExportTests` plus `scripts/check-generated-swiftui.sh`: every leaf kind's code typechecks with
  swiftc.
- Canvas pixels: `LayerTests/NodeViewTests.swift` renders with `ImageRenderer` and checks pixels (:105-259).
- Build counters: `CanvasWork.builtNodeView` (`NodeView.swift:208-222`), asserted in `NodeViewTests.swift:335-376`
  and `CanvasNeverLowersTests.swift:294-297`.

## Goals

1. **One entry per kind.** Each kind's catalogue entry holds everything a surface needs: names, sizes, default
   look, properties, recipe, natural size, A2UI mapping, its Library entry and which models are told about it.
   Every surface listed under Where things stand reads the entry instead of switching on the kind. Adding a kind
   is its `ElementKind` case and its entry. It needs code elsewhere only if it uses a recipe view nobody has used
   before, and then the compiler points at both places that view must be handled.
2. **Nothing changes for the 16 kinds there are**, apart from the two deliberate fixes in goal 6. The kinds
   golden, the code goldens and the canvas pixel tests pass unchanged before the fixes land.
3. **Six new components**: segmented control, slider, stepper, picker menu, list row and tab bar. They work in
   generation, the Library, voice, typed edits, Siri, A2UI, the Format panel and code export.
4. **Six blocks**: image gallery, profile header, list section, stat row, empty state and bottom action bar.
   Generation, voice, typed edits and the Library can each place one in a single step. "Add an image gallery below
   the profile" gives a grid of images in one call.
5. **Form a screen can now have**: a child of the screen root can be pinned to the bottom (for the tab bar and the
   bottom action bar), and an image can keep an aspect ratio (square, 4:3, 16:9) as its width changes.
6. **Two fixes from the user's screenshot.** A leaf added to a laid-out container (Library, voice, typed edits,
   Siri) is sized as a generated one is. Text in a laid-out container is aligned by its container, not by the
   sketch default, in generated screens as well as added ones.
7. **What models are told comes from the catalogue.** The screen prompts, the canvas picture, the look words and
   the voice tools are built from the entries. Where Apple's frameworks need a fixed literal (Siri's `AppEnum`, the
   on-device `@Guide` text), the literal stays, and a test fails when it disagrees with the catalogue.

## Non-goals

- Recognising the new components or blocks from a sketch. Each new kind sets `isAskedForOnScreens: false` and has
  no shape rule. Reading them from ink is later work.
- The visual design system: colour and type tokens, presets, native-looking or Liquid Glass controls on the
  canvas, dark mode, Dynamic Type previews. That is the next project. This one keeps the canvas's current look.
- Live, tappable controls on the canvas (Play Mode).
- Components and blocks people define themselves.
- The rest of roadmap §2: navigation bar, sheet, alert, search field, text area, chips, rating, carousel, chart,
  map, video and so on.
- Siri placing blocks. Siri gains the six new kinds; blocks come through generation, voice, typed edits and the
  Library.

## Anti-goals (failure even if it works)

- The canvas and the exported code disagree about any kind: different words, a missing part, a different
  structure.
- Editing gets slower. The budgets from the semantic tree stay: a simple layout update p95 under 16 ms,
  recognition p95 under 100 ms. The node-view build counts stay as the tests pin them, and the large-design drag
  frame (0.59 ms after the last sweep) doesn't get measurably worse.
- The on-device model loses room: the compact screen prompt stays under 4,000 characters
  (`LayerTests/ScreenGenerationTests.swift:101-107`), and the on-device voice profile stays at or under its 3,400
  token bar (3,290 today, `docs/benchmarks/voice-on-device.md`).
- A file written today opens differently, or loses content. A file with the new kinds loses content in an older
  build. (`UnreadChild` and `UnknownKeys` already keep what an older build can't read; this must stay true.)
- A property that some surface silently ignores: set by voice but missing from the outline, or exported to A2UI
  but lost on import.
- One catalogue file so long that nobody can find a kind in it.
- Blocks that become locked lumps. Everything a block places stays an ordinary node that can be edited, moved and
  ungrouped.

## Constraints

- `Layer/Tree/` and `Layer/Components/` build on macOS without UIKit or SwiftUI (`LayerNode.swift` says so, and the
  benchmark tools rely on it). A recipe is therefore plain data there. SwiftUI only appears where it is drawn.
- `AppEnum` cases and their display names, and `@Guide` descriptions, are fixed when the app is built. They can't
  be read from the catalogue at run time.
- On-device model calls fail in the simulator. On-device measurements run natively on the Mac, as before.
- The file stays version 4 unless the builder finds a reason it can't (see §2).
- The A2UI catalogue validates what models write, so every component Layer exports or accepts is in
  `LayerCatalog`.
- The UI test suite runs once per merge (the user's ruling of 2026-11-24). Tasks run the UI tests they touch plus
  the full unit suite.

## Approaches

### How components are defined (the user's choice: C)

- **A. One file per kind, one type per kind.** Each kind is a type that must answer every job: draw, code, A2UI,
  outline, voice. The compiler checks every kind answers everything. But drawing and code are still written
  separately and can drift, and the text surfaces stay hand-written per kind.
- **B. Properties in the catalogue.** Each kind declares typed properties, each with its outline word, A2UI field
  and model description. The outline, A2UI, voice, Siri, the Format panel, the validator and storage become
  generic loops over properties. Drawing and code stay two functions per kind.
- **C. B, plus one SwiftUI recipe per kind.** The kind also describes itself once as a small tree of SwiftUI views
  and modifiers, held as data. The canvas draws the recipe and the export prints it, so they agree by
  construction, and the design system can later plug into the recipe's inputs. Most work up front.

The user chose C.

### Which new components (the user's choice: 2)

1. None: move the 16 kinds and change nothing visible.
2. A first wave of six, each exercising a property type the 16 don't have.
3. All of roadmap §2, about 25.

The user chose 2.

### Blocks (the user's choice: 1)

1. Six blocks in this project, so the catalogue is designed for compositions from the start.
2. Blocks as the next project.

The user chose 1.

## Decided by the user

- Approach C: properties and a SwiftUI recipe per kind, in the catalogue ("lets do C").
- The six components: segmented control, slider, stepper, picker menu, list row, tab bar ("let's do 2"). The tab bar
  is drawn as a stand-in on the canvas and exports a real `TabView`.
- Blocks in this project ("lets try out 1"). The six blocks are my proposal and are listed under My calls.
- What prompted it: "the design layouts still feels very rigid without much form", and the gallery that came out as
  one image.

## The design

### 1. The catalogue entry

`ComponentSpec` keeps every field it has and gains:

- `properties: [PropertySpec]`: what the kind holds (§2).
- `recipe: Recipe`: how it is drawn and written as SwiftUI (§3).
- `natural: NaturalSizing`: its size when laid out, replacing the switches in `NaturalSize` (§4).
- `a2ui: A2UIMapping`: the A2UI component it becomes and how its properties map to fields (§9).
- `library: LibraryEntry?`: its section, keywords and variants in the Library, replacing
  `AssetLibrary.components` (§11).
- `exposure: Exposure`: who is told about it: the full screen prompt, the compact (on-device) screen prompt, hosted
  voice, on-device voice, Siri (§10, §12).
- `modelDescription`: one sentence a model is given about it, where a prompt lists kinds.

Each kind's entry moves into its own file, `Layer/Components/Kinds/<Kind>.swift`, as an extension of `Catalogue`.
`Catalogue.swift` keeps the exhaustive `spec` switch, so a new `ElementKind` case doesn't compile until it has an
entry.

Style stays separate from properties. Fill, border, corner radius, font, text colour, alignment, opacity and shadow
are `LayerNode.Style`, and `ComponentSpec.Traits` still says which a kind has. Properties are what the component
*is*: its words, its value, its options.

### 2. Properties

A `PropertySpec` has:
- `key`: stable; also its JSON key on the node;
- `type`: one of
  - `text`;
  - `texts`: a list of words, such as segments or options;
  - `items`: a list of a title and a symbol, for the tab bar;
  - `bool`;
  - `number(range, step)`;
  - `fraction`: 0 to 1;
  - `index(into: key)`: a position in another property's list;
  - `symbol`;
  - `shape`;
  - `image`;
  - `choice([String])`: a fixed set of words, such as button looks;
- `default`;
- `label`: its name in the Format panel;
- `modelDescription`: what a model is told about it;
- `outline`: how it is written in the outline (§5);
- whether voice may set it.

The seven content fields there are today become properties of the kinds that use them:
- `text` for title, body, text, button, text field and sticky note;
- `symbol`; `shape`; `imageID`;
- `isOn` for toggle, checkbox, radio and filled shapes;
- `value` for progress;
- `buttonLook` for button.

The traits `onState`, `value` and `buttonLooks` are then read from properties, and are removed from `Traits` once
nothing reads them.

**Storage.** `LayerNode.Content` holds the values in a small keyed store. Typed accessors keep their names
(`content.text`, `content.isOn`), so existing call sites keep compiling.

The coding writes every property as a flat key on the node, under the same names and with the same omissions as
today: `text` left out when empty, `isOn` written only when false. So a version 4 file reads and writes byte for
byte as it does now, and the version stays 4. A new kind's properties are new flat keys. An older build keeps them
in `UnknownKeys`, or keeps the whole node as an `UnreadChild` because it doesn't know the kind.

A test checks that no property key collides with a node key (`kind`, `frame`, `style` and so on).

**Validation.** The validator checks properties generically:
- numbers are clamped to their range;
- an index is kept within its list;
- a list is never empty, and is cut at a maximum length the property declares;
- an unknown symbol name falls back as `SystemSymbol.resolve` does now.

The per-kind checks that remain (minimum font size, minimum control height) move into the entry as
`minimumFontSize` and `minimumHeight`.

### 3. Recipes

A `Recipe` is a small tree of SwiftUI views and modifiers, held as data in `Layer/Components/`. Each recipe node is
a view type with its arguments and a list of modifiers.

**View types**: the ones Layer writes today, plus what the six new kinds need:
- Text and Image (a system name, an asset or a placeholder);
- Button (label, look), TextField, Toggle, Divider;
- ProgressView and the drawn controls (checkbox, radio);
- the shapes (RoundedRectangle, Capsule, Circle and the rest);
- Picker (segmented or menu), Slider, Stepper;
- Label and LabeledContent;
- HStack and VStack for leaves made of parts, plus Spacer;
- TabBar.

**Arguments** bind to:
- a property (`.property("segments")`);
- the node's resolved style (`.style(.tint)`);
- a token (`.token(\.cornerRadii.medium)`);
- a literal.

**Modifiers**: font, fontWeight, foregroundStyle, multilineTextAlignment, lineLimit, tint, buttonStyle,
pickerStyle, labelsHidden, padding, background, clipShape, aspectRatio, and the border, shadow, opacity and
rotation that `finish` and `turn` write today.

**Two interpreters read every recipe:**
- **The canvas** (`Layer/Canvas/RecipeView.swift`) draws each view type once. Control types draw Layer's
  stand-ins: the drawn toggle capsule, checkbox, radio and progress bar of `PhoneScreenView.swift:67-205` move into
  it unchanged. New view types get new stand-ins in the same palette (§6). Every kind that uses a view type gets
  the same drawing. The next project can switch a view type to a native control in this one place.
- **The printer** (`Layer/Code/RecipePrinter.swift`) writes the SwiftUI source for a leaf's body. The three writers
  keep their own placement and frame logic: `inferredLeaf`'s fill and centring, `positionedLeaf`'s offsets,
  `laidOutLeaf`'s `sizingFrames`. They ask the printer for the body, then add `finish` and `turn` as now. The inline
  title, body, text, divider and sticky note code in each of the three switches becomes one recipe each.

Both interpreters switch exhaustively over the view types, so a new view type doesn't compile until both handle
it.

What may differ between the two is how a view type looks, never what it holds. They agree on structure, words,
values, frame and the style values applied. A test builds every kind with non-default properties, walks its recipe
through both interpreters, and checks that every view and argument reached both.

The canvas keeps its performance shape:
- `NodeView` and its relatives stay `Equatable`;
- a node's recipe is resolved when its view is built, never per frame;
- the build counters stay as the tests pin them.

### 4. Natural sizes

`NaturalSizing` replaces the per-kind switches in `NaturalSize`. It has these cases:
- `.measuredText`: title, body, text and sticky note;
- `.labelPlus(padding:height:)`: button;
- `.widthOffered(height:)`: text field, divider, progress, image and most new kinds;
- `.fixed(CGSize)`: toggle, checkbox, radio, avatar, symbol and shape.

It also carries `keepsItsShape`. The numbers move from `NaturalSize.swift:53-73` into the entries unchanged; the
image's natural 333 × 200 stays distinct from its new size of 333 × 120, as today.

`LayoutEngine`'s word-too-wide inset (:450-454) becomes a field too.

**Aspect ratio.** The image gains an `aspect` property: none, square, 4:3, 16:9 or 3:4. When it is set and the
width is fill or fit, the layout engine sets the height from the width. The export writes
`.aspectRatio(<ratio>, contentMode: .fill)`. With `aspect` none, nothing changes. Blocks use it for gallery
squares, and generation may use it for hero images (§10).

### 5. The outline and the canvas picture

The outline keeps its form: one line per leaf, `kind: words [looks]`, containers indented beneath. What changes is
where the reading of a line comes from.

- **Kind names** still come from `writtenNames`, now including blocks (§7).
- **Words** fill the kind's first text property, as today.
  - A `texts` property is written as words separated by ` / `: `segmented control: Day / Week / Month`.
  - An `items` property is written the same way, each item a title with its symbol in brackets:
    `tab bar: Home (house) / Search (magnifyingglass) / Profile (person)`.
- **Looks** are read by asking each of the kind's properties and style traits whether a word is theirs:
  - `on`/`off` for a bool;
  - `40%` for a fraction;
  - `value 3`, `from 1 to 10` for a number;
  - `selected Week` for an index;
  - `filled`, `bordered`, `plain` for the button look;
  - `square`, `16:9` for an image's aspect;
  - `bold` and `text grey` for style, as now.

  `LookWords` keeps its role and its `Look.withoutNumbers` rule for model-written outlines, but builds its tables
  from the entries.
- **The canvas picture** (`CanvasPicture+Capture.swift`) writes each node with the same words and looks, from the
  same tables. The hard-coded sets at :120-127 go. What the picture writes, the outline reads back to the same
  node (a round-trip test checks every kind).

The ` / ` separator and the look words above are my proposal. The builder may change them after measuring what the
models write. Two rules hold whatever is chosen: one line per leaf, and `|` keeps its meaning as the separator of
a one-line row.

### 6. The six new components

Each one is non-sketchable: `isAskedForOnScreens: false`, no shape rule, no `sketchHint`. On the canvas each is
drawn in Layer's current palette and shaped like its iOS control. Sizes are on the standard phone.

| Kind | Properties | Recipe (export) | Canvas stand-in | Natural size |
|---|---|---|---|---|
| Segmented control | `segments` texts (Day / Week / Month), `selection` index (0) | `Picker` with a `Text(…).tag(i)` per segment, `.pickerStyle(.segmented)`, `.labelsHidden()` | a grey track with equal segments, the chosen one a white pill with a soft shadow | width offered × 32 |
| Slider | `value` number (0.5), `minimum` (0), `maximum` (1), `step` (none) | `Slider(value: .constant(v), in: min...max)` | a thin track, tinted up to the value, a white knob with a shadow | width offered × 28 |
| Stepper | `text` ("Guests"), `value` number (2), `minimum` (0), `maximum` (10), `step` (1) | `Stepper("Guests: 2", value: .constant(2), in: 0...10)` | the label leading, a grey capsule with − and + trailing | width offered × 32 |
| Picker menu | `text` ("Sort by"), `options` texts (Newest / Oldest / Price), `selection` index (0) | `Picker("Sort by", selection: .constant(0)) { … }.pickerStyle(.menu)` | the label leading, the chosen option and `chevron.up.chevron.down` trailing in the tint | width offered × 44 |
| List row | `symbol` (optional), `text` ("Notifications"), `detail` text (optional), `accessory` choice: chevron, none (chevron) | an `HStack` of `Label` (or `Text`), `Spacer`, the detail in `.secondary`, `chevron.right` in `.tertiary` | the same parts, drawn | width offered × 44 |
| Tab bar | `items` (Home house / Search magnifyingglass / Profile person), `selection` index (0) | see below | a bar across the bottom with each item's symbol over its title; the chosen one tinted | width offered × 56 |

**The tab bar** may only be a child of a screen root, and is always pinned to the bottom (§8), on a free root as
well as a laid-out one. The validator moves one found anywhere else to the end of its screen's root and pins it.

**A screen holds at most one tab bar.**
- Asking for a second one by voice, typed edit, Siri or the Library adds nothing. It selects the existing bar and
  says so. Voice says, for example, "S1 already has a tab bar, E7; change its items instead."
- When a file, a model's outline or an A2UI import brings a second one, the validator adds its items to the first
  bar's, up to five, and removes it. No words are lost unless the five are full, and a diagnostic names any item
  dropped.

The export writes the screen as a `TabView(selection:)`:
- the screen's other content is the chosen tab;
- every other item is a `Text` placeholder;
- each has `.tabItem { Label(title, systemImage: symbol) }`.

The exact code is left to the builder, with one rule: it typechecks (`check-generated-swiftui.sh`).

The other five go anywhere a leaf goes. Each has a Library entry, A2UI mapping (§9), Format panel controls (§11)
and Siri case (§12).

### 7. Blocks

A **block** is a catalogue entry (`BlockSpec`) for a named composition. It has:
- a name, written names, a model description, a Library entry and exposure, as a kind has;
- its own properties, such as a gallery's columns and count;
- a **template**: a function in `Layer/Components/Blocks/<Block>.swift` that builds the block's nodes from its
  properties and the design's tokens, using only catalogue kinds.

**Placing a block** puts down ordinary nodes:
- a container (group or card) holding leaves, every one editable, movable and ungroupable as usual;
- the container is marked `source = .template` with key `block.<name>` (`LayerNode.Source` already has both
  fields), and keeps the block's properties among its content properties.

When the container is selected, the Format panel shows those properties above its layout. Only properties the block
calls **live** can be changed after placing. A gallery's columns change the grid. Its count adds or removes images
at the end, never one that has been edited. The rest are set when the block is placed. Ungrouping the container
drops the mark.

The six blocks are below. Sizes follow the design's tokens. Each is laid out (no free placement inside), so it
reflows across devices like any laid-out container.

| Block | What it places | Properties (live ones marked) |
|---|---|---|
| Image gallery | a grid of square images filling the width, gaps from the small rhythm step | `columns` 2–4 (3, live), `count` 1–24 (6, live), `aspect` (square) |
| Profile header | a centred column: an 88 pt avatar, the name as a title, a one- or two-line bio (body, secondary), and optionally a row of a filled and a bordered button | `actions` bool (true) |
| List section | a short header text (secondary), then a card holding list rows separated by dividers | `header` text, `count` 1–8 (3, live) |
| Stat row | a grid of 2–4 columns, each a bold value over a secondary label, centred | `count` 2–4 (3, live) |
| Empty state | a centred column: a 56 pt symbol in the secondary colour, a title, a body, and optionally a button; it sits in the middle of the room left on the screen | `symbol` ("tray"), `action` bool (true) |
| Bottom action bar | a full-width filled button, optionally with a plain button beside or beneath it; pinned to the bottom (§8) | `secondary` bool (false) |

**In the outline**, a block is written like a container. It opens with its name and optional looks, and the lines
indented beneath it fill its slots in order:

```
image gallery [3 columns, 6]
profile header:
  title: Emma Carter
  body: UX designer in San Francisco.
  button: Follow
  button: Message
```

Words not given keep the block's placeholders. A line that fits no slot is added after the block, inside the same
section. The exact syntax is left to the builder, measured against what the models write, with three rules:
- a block with no lines beneath it is valid;
- slots are filled by kind, in order;
- what the canvas picture writes for a placed block reads back to the same block.

**In the canvas picture**, a container carrying a block mark is written as its block, with its leaves beneath, so
models can talk about "the gallery".

### 8. Pinning and alignment

**Pinning.** A child of a screen root can carry `pin: bottom`, a new optional node field written as a flat key.

The layout engine lays out the root's other children as now, in the room above the pinned ones. It lays the pinned
children out from the bottom of that room upward, in order, just above the bottom safe area and margin. Pinned
children keep the root's horizontal padding.

**On a free root** (a sketched screen whose children keep their drawn places) a pin is honoured too:
- the pinned child keeps its x and width;
- its y is set so its bottom sits just above the bottom safe area and margin;
- several pinned children stack upward in order, as in a column.

Nothing else on the screen moves, so the sketch keeps its positions. Dragging a pinned child on a free root moves
it sideways only. Dragging it up by more than its own height unpins it, except a tab bar, which always stays
pinned. This keeps the canvas and the export agreeing: on either kind of root, a pinned child is drawn where
`.safeAreaInset` (or the `TabView`) puts it.

Only the tab bar and the bottom action bar pin themselves when placed. Any other root child can be pinned from the
Format panel or by voice ("pin it to the bottom"), on either kind of root. The validator removes `pin` from a node
that isn't a root child.

The export writes the pinned children in `.safeAreaInset(edge: .bottom)` on the screen's content, except the tab
bar, which becomes the `TabView` (§6). An older build doesn't know `pin`; it keeps it in `UnknownKeys` and lays the
node out as an ordinary last child. That loses the pinning, not the content.

**Adding a leaf to a laid-out container.** The one way every add path makes a new node becomes
`LayerNode.standard(kind, in: parent)`. Inside a laid-out parent it takes `defaultSizing`, as the outline and A2UI
already do: fill width for kinds with `fillsWrittenWidth`, fit otherwise. Inside a free parent it keeps today's
fixed size. This covers the Library, voice `addElement`, typed edits and Siri's Add Element.

**Text alignment.** Text in a laid-out container takes its alignment from the container's cross alignment: start
reads leading, centre reads centre, end reads trailing, and fill reads leading. It no longer takes the catalogue's
sketch default.

This covers generated screens (`Outline.leaf`, the A2UI importer) and added leaves. Two cases keep their alignment:
- text drawn with a sketch keeps the alignment its sketch gave it;
- an alignment someone set by hand is never changed.

The profile header and empty state set centre alignment on their columns, so their text centres.

This changes the output of generated screens on purpose. The goldens that move are re-recorded in the same commit,
which says why.

### 9. A2UI

`A2UIMapping` holds, for each kind and block, the component it is exported as and how its properties map to that
component's fields. Both the exporter and the importer read it. The rule stays the same: use a Basic component
wherever one fits, and carry Layer's kind in `@metadata.extensions.layer`.

- Slider → Basic `Slider` (min, max, value, steps). A foreign `Slider` now imports as a slider, not a progress
  bar.
- Segmented control and picker menu → Basic `ChoicePicker`, mutuallyExclusive, with `options` and `value`, and the
  Layer kind in metadata. A foreign `ChoicePicker` without that metadata imports as it does today.
- Stepper → a new Layer component `LayerStepper` (label, value, min, max, step).
- List row → a Basic `Row` of `Icon`, `Text`, `Text` and `Icon`, carrying the Layer kind, so other renderers show a
  row and Layer reads it back as one leaf.
- Tab bar → a new Layer component `LayerTabBar` (items of title and symbol, selection). A foreign `Tabs` imports as
  its first tab's content, as now, plus a pinned tab bar made from the tabs' titles.
- A block → its components as placed, with `block` and its properties in the container's metadata, so Layer reads
  it back as a block and other renderers see plain components.

The two new Layer components join `LayerCatalog` with schemas made from their property specs rather than written by
hand. The eight existing hand-written schemas may move to the same source if their output is unchanged.

### 10. Generation

**The screen prompt** (`ScreenPrompt`) builds its kinds list, looks sentence and per-kind hints from the entries
whose exposure includes it:
- the full (hosted) prompt includes all six new kinds and all six blocks;
- the compact (on-device) prompt includes what fits under its 4,000-character bar, chosen by measuring, with the
  image gallery and profile header first because the user's case needs them.

The rules move to the blocks where they fit: "a profile starts with a profile header", "a gallery is an image
gallery", "an empty screen is an empty state", "the main action of a long screen goes in a bottom action bar". One
of the hard-coded examples is replaced by one that uses a block.

**The A2UI prompt** gains the new Basic and Layer components in its list. Blocks aren't in A2UI, so the models
write their parts out, and the importer keeps them as plain components.

**`withOnePrimaryAction`** counts a bottom action bar's button as the screen's primary action.

### 11. The Format panel and the Library

**The Format panel** builds a section from the node's properties, one control per property type:
- a text field for `text`;
- an editable list (rows of fields, add and remove) for `texts` and `items`;
- a toggle for `bool`;
- a stepper with a number field for `number`;
- a slider for `fraction`;
- a menu of the list's words for `index`;
- a segmented picker for `choice`;
- the Library's icon search for `symbol`.

The on/off, progress and button-look controls there today are the same controls, now reached through properties.
Their place and labels don't change. A block container shows its block's live properties, then the container's
usual layout section. A root child shows a "Pin to bottom" switch.

**The Library's** Components tab lists kinds from their `library` entries, with the same sections, keywords,
variants and order as today's hard-coded list, plus the six new kinds. A Blocks section lists the six blocks.
Dropping a block places it with its defaults. Dropping one on a laid-out screen puts it where it lands in the
column. The bottom action bar and tab bar pin themselves.

### 12. Siri and voice

**Siri.**
- `ElementKindChoice` stays a hand-written `AppEnum`, as App Intents requires, and gains the six new kinds.
- A test fails if its cases, display names or conversions disagree with the catalogue entries whose exposure
  includes Siri. The silent `.text` fallback becomes a test failure instead.
- The kind and look lists in `AddElementIntent` and `BuildScreenIntent` descriptions get the same kind of test.
- `BuildScreenIntent` reads written screens through the outline, so it reads blocks too. Its description still
  lists only kinds; blocks are a non-goal for Siri.

**Voice: no new tools.** A new tool costs tokens on the on-device model.
- `addElement` takes a kind or a block name. "Add an image gallery below the profile" is one call. A block's
  properties come as look words: `look: "2 columns, 8"`.
- `setText` sets a kind's first text property. For a `texts` or `items` property, the words are separated by
  ` / `.
- `styleElement` sets numbers, fractions, indices, choices, aspect and pin through the look words of §5:
  `value 3`, `selected Week`, `square`, `pin bottom`.

**Where voice's lists come from.**
- The `@Guide` kind list on `addElement` stays a literal for the on-device model. A test checks it against the
  entries whose exposure includes on-device voice.
- Hosted voice is told every kind and block. If `@Guide` text can't differ between the two, the builder makes the
  hosted tool description from the catalogue at run time. That is the builder's choice, under the same test.
- The refusal message ("I can't add …") is built from the catalogue.
- The repeat guard and the five-call stop treat a block placement as one change.

The on-device voice profile is re-measured natively. If the new names push it over 3,400 tokens, the on-device list
drops blocks before kinds, keeping the image gallery.

## My calls (correct any of them)

1. **One file per kind and per block**, under `Layer/Components/Kinds/` and `Layer/Components/Blocks/`. The
   exhaustive switch stays in `Catalogue.swift`.
2. **Style stays apart from properties.** Properties are what a component holds; style is how it looks. The design
   system project will work on style.
3. **Properties are stored in a keyed store with typed accessors**, written as today's flat keys. The file stays
   version 4, with no migration. The alternative, a typed field on every node for every new property, is the
   pattern the overview report criticised.
4. **The canvas keeps its look.** Recipes draw through stand-ins, and the 16 kinds draw pixel for pixel as now. New
   kinds are drawn in the same palette, shaped like their iOS controls.
5. **Recipes are data**, with one canvas interpreter and one printer, each switching exhaustively over view types.
6. **The six blocks**: image gallery, profile header, list section, stat row, empty state, bottom action bar.
7. **Blocks place ordinary nodes**, marked with `source = .template` and `block.<name>`. Only the properties
   marked live can be changed after placing, and ungrouping drops the mark.
8. **Block templates are Swift functions** building nodes, not outline snippets: they can use tokens and are
   simple to test.
9. **Pinning to the bottom** is a new `pin` field, honoured only for children of a screen root. It is exported as
   `.safeAreaInset(edge: .bottom)`, and as a `TabView` for the tab bar.
10. **Images gain an aspect property**, honoured by the layout engine and exported as `.aspectRatio`.
11. **The alignment fix covers generated screens too**, not only added leaves, because the user's screenshot was a
    generated screen. Generated-screen goldens are re-recorded deliberately.
12. **A tab bar lives only in a screen root**, one per screen, always pinned.
13. **A2UI**: Basic `Slider` and `ChoicePicker` where they fit; Layer components for the stepper and tab bar; the
    list row as a Basic `Row` carrying the Layer kind. A foreign `Slider` now imports as a slider, and a foreign
    `Tabs` gains a tab bar.
14. **No new voice tools.** `addElement` takes blocks, `setText` takes ` / `-separated lists, and `styleElement`
    sets the rest through look words.
15. **Siri gains the six kinds but not blocks.**
16. **On-device exposure is chosen by measuring**, keeping the image gallery and profile header first in the screen
    prompt and the image gallery in voice.
17. **The outline words** (` / ` lists, `selected Week`, `value 3`, block openers) are my proposal, and the builder
    may change them after measuring.
18. **Pins work on free roots too.** Only the pinned child's y is set and nothing else moves, so a tab bar or bottom
    action bar can go on a sketched screen without rearranging it, and the canvas still matches the export. (Raised
    by the builder check.)
19. **A second tab bar is refused when asked for and merged when a file or model brings one**, so the "at most one"
    rule never loses words silently. (Raised by the builder check.)

## Edge cases

- **A block's leaves edited, then a live property changed.** Count shrinks only by removing untouched leaves from
  the end. If too few are untouched, it removes what it can and the panel shows the count it reached.
- **A block's container restructured** (a child moved out, its layout changed by hand). The mark stays while the
  container exists. Live properties that no longer make sense, such as columns on a container that is no longer a
  grid, are hidden.
- **Several pinned children.** They stack upward in order: a bottom action bar above a tab bar.
- **A pinned child, a tab bar or a bottom action bar on a free root.** Honoured, as §8 describes: only the pinned
  child's y is set, and nothing else moves. A free screen with a tab bar still exports as a `TabView` with the free
  content as the chosen tab.
- **A second tab bar.** Refused when a person asks for it; merged into the first when a file or model brings it
  (§6).
- **A screen reflowed to another device** (`DeviceReflow`). Pins and aspects carry over. A gallery's columns stay
  as set.
- **An index past the end of its list** after words are removed: clamped to the last.
- **An empty list** from a model or a file: the property's default.
- **A model writing a block for the on-device prompt that doesn't list it.** The outline reads every block whatever
  the prompt listed, so it works.
- **Old A2UI exports** without the new metadata still import as they do today.
- **Exact (absolute) export** of a pinned child writes its frame as laid out, like any node.

## Verification

1. **No change for the 16 kinds.** Before the two fixes land, `ComponentKinds.txt`, the code goldens, the
   `NodeViewTests` pixel tests, `DesignLayout-*.json` and the build counters all pass unchanged. A version 4 design
   saved before and after the move is byte-identical.
2. **The fixes, deliberately.** The goldens that move are re-recorded with a note naming the fix. A test reproduces
   the screenshot: add an image and a body to a generated profile screen. The image is 353 wide and the body is
   leading-aligned in a start-aligned column.
3. **Coverage.**
   - Every kind and block, built with non-default properties, round-trips through the outline picture and the
     outline reader, and through A2UI export and import, unchanged.
   - Every view type is drawn by the canvas and printed by the printer.
   - Every property type has a Format panel control, an outline form and a validator rule.
4. **Literals.** Tests compare `ElementKindChoice`, the intent descriptions and the on-device `@Guide` list with the
   catalogue.
5. **Generated code.** `GeneratedCodeExportTests` plus `scripts/check-generated-swiftui.sh` typecheck every kind and
   every block, including a screen with a tab bar and a bottom action bar. A new code golden holds one screen with
   all six kinds and one with all six blocks.
6. **Canvas.** Pixel tests for each new stand-in: the chosen segment, the slider's fill to its value, the stepper's
   two halves, the picker's chevrons, the list row's chevron, and the tab bar's tinted item.
7. **Budgets.**
   - The compact screen prompt stays under 4,000 characters.
   - The on-device voice profile stays at or under 3,400 tokens, measured natively.
   - The layout update p95 stays under 16 ms on the structure benchmark.
   - The large-design drag frame shows no regression beyond noise.
8. **Generation, measured.**
   - Re-run `Tools/ScreenBenchmarkHarness/run.sh 3` and read the screens, as the generation-prompt notes require.
   - Run the hosted bake-off on the eight prompts used on 2026-11-25, plus "a profile screen with an image gallery
     below".
   - The gallery prompt must give a grid gallery, hosted and on-device.
9. **Voice, live.** With LM Studio, "add an image gallery below the profile" on the user's profile screen gives a
   3 × 2 gallery that fills the width, in one call.
10. **Device checks for the user**, written into the final report: the six kinds and six blocks on the iPad and on
    an iPhone-sized window, generated and added by voice.

## Left to the builder

- Exactly which recipe view types and modifiers there are, beyond those named in §3.
- The exact drawings of the new stand-ins, within §6: the palette, the iOS proportions and the sizes given.
- The exact code written for the list row and the tab bar, within §6's rules.
- The outline syntax details in §5 and §7, measured.
- Whether the eight existing Layer A2UI schemas move to the property-made source.
- How the hosted `addElement` description is made, within §12's test.
- The Format panel's layout for lists and items.
- Which blocks and kinds the on-device prompts list, by measuring against the budgets.

## How the work is split (for the plans)

1. **Properties.** `PropertySpec`, the keyed content store with typed accessors and flat-key coding, and generic
   validation. Then the outline reader and canvas picture, look words, Format panel and A2UI mapping all move onto
   properties, for the 16 kinds. Nothing visible changes and every golden is unchanged.
2. **Recipes.** `Recipe`, the canvas interpreter, the printer, and the three code writers moved onto the printer.
   `NaturalSizing`, Library entries from the catalogue, one file per kind, and the Siri and voice literal tests are
   all done here too. Every golden is unchanged.
3. **Form.** Pinning, image aspect, the add-path sizing fix and the alignment fix, with the deliberate golden
   re-records.
4. **The six components**, each across every surface, with stand-ins, pixel tests, typechecked code and A2UI.
5. **Blocks.** `BlockSpec`, templates, placement and live properties, the outline and canvas picture, voice, the
   Library, the Format panel and A2UI metadata.
6. **Generation and measuring.** The screen and A2UI prompts, the benchmark harness, the hosted bake-off, on-device
   budgets measured natively, the live voice check, the performance check, then the final report and device
   checklist.

Plans 1 and 2 must land in order. Plan 3 can start once plan 1 is in. Plan 4 needs plan 2, and plan 5 needs plans 3
and 4. Merge to main only when all six are green, then run the full UI suite once.
