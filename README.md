# Layer

Sketch a phone screen with Apple Pencil and Layer turns it into a real design, then into SwiftUI code.

Layer is a freeform canvas for iPad and iPhone. Draw a tall rectangle and it becomes an iPhone frame. A zigzag at the top becomes a title. A box with a cross becomes an image, stacked lines become body text, and a rounded bar becomes a button. Everything stays editable, and every screen has its SwiftUI source a tap away.

To learn how each feature works and why it is built that way, read the [Layer wiki](https://github.com/AngKS/Layer/wiki). It also has a short video of each main flow and a log of the decisions made while Layer was built.

![Sketching with the Magic Pen: a box with a cross is being read as an image](docs/screenshots/sketching.jpg)

## Features

- **Magic Pen.** A pen in the PencilKit palette whose strokes are read as interface elements. The rest of the palette is there too: the pens draw ordinary ink, the eraser rubs it out, and the lasso selects whatever it is drawn round.
- **Apple Intelligence first.** Built-in shape rules settle clear sketches instantly. On the close calls, such as a rounded box that could be a button or a text field, the on-device model decides from what else is on the screen. Without Apple Intelligence the rules decide everything, so Layer works on any iPad or iPhone.
- **A real canvas.** Pinch to zoom, pan, lock the canvas, zoom to fit. Hold the zoom percentage and drag, or hover the Apple Pencil Pro over it, squeeze and roll the barrel, to step through zoom stops (10% to 400%); tap it for the menu. Frames, elements and drawings can be selected, moved and resized, with snapping and spacing guides. A drawing is a layer like any element: it can be named, locked, hidden, copied and arranged.
- **Add things directly.** Text, device frames (iPhone, iPhone Pro Max, iPhone SE, iPad), sticky notes, SF Symbols and images.
- **Freeform-style objects.** A bar above the selection duplicates, locks and reorders it (⌘D, ⌘L, ⌘], ⌘[). Dragged things snap to smart guides or the grid. Layers can be named, hidden and locked. A selected screen's bar takes a typed change to the screen and everything on it ("make the buttons rounded"), applied straight away as one undo step; hold the field to say it instead. A selected drawing gets a prompt instead: type what it should be ("a button saying Sign up"), or just tap the sparkle and let the model decide. A selected element turns by the knob below it, a two-finger twist or the Format panel's Rotation field, alone or several together, and the generated code turns too.
- **Taps add, groups nest.** A tap adds a thing to the selection, a tap on one already selected takes it out, and a tap on empty canvas clears it. Several things can be grouped (Group in the selection popover or the Format panel, ⌥⌘G), and Ungroup lets them go. A group moves, turns, resizes in proportion, locks, hides, copies and deletes as one thing, and a double-tap goes into it to the thing under your finger, one level per tap.
- **Arranging.** Bring to Front, Bring Forward, Send Backward and Send to Back, from the selection's Arrange menu, the Format panel or the keyboard, for one thing or several.
- **Layers panel as a tree.** Groups show as rows that open to their contents. Press and hold a row, then drag it to reorder, into an open group, out of one, or onto a closed group's row to put it inside.
- **Several things at once.** Draw a loop with the palette's lasso and everything it goes round is selected together: elements, drawings and whole screens. Without the lasso, rest a finger on the canvas and drag out a box, or hold one thing and tap others with another finger, as in Freeform. Several things move together, are lined up with one another or spaced evenly, and are copied, locked and deleted as one step.
- **Format panel.** Position, size, fill, border, shadow, corner radius, opacity, alignment and type for the selection, plus arranging and aligning it on its screen. With several things selected, a setting is changed for every one of them that has it. A selected screen can preview Light or Dark Mode. Look words can bind colour, spacing, radius and Dynamic Type to the board's design tokens, and can set a control to disabled, selected or error.
- **Components, preview and voice batches.** A selection can be saved as a reusable component; instances keep their own text, symbol, picture and on/off overrides. Preview follows a tap that pushes a screen, presents a sheet or dismisses. Voice and hosted models can send `batchEdit` to apply several screen and element changes as one undo step.
- **Board menu.** Tap the board's name to rename it. Tabs below hold the canvas, Magic Pen and code settings, and converting or discarding a Magic Pen sketch by hand; the icon in the name field shows where the file stands with iCloud.
- **More Magic Pen shapes.** A small pill becomes a toggle, on or off by which end its knob is drawn at, and a small circle an avatar. A tiny square becomes a checkbox (ticked if you draw a tick or an X in it), a tiny circle a radio button (selected by a dot), and a long, thin box a progress bar filled as far as you shade it. Beside the screens, a box becomes a sticky note and a squiggle becomes text.
- **Tidy sketched layout.** A box drawn half the screen wide becomes one of two columns, so two buttons side by side stay side by side, and the second button on a screen is outlined. Text drawn against the leading edge is leading-aligned, a title's size follows how tall it was drawn, text beside a checkbox starts after it, and gaps to the element above snap to 8, 12, 16, 24 or 32 points. In the code, elements side by side become an `HStack`.
- **SwiftUI code.** The Layers panel's Code tab shows each screen as SwiftUI, ready to copy or share. The code can be a stack or use exact positions, end with a `#Preview`, and use the title as a navigation title. Every screen can be shared as files at once.
- **Automation.** Everything on the canvas can also be done through Siri and Shortcuts actions: adding and styling every kind of element, building whole screens from a description, moving screens and elements, canvas settings and view, reading the layout back as JSON, and drawing strokes with the Magic Pen or ordinary pens. See [docs/automation.md](docs/automation.md). On a Mac, `Tools/LayerMCP` inspects a `.layer` bundle, applies `batchEdit`, and prints SwiftUI.
- **Documents and iCloud.** Designs are documents in Files and iCloud Drive. A design's file is named after its board, the document browser shows a thumbnail of each board, and versions edited on two devices at once are both kept.
- **Any window size.** In a narrow window the tools fold into a menu, the panels become sheets and the palette can be tucked away.

![The Format panel for a selected button](docs/screenshots/format-panel.jpg)

![The generated SwiftUI for a screen](docs/screenshots/code-panel.jpg)

## Requirements

- iPadOS 27 or iOS 27 or later
- Xcode 27.2 or later to build
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Apple Intelligence is optional

## Building

The Xcode project is generated from `project.yml`, so regenerate it after adding or removing files:

```sh
xcodegen generate
open Layer.xcodeproj
```

Run the tests in a simulator:

```sh
xcodebuild -project Layer.xcodeproj -scheme Layer -skipPackagePluginValidation \
  -destination "platform=iOS Simulator,name=<an iPad simulator>" test
```

The official A2UI Swift package generates code with a build-tool plugin. Xcode asks once to
"Trust & Enable" it; `xcodebuild` needs `-skipPackagePluginValidation` instead.

The UI tests expect a landscape iPad simulator with the app's window full screen.

There are two test plans. `Layer` (the default) runs everything. `CI` runs the unit tests
only and skips `SiriIntentsLiveTests`, which drives the document browser and is flaky on
fresh simulators. Choose it with `-testPlan CI`.

## TestFlight

Xcode Cloud builds every push to `main`, archives it and sends it to TestFlight internal
testers. `ci_scripts/ci_post_xcodebuild.sh` fills in each build's "What to Test" notes from
the latest commit messages. Xcode Cloud sets the build number itself.

## Project layout

| Folder | What's in it |
| --- | --- |
| `Layer/A2UI` | A2UI import, export and the Layer catalogue mapping |
| `Layer/App` | The app, its document scene and the per-design model |
| `Layer/Canvas` | The canvas: PencilKit ink, screens, selection, effects |
| `Layer/Chrome` | Top bar, panels, zoom and undo controls, share menu |
| `Layer/Code` | The SwiftUI code generator and its syntax colouring |
| `Layer/Components` | The catalogue: one entry per kind of element, with its names, sizes, look and settings |
| `Layer/Debug` | Demo scripts, sketch benchmarks and a scripted language model |
| `Layer/Document` | The `.layer` package format, file naming and iCloud |
| `Layer/Intents` | Siri and Shortcuts actions |
| `Layer/Model` | The design store, undo, grouping and layers-panel rows |
| `Layer/Providers` | Hosted model clients, API keys and the chosen model |
| `Layer/Sketch` | Reading sketches: shape analysis, rules, Apple Intelligence |
| `Layer/Tree` | Screens, nodes, layout, the design tree and its rules |
| `Layer/Voice` | Voice mode, dictation and the on-canvas voice tools |
| `LayerThumbnails` | Quick Look extension that draws thumbnails for Files |
| `LayerTests`, `LayerUITests` | Unit tests and end-to-end UI tests |
| `Tools/LayerMCP` | Stdio MCP server that inspects, edits and prints SwiftUI from `.layer` bundles |

## Adding another model provider

Apple Intelligence is the built-in provider. To add a hosted model, write a type that conforms to `SketchInterpreter` in `Layer/Sketch/SketchInterpreter.swift` and add it to `SketchProvider.all`. Providers that need an API key set `needsAPIKey`. `makeInterpreter` is called with `nil`; hosted interpreters read the key from `APIKeyStore`.
