# Layer: App Store Connect listing kit

Source: `AngKS/Layer` on `main` (README, `Design/AppIcon`, `docs/screenshots`, `Layer/Info.plist`, `Layer/Layer.entitlements`, `Layer/PrivacyInfo.xcprivacy`, `Layer/Providers`).

Items marked **Confirm** need a decision or check in App Store Connect.

## 1. App Name (max 30)

Layer: Sketch to SwiftUI
(Alternative: Layer: Pencil to SwiftUI)

## 2. Subtitle (max 30)

Draw iPhone UI, get the code
(Alternative: Sketch iPhone screens in SwiftUI)

## 3. Promotional Text (max 170)

Sketch an iPhone screen with Apple Pencil. Layer turns it into an editable design and clean SwiftUI, with tokens, Dark Mode, components and tap-through flows.

## 4. Description (max 4,000)

Sketch a phone screen with Apple Pencil. Layer turns it into a real design, then into SwiftUI code.

Layer is a freeform canvas for iPad and iPhone. Draw a tall rectangle and it becomes an iPhone frame. A zigzag at the top becomes a title. A box with a cross becomes an image, stacked lines become body text, and a rounded bar becomes a button. Everything stays editable, and every screen has its SwiftUI source a tap away.

SKETCH WITH THE MAGIC PEN
Pick the Magic Pen from the PencilKit palette and draw. Your strokes are read as interface elements.
- Rules settle clear sketches instantly.
- On close calls, like a rounded box that could be a button or a text field, Apple Intelligence decides from what else is on the screen.
- No Apple Intelligence? The rules decide everything, so Layer works on any iPad or iPhone.
- More shapes: a small pill becomes a toggle, a small circle an avatar, a tiny square a checkbox, a tiny circle a radio button, and a long thin box a progress bar.
- Sketched layouts come out tidy. Half-width boxes become columns, gaps snap to 8, 12, 16, 24 or 32 points, and side-by-side elements become an HStack.

A REAL CANVAS
- Pinch to zoom, pan, lock the canvas and zoom to fit, from 10% to 400%.
- Select, move, resize, rotate, group, lock, hide and arrange frames, elements and drawings.
- Dragged things snap to smart guides or the grid.
- Select several things with the lasso, a finger-drag box, or by holding one and tapping others. Line them up or space them evenly.
- The Layers panel shows groups as a tree you can drag to reorder.
- Add text, device frames (iPhone, iPhone Pro Max, iPhone SE, iPad), sticky notes, SF Symbols and images.

DESIGN TOKENS, LIGHT AND DARK
- Bind color, surface, spacing, radius and Dynamic Type text styles to your board's design tokens.
- Tokens hold adaptive light and dark pairs.
- Preview any screen in Light or Dark Mode.
- The generated code uses your token names, Dynamic Type fonts and the color scheme you chose.

REUSABLE COMPONENTS
Save a selection as a component and reuse it across screens. Each instance keeps its own text, symbol, picture and on/off state. Components come out of the code as their own SwiftUI views.

WIRE FLOWS AND TAP TO TEST
Give a button a tap that pushes a screen, presents a sheet or dismisses. Switch to Preview and tap through the flow like a real app. The SwiftUI comes out with NavigationLink, .sheet and dismiss() already wired.

CONTROL STATES
Set a control to disabled, selected or error. You see it on the canvas, and the code carries it.

EDIT BY TYPING OR TALKING
Select a screen and type a change like "make the buttons rounded", or say it. Select a drawing and describe what it should be, like "a button saying Sign up", or tap the sparkle and let the model decide. Voice and AI edits that touch several things land as one undo step.

REAL SWIFTUI
The Code tab shows each screen as SwiftUI, ready to copy or share. Choose a stack layout or exact positions, add a #Preview, and use the title as a navigation title. Share every screen as files at once.

AUTOMATION
Everything on the canvas can also be done through Siri and Shortcuts. On a Mac, the LayerMCP tool inspects a .layer design, applies batch edits and prints its SwiftUI.

YOUR DESIGNS, YOUR FILES
Designs are .layer documents in Files and iCloud Drive, with a thumbnail for each board. If two devices edit the same design at once, both versions are kept.

Bring your own model if you like. Apple Intelligence is built in, and you can connect Anthropic, OpenAI, or LM Studio on your own computer.

Requires iPadOS 27 or iOS 27 or later. Apple Pencil recommended on iPad.

## 5. Keywords (max 100)

wireframe,ui,design,mockup,prototype,swiftui,pencil,draw,canvas,code,layout,dark,mode,flow,app

## 6. What's New

Welcome to Layer.
- Sketch iPhone screens with the Magic Pen and watch them become editable designs.
- Design with tokens, adaptive Light and Dark Mode, and Dynamic Type text styles.
- Save reusable components and override text, symbols, pictures and toggles per instance.
- Wire push, sheet and dismiss taps, then tap through your flow in Preview.
- Show controls as disabled, selected or error.
- Copy clean SwiftUI for every screen, with components, tokens and navigation included.
- Keep designs in Files and iCloud Drive.

## 7. Categories, age rating, privacy

- Primary category: Graphics & Design. Secondary category: Developer Tools.
- Age rating: Likely 4+ (**Confirm** in App Store Connect).
- Devices: iPad and iPhone, so the listing needs iPhone screenshots as well as iPad ones (**Confirm** the sizes App Store Connect asks for).
- Privacy: `PrivacyInfo.xcprivacy` sets `NSPrivacyTracking` false, `NSPrivacyCollectedDataTypes` empty, UserDefaults `CA92.1` only. **Confirm** iCloud, BYOK hosted model, and Privacy Policy / Support URLs before submission.
