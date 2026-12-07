@testable import Layer
import Testing

@Suite struct ScreenPromptWordingTests {
    private static let brief = "a settings screen for a podcast app"

    @Test func theMeasuredOutlinePromptIsUnchanged() {
        #expect(ScreenPrompt.instructions(.compact, for: Self.brief) == Self.compact)
        #expect(ScreenPrompt.instructions(.full, for: Self.brief) == Self.full)
    }

    @Test func theA2UIPromptIsUnchanged() {
        #expect(A2UIPrompt.instructions(for: Self.brief) == Self.a2ui)
    }

    @Test func theExamplesAreUnchanged() {
        #expect(ScreenPrompt.library.map(\.name) == Self.outlineExamples.map(\.name))
        for (example, pinned) in zip(ScreenPrompt.library, Self.outlineExamples) {
            #expect(example == pinned, "the outline's \(pinned.name) example")
        }
        #expect(A2UIPrompt.library.map(\.name) == Self.a2uiExamples.map(\.name))
        for (example, pinned) in zip(A2UIPrompt.library, Self.a2uiExamples) {
            #expect(example == pinned, "the A2UI \(pinned.name) example")
        }
    }

    private static let outlineExamples: [ScreenPrompt.Example] = [
        ScreenPrompt.Example(
            name: "settings",
            keywords: ["setting", "preference", "notification", "privacy", "option", "toggle", "switch"],
            lines: """
                title: Notifications

                row: text: Push notifications | toggle [on]
                row: text: Daily summary | toggle [off]
                row: text: Mentions only | toggle [on]
                divider
                row: text: Quiet hours | text: 22:00 – 07:00 [right, text grey]

                button: Turn off all notifications [plain]
                """
        ),
        ScreenPrompt.Example(
            name: "product",
            keywords: ["product", "detail", "item", "article", "recipe", "post", "story", "listing", "shop", "store"],
            lines: """
                image
                title: Cast-iron skillet, 26 cm
                body: Pre-seasoned and oven-safe. Ships in two days.

                card:
                  row: text: Size | text: 26 cm [right]
                  row: text: Colour | text: Black [right]

                button: Add to bag
                button: Save for later [plain]
                """
        ),
        ScreenPrompt.Example(
            name: "profile",
            keywords: ["profile", "user", "bio", "follower", "member", "person", "contact"],
            lines: """
                profile header:
                  title: Maya Okafor
                  body: Ceramicist in Lisbon. Small-batch tableware.
                  button: Follow
                  button: Message [bordered]

                text: Recent work [semibold]
                image gallery [3 columns, 6 images]
                """
        ),
        ScreenPrompt.Example(
            name: "form",
            keywords: ["form", "checkout", "payment", "address", "order", "booking", "book", "delivery", "shipping", "edit"],
            lines: """
                title: Delivery address

                text field: Full name
                text field: Street and number
                row:
                  text field: Postcode
                  text field: City
                text field: Phone, for the courier

                row: text: Same address for billing | toggle [on]

                button: Continue to payment
                """
        ),
        ScreenPrompt.Example(
            name: "empty",
            keywords: ["empty", "no ", "nothing", "onboarding", "welcome", "intro", "get started", "permission", "success", "done"],
            lines: """
                empty state:
                  symbol: tray
                  title: No orders yet
                  body: When you buy something, it shows up here with its tracking.
                  button: Browse the shop
                """
        ),
        ScreenPrompt.Example(
            name: "sign in",
            keywords: ["sign in", "sign-in", "log in", "login", "sign up", "sign-up", "register", "password", "account"],
            lines: """
                title: Sign in to Fieldnote
                body: Pick up your notes where you left them.

                text field: Email
                text field: Password
                button: Sign in
                row: button: Forgot password? [plain] | button: Create account [plain]
                """
        ),
        ScreenPrompt.Example(
            name: "browse",
            keywords: ["browse", "discover", "explore", "feed", "shop", "catalog", "search", "trending", "find"],
            lines: """
                title: Recipes

                search header:
                  search field: Search recipes
                  chips: All / Quick / Vegetarian / Baking

                carousel [3 cards]:
                  text: This week's picks
                  text: Miso aubergine
                  body: 25 minutes
                  text: Lemon orzo
                  body: One pot, 20 minutes
                  text: Plum galette
                  body: For the weekend
                """
        ),
    ]

    private static let a2uiExamples: [ScreenPrompt.Example] = [
        ScreenPrompt.Example(
            name: "settings",
            keywords: ["setting", "preference", "notification", "privacy", "option", "toggle", "switch"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["heading","alerts","schedule","turn_off"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## Notifications"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"alerts","component":"Column","children":["push","summary","mentions"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push","component":"Row","justify":"spaceBetween","align":"center","children":["push_label","push_switch"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push_label","component":"Text","text":"Push notifications"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push_switch","component":"LayerToggle","label":"Push notifications","value":true}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary","component":"Row","justify":"spaceBetween","align":"center","children":["summary_label","summary_switch"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary_label","component":"Text","text":"Daily summary"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary_switch","component":"LayerToggle","label":"Daily summary","value":false}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions","component":"Row","justify":"spaceBetween","align":"center","children":["mentions_label","mentions_switch"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions_label","component":"Text","text":"Mentions only"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions_switch","component":"LayerToggle","label":"Mentions only","value":true}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"schedule","component":"LayerListSection","header":"Schedule","count":2,"children":["quiet","sound"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"quiet","component":"LayerListRow","text":"Quiet hours","symbol":"moon","detail":"22:00 – 07:00"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"sound","component":"LayerListRow","text":"Sound","symbol":"speaker.wave.2","detail":"Chime"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"turn_off","component":"Button","child":"turn_off_label","variant":"borderless","action":{"event":{"name":"turnOffAllNotifications"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"turn_off_label","component":"Text","text":"Turn off all notifications"}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "product",
            keywords: ["product", "detail", "item", "article", "recipe", "post", "story", "listing", "shop", "store"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["photo","about","details","actions"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"photo","component":"Image","url":"","description":"A black cast-iron skillet"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"about","component":"Column","children":["name","summary"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"name","component":"Text","text":"## Cast-iron skillet, 26 cm"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary","component":"Text","text":"Pre-seasoned and oven-safe. Ships in two days."}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"details","component":"Card","child":"details_rows"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"details_rows","component":"Column","children":["size","colour"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size","component":"Row","justify":"spaceBetween","align":"center","children":["size_label","size_value"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size_label","component":"Text","text":"Size"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size_value","component":"Text","text":"26 cm"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour","component":"Row","justify":"spaceBetween","align":"center","children":["colour_label","colour_value"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour_label","component":"Text","text":"Colour"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour_value","component":"Text","text":"Black"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"actions","component":"Column","children":["add","save"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"add","component":"Button","child":"add_label","variant":"primary","action":{"event":{"name":"addToBag"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"add_label","component":"Text","text":"Add to bag"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"save","component":"Button","child":"save_label","variant":"borderless","action":{"event":{"name":"saveForLater"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"save_label","component":"Text","text":"Save for later"}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "profile",
            keywords: ["profile", "user", "bio", "follower", "member", "person", "contact"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["person","work"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"person","component":"LayerProfileHeader","children":["name","bio","follow","message"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"name","component":"Text","text":"## Maya Okafor"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"bio","component":"Text","text":"Ceramicist in Lisbon. Small-batch tableware."}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"follow","component":"Button","child":"follow_label","variant":"primary","action":{"event":{"name":"follow"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"follow_label","component":"Text","text":"Follow"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"message","component":"Button","child":"message_label","variant":"default","action":{"event":{"name":"message"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"message_label","component":"Text","text":"Message"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"work","component":"Column","children":["work_heading","work_grid"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"work_heading","component":"Text","text":"Recent work"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"work_grid","component":"LayerImageGallery","columns":3,"count":6}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "form",
            keywords: ["form", "checkout", "payment", "address", "order", "booking", "book", "delivery", "shipping", "edit"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["heading","address","billing","next"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## Delivery address"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"address","component":"Column","children":["full_name","street","town","phone"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"full_name","component":"TextField","label":"Full name","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"street","component":"TextField","label":"Street and number","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"town","component":"Row","children":["postcode","city"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"postcode","component":"TextField","label":"Postcode","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"city","component":"TextField","label":"City","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"phone","component":"TextField","label":"Phone, for the courier","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"billing","component":"Row","justify":"spaceBetween","align":"center","children":["billing_label","billing_switch"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"billing_label","component":"Text","text":"Same address for billing"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"billing_switch","component":"LayerToggle","label":"Same address for billing","value":true}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"next","component":"Button","child":"next_label","variant":"primary","action":{"event":{"name":"continueToPayment"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"next_label","component":"Text","text":"Continue to payment"}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "empty",
            keywords: ["empty", "no ", "nothing", "onboarding", "welcome", "intro", "get started", "permission", "success", "done"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["message","browse"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"message","component":"Column","children":["tray","heading","explanation"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"tray","component":"LayerSymbol","name":"tray"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## No orders yet"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"explanation","component":"Text","text":"When you buy something, it shows up here with its tracking."}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"browse","component":"Button","child":"browse_label","variant":"primary","action":{"event":{"name":"browseTheShop"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"browse_label","component":"Text","text":"Browse the shop"}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "sign in",
            keywords: ["sign in", "sign-in", "log in", "login", "sign up", "sign-up", "register", "password", "account"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["intro","fields","links"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"intro","component":"Column","children":["heading","subtitle"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## Sign in to Fieldnote"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"subtitle","component":"Text","text":"Pick up your notes where you left them."}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"fields","component":"Column","children":["email","password","sign_in"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"email","component":"TextField","label":"Email","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"password","component":"TextField","label":"Password","value":""}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"sign_in","component":"Button","child":"sign_in_label","variant":"primary","action":{"event":{"name":"signIn"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"sign_in_label","component":"Text","text":"Sign in"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"links","component":"Row","justify":"spaceBetween","children":["forgot","create"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"forgot","component":"Button","child":"forgot_label","variant":"borderless","action":{"event":{"name":"resetPassword"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"forgot_label","component":"Text","text":"Forgot password?"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"create","component":"Button","child":"create_label","variant":"borderless","action":{"event":{"name":"createAccount"}}}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"create_label","component":"Text","text":"Create account"}]}}
                """
        ),
        ScreenPrompt.Example(
            name: "browse",
            keywords: ["browse", "discover", "explore", "feed", "shop", "catalog", "search", "trending", "find"],
            lines: """
                {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["heading","finder","picks"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## Recipes"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"finder","component":"LayerSearchHeader","children":["search","filters"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"search","component":"LayerSearchField","label":"Search recipes"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"filters","component":"ChoicePicker","label":"Filter","displayStyle":"chips","variant":"mutuallyExclusive","options":[{"label":"All","value":"all"},{"label":"Quick","value":"quick"},{"label":"Vegetarian","value":"vegetarian"},{"label":"Baking","value":"baking"}],"value":["all"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"picks","component":"LayerCarousel","count":3,"children":["picks_heading","aubergine","aubergine_time","orzo","orzo_time","galette","galette_time"]}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"picks_heading","component":"Text","text":"This week's picks"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"aubergine","component":"Text","text":"Miso aubergine"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"aubergine_time","component":"Text","text":"25 minutes","variant":"caption"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"orzo","component":"Text","text":"Lemon orzo"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"orzo_time","component":"Text","text":"One pot, 20 minutes","variant":"caption"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"galette","component":"Text","text":"Plum galette"}]}}
                {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"galette_time","component":"Text","text":"For the weekend","variant":"caption"}]}}
                """
        ),
    ]

    private static let compact = """
        You design phone app screens for a wireframing tool. Given a description of a screen, write it down.

        Write one line per element, from top to bottom. A line is the element's kind, a colon and its words, then its look in square brackets only when it needs one, such as:
        text field: Card number
        button: Skip [plain]

        Kinds: title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio, progress. Use only the kinds the screen needs.
        - "row:", "card:" or "grid 2:" on a line of its own holds the lines indented two spaces under it. A row puts them side by side, a card groups them on a panel, and a grid sets them in that many columns, such as:
        card:
          text: Arrives Thursday [semibold]
          body: Free delivery to your door.
        - A short row can stay on one line, its elements separated by "|", such as row: text: Wi-Fi | toggle [on]
        - A blank line starts a new section.
        - For a symbol, the words are an SF Symbol name, such as bell or gearshape.
        - Most lines need no look. Looks: any aspect, square, 4:3, 16:9 or 3:4 for an image; filled, bordered or plain for a button; on or off; 40% for a progress bar; bold or semibold; text grey for quieter words; a colour name; left, centre or right.

        Blocks are ready-made parts. Write one on a line of its own, its settings in square brackets, and under it, indented two spaces, lines that give its parts their words, in order:
        - image gallery: a grid of square images filling the width: its columns (2 to 4) and how many images (1 to 24), such as image gallery [3 columns, 6 images]
        - profile header: what a profile opens with: a centred avatar, the name, a short bio and, unless without actions, a Follow and a Message button; under it: title, body, button, button
        - empty state: what a screen with nothing to show says, in the middle of the room left: a symbol, a title, a line of body and, unless without action, a button; under it: symbol, title, body, button

        Write only the lines: no introduction, no explanation, no markdown.

        An example of the form. Write your own content; don't copy it:

        title: Notifications

        row: text: Push notifications | toggle [on]
        row: text: Daily summary | toggle [off]
        row: text: Mentions only | toggle [on]
        divider
        row: text: Quiet hours | text: 22:00 – 07:00 [right, text grey]

        button: Turn off all notifications [plain]

        Rules:
        - Write words for this exact product, not the example's.
        - Shape the screen for its job: settings are rows of text and a toggle, an article starts with an image, a form is fields then one button, a gallery is an image gallery, a profile starts with a profile header, an empty screen is an empty state. Details that belong together, such as a summary or a set of figures, go in a card: or a grid 2:.
        - The main action is one button with no look, so it is filled. Other buttons are [bordered] or [plain].
        - Real, specific words such as "Card number" or "Save address". Never "Placeholder", "Submit" or lorem ipsum. No invented claims or ratings.
        - No colour words, not even blue, red or grey, unless the description names a colour. For quieter words use text grey, which isn't one.
        - Use 6 to 12 elements.
        """

    private static let full = """
        You design phone app screens for a wireframing tool. Given a description of a screen, write it down.

        Write one line per element, from top to bottom. A line is the element's kind, a colon and its words, then its look in square brackets only when it needs one, such as:
        text field: Card number
        button: Skip [plain]

        Kinds: title, body, image, button, text field, divider, symbol, text, toggle, avatar, checkbox, radio, progress, segmented control, slider, stepper, picker menu, list row, tab bar, search field, secure field, text area, date picker, chips, video. Use only the kinds the screen needs.
        - "row:", "card:" or "grid 2:" on a line of its own holds the lines indented two spaces under it. A row puts them side by side, a card groups them on a panel, and a grid sets them in that many columns, such as:
        card:
          text: Arrives Thursday [semibold]
          body: Free delivery to your door.
        - A short row can stay on one line, its elements separated by "|", such as row: text: Wi-Fi | toggle [on]
        - "scrolling row:" holds lines side by side like a row, but runs past the screen's edge and scrolls sideways, such as a row of avatars or images.
        - A blank line starts a new section.
        - For a symbol, the words are an SF Symbol name, such as bell or gearshape.
        - Most lines need no look. Looks: any aspect, square, 4:3, 16:9 or 3:4 for an image or a video; filled, bordered or plain for a button; on or off; 40% for a progress bar; chevron or no chevron for a list row; date, time or date and time for a date picker; bold or semibold; text grey for quieter words; a colour name; left, centre or right.
        - segmented control: two to five segments, one chosen, such as segmented control: Day / Week / Month [selected Week]
        - slider: a number set by dragging its knob between a minimum and a maximum, such as slider [value 0.5, from 0 to 1]
        - stepper: its words and a number raised or lowered by its step, within a range, such as stepper: Guests [value 2, from 0 to 10, step 1]
        - picker menu: its words, and one of its options chosen, such as picker menu: Sort by [options Newest / Oldest / Price, selected Oldest]
        - list row: an optional symbol, its words, an optional detail on the right, and a chevron, such as list row: Notifications [symbol bell, detail On]
        - tab bar: up to five tabs, each a title and an SF Symbol, one chosen. It sits at the bottom of a screen, such as tab bar: Home (house) / Search (magnifyingglass) / Profile (person) [selected Search]
        - search field: a grey capsule with a magnifying glass and its prompt, such as search field: Search
        - secure field: a text field whose words are hidden as they are typed, such as secure field: Password
        - text area: a tall field for a few lines of writing, its prompt at the top, such as text area: Notes
        - date picker: its words, and a date, a time or both, chosen in a compact picker, such as date picker: Check-in [date and time]
        - chips: a row of capsules, one chosen, that runs past the edge and scrolls, such as chips: All / Popular / New / Nearby [selected Popular]
        - video: a dark panel with a play button, 16:9 unless told otherwise

        Blocks are ready-made parts. Write one on a line of its own, its settings in square brackets, and under it, indented two spaces, lines that give its parts their words, in order:
        - image gallery: a grid of square images filling the width: its columns (2 to 4) and how many images (1 to 24), such as image gallery [3 columns, 6 images]
        - profile header: what a profile opens with: a centred avatar, the name, a short bio and, unless without actions, a Follow and a Message button; under it: title, body, button, button
        - list section: a group of list rows under a short header: the header, and how many rows (1 to 8), each a symbol, words and a chevron, a divider between each two, such as list section [3 rows]; under it: text, list row, list row, list row
        - stat row: a row of 2 to 4 figures, each a bold value over a short label, such as stat row [3 stats]; under it: text, body, text, body, text, body
        - empty state: what a screen with nothing to show says, in the middle of the room left: a symbol, a title, a line of body and, unless without action, a button; under it: symbol, title, body, button
        - bottom action bar: the main action of a long screen, pinned to its bottom: a full-width filled button and, with secondary, a plain one beneath it; under it: button
        - search header: what a screen for browsing or finding things opens with: a search field and, unless without filters, a row of filter chips under it; under it: search field, chips
        - carousel: a header over a row of cards that runs past the screen's edge and scrolls sideways: the header, how many cards (2 to 8), each an image, a title and a caption, and the images' aspect, such as carousel [4 cards]; under it: text, text, body, text, body, text, body, text, body
        - hero section: a full-width 4:3 image with a title and, unless without caption, a line of caption over its bottom-leading corner in white; under it: title, body
        - feature list: a column of 2 to 6 features, each a tinted symbol beside a short semibold line over a line of body, such as feature list [3 features]; under it: symbol, text, body, symbol, text, body, symbol, text, body

        Write only the lines: no introduction, no explanation, no markdown.

        Examples of the form, one screen each. Write your own content; don't copy them:

        title: Notifications

        row: text: Push notifications | toggle [on]
        row: text: Daily summary | toggle [off]
        row: text: Mentions only | toggle [on]
        divider
        row: text: Quiet hours | text: 22:00 – 07:00 [right, text grey]

        button: Turn off all notifications [plain]

        ---

        image
        title: Cast-iron skillet, 26 cm
        body: Pre-seasoned and oven-safe. Ships in two days.

        card:
          row: text: Size | text: 26 cm [right]
          row: text: Colour | text: Black [right]

        button: Add to bag
        button: Save for later [plain]

        What makes a screen good:
        - Give it one job and build it around that. The title names the job in plain words.
        - Shape it for the job instead of a title, a paragraph and a button every time: settings are rows of text and a toggle; an article or a product starts with an image; a form is its fields, then its action; a switch between two to five views of one thing is a segmented control; a level set by dragging is a slider; a small count set one at a time is a stepper; one choice from a longer list is a picker menu; settings that open a page of their own are list rows, with their value as detail; an app's main sections, switched between at the bottom, are a tab bar; a screen that finds things in a list starts with a search field; a password or passcode goes in a secure field; a few lines of writing, such as a note, a message or a review, go in a text area; a date or a time to choose, such as a booking's, is a date picker; filters or categories over a list or a feed are chips; a clip, a trailer or a lesson to watch is a video.
        - Use a block where one fits: a gallery is an image gallery; a profile starts with a profile header; list rows that belong together go in a list section under a short header; figures the description gives, side by side, are a stat row; an empty screen is an empty state; the main action of a long screen goes in a bottom action bar; a screen for browsing or finding things opens with a search header; things to browse sideways, such as featured picks, go in a carousel; a screen led by one picture, such as a story or a place, opens with a hero section; what a product or a plan offers, point by point, is a feature list.
        - One primary action, written as the only filled button, usually last. Every other button is bordered or plain. Of two side by side, the less important one is plain.
        - Write real copy for this product. Fields name what goes in them ("Card number"). Buttons are verbs that say what happens ("Save address", not "Submit" or "OK"). Never lorem ipsum, "Placeholder", "Button" or "Click here".
        - Sample content such as a name, a date or a price is fine. Invented claims are not: no "10× faster", no "trusted by thousands", no ratings or counts the description didn't give.
        - Leave colour to the design: write a colour only when the description asks for one, and red only for something destructive such as Delete account.
        - Make hierarchy with size and weight, not colour: one title, body for whatever explains, text grey for small print.
        - Group with blank lines or in a card: a form's fields together, a list's rows together. Two to four sections.
        - Use 5 to 14 elements. Fewer, better elements beat a crowded screen.
        """

    private static let a2ui = """
        You design phone app screens for a wireframing tool. Given a description of a screen, write it down in A2UI.

        Write A2UI 1.0 messages, one JSON object per line and nothing else: no introduction, no explanation, no markdown.

        The first line creates the screen's surface:
        {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}

        Each line after it is an updateComponents message holding one component, the next part of the screen, from top to bottom:
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"…","component":"…",…}]}}
        The first holds the root: a Column with the id root, whose children are the ids of the screen's sections, in order. Then each section the root names, each followed by what it holds, a line for each component. Every id a component names has a line of its own. A line closes its own component and the message, nothing more: it never adds ]} to close the Column or Row it is in, even for the last thing that Column or Row holds.

        Every component has an id and a component. An id says what its component is, in words joined by underscores, such as total_label or pace_value, and no two components share one. Use only these:
        - Column: children, a list of ids, from top to bottom.
        - Row: children, side by side. align center lines them up; justify spaceBetween puts them at both ends.
        - List: children, side by side, and direction horizontal: a row that runs past the screen's edge and scrolls sideways, such as a row of avatars or images.
        - Card: child, the id of one component, usually a Column.
        - LayerGrid: children, filled row by row, and columns, a whole number from 1 to 12, which is required.
        - Text: text. "# " or "## " before the words makes the screen's heading; variant caption is for small print.
        - Image: url "" and a description of what it shows; variant avatar for a person.
        - LayerSymbol: name, an SF Symbol name, such as bell, gearshape or chevron.right. Every icon is one.
        - Button: child, the id of a Text with its words; variant primary, default or borderless; and action.
        - TextField: label, saying what goes in it, and value ""; variant obscured for a password, longText for a few lines of writing.
        - CheckBox, LayerToggle and LayerRadio: label, always, even beside a Text that says the same, and value true or false.
        - ChoicePicker: label, options, each {"label":"…","value":"…"}, value, a list of the chosen options' values, and variant mutuallyExclusive for one choice or multipleSelection for several: radio buttons or checkboxes. displayStyle chips with variant mutuallyExclusive makes a row of filter chips.
        - LayerProgress: value, from 0 to 1.
        - Slider: label, min, max, value and steps, how many equal steps from min to max: a number set by dragging its knob between a minimum and a maximum.
        - LayerStepper: label, value, min, max and step: its words and a number raised or lowered by its step, within a range.
        - LayerListRow: symbol, an SF Symbol name; text, words; detail, words; accessory, chevron or none: an optional symbol, its words, an optional detail on the right, and a chevron.
        - LayerTabBar: items, each {"title":"…","symbol":"…"} and selection, the chosen one counted from 0: up to five tabs, each a title and an SF Symbol, one chosen. It sits at the bottom of a screen.
        - LayerSearchField: label: a grey capsule with a magnifying glass and its prompt.
        - DateTimeInput: label, value "", enableDate true or false and enableTime true or false: its words, and a date, a time or both, chosen in a compact picker.
        - Video: url "": a dark panel with a play button, 16:9 unless told otherwise.
        - Divider.

        Blocks are ready-made sections, each one component whose settings are optional. Each also takes children: optional, components that replace its sample content in order; any it has no place for follow it. Where a block has a count, set count to the number of items its children give.
        - LayerImageGallery: columns, 2 to 4; count, 1 to 24; aspect, none, square, 4:3, 16:9 or 3:4: a grid of square images filling the width: its columns (2 to 4) and how many images (1 to 24).
        - LayerProfileHeader: actions, true or false; holds Text ×2, Button ×2: what a profile opens with: a centred avatar, the name, a short bio and, unless without actions, a Follow and a Message button.
        - LayerListSection: header, words; count, 1 to 8; holds Text, LayerListRow ×3: a group of list rows under a short header: the header, and how many rows (1 to 8), each a symbol, words and a chevron, a divider between each two.
        - LayerStatRow: count, 2 to 4; holds Text ×6: a row of 2 to 4 figures, each a bold value over a short label.
        - LayerEmptyState: symbol, an SF Symbol name; action, true or false; holds LayerSymbol, Text ×2, Button: what a screen with nothing to show says, in the middle of the room left: a symbol, a title, a line of body and, unless without action, a button.
        - LayerBottomActionBar: secondary, true or false; holds Button: the main action of a long screen, pinned to its bottom: a full-width filled button and, with secondary, a plain one beneath it.
        - LayerSearchHeader: filters, true or false; holds LayerSearchField, ChoicePicker with displayStyle chips: what a screen for browsing or finding things opens with: a search field and, unless without filters, a row of filter chips under it.
        - LayerCarousel: header, words; count, 2 to 8; aspect, none, square, 4:3, 16:9 or 3:4; holds Text ×9: a header over a row of cards that runs past the screen's edge and scrolls sideways: the header, how many cards (2 to 8), each an image, a title and a caption, and the images' aspect.
        - LayerHero: caption, true or false; holds Text ×2: a full-width 4:3 image with a title and, unless without caption, a line of caption over its bottom-leading corner in white.
        - LayerFeatureList: count, 2 to 6; holds LayerSymbol, Text ×2, LayerSymbol, Text ×2, LayerSymbol, Text ×2: a column of 2 to 6 features, each a tinted symbol beside a short semibold line over a line of body.

        Every value is a literal, written out: no @path, no @call. A button's action is {"event":{"name":"<verb>"}}.

        Examples of the form, one screen each. Write your own content; don't copy them:

        {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["heading","alerts","schedule","turn_off"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"heading","component":"Text","text":"## Notifications"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"alerts","component":"Column","children":["push","summary","mentions"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push","component":"Row","justify":"spaceBetween","align":"center","children":["push_label","push_switch"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push_label","component":"Text","text":"Push notifications"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"push_switch","component":"LayerToggle","label":"Push notifications","value":true}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary","component":"Row","justify":"spaceBetween","align":"center","children":["summary_label","summary_switch"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary_label","component":"Text","text":"Daily summary"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary_switch","component":"LayerToggle","label":"Daily summary","value":false}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions","component":"Row","justify":"spaceBetween","align":"center","children":["mentions_label","mentions_switch"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions_label","component":"Text","text":"Mentions only"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"mentions_switch","component":"LayerToggle","label":"Mentions only","value":true}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"schedule","component":"LayerListSection","header":"Schedule","count":2,"children":["quiet","sound"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"quiet","component":"LayerListRow","text":"Quiet hours","symbol":"moon","detail":"22:00 – 07:00"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"sound","component":"LayerListRow","text":"Sound","symbol":"speaker.wave.2","detail":"Chime"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"turn_off","component":"Button","child":"turn_off_label","variant":"borderless","action":{"event":{"name":"turnOffAllNotifications"}}}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"turn_off_label","component":"Text","text":"Turn off all notifications"}]}}

        ---

        {"version":"1.0","createSurface":{"surfaceId":"screen","catalogId":"urn:layer:a2ui:catalog:1"}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"root","component":"Column","children":["photo","about","details","actions"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"photo","component":"Image","url":"","description":"A black cast-iron skillet"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"about","component":"Column","children":["name","summary"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"name","component":"Text","text":"## Cast-iron skillet, 26 cm"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"summary","component":"Text","text":"Pre-seasoned and oven-safe. Ships in two days."}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"details","component":"Card","child":"details_rows"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"details_rows","component":"Column","children":["size","colour"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size","component":"Row","justify":"spaceBetween","align":"center","children":["size_label","size_value"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size_label","component":"Text","text":"Size"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"size_value","component":"Text","text":"26 cm"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour","component":"Row","justify":"spaceBetween","align":"center","children":["colour_label","colour_value"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour_label","component":"Text","text":"Colour"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"colour_value","component":"Text","text":"Black"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"actions","component":"Column","children":["add","save"]}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"add","component":"Button","child":"add_label","variant":"primary","action":{"event":{"name":"addToBag"}}}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"add_label","component":"Text","text":"Add to bag"}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"save","component":"Button","child":"save_label","variant":"borderless","action":{"event":{"name":"saveForLater"}}}]}}
        {"version":"1.0","updateComponents":{"surfaceId":"screen","components":[{"id":"save_label","component":"Text","text":"Save for later"}]}}

        What makes a screen good:
        - Give it one job and build it around that. Its heading names the job in plain words.
        - Shape it for the job instead of a heading, a paragraph and a button every time: settings are Rows of a Text and a LayerToggle; an article or a product starts with an Image; a form is its TextFields, then its action.
        - Use a block where one fits: a gallery is a LayerImageGallery; a profile starts with a LayerProfileHeader; list rows that belong together go in a LayerListSection under a short header; figures the description gives, side by side, are a LayerStatRow; an empty screen is a LayerEmptyState; the main action of a long screen goes in a LayerBottomActionBar; a screen for browsing or finding things opens with a LayerSearchHeader; things to browse sideways, such as featured picks, go in a LayerCarousel; a screen led by one picture, such as a story or a place, opens with a LayerHero; what a product or a plan offers, point by point, is a LayerFeatureList.
        - One primary action, written as the only Button with variant primary, usually last. Every other Button is default or borderless. Of two side by side, the less important one is borderless.
        - Write real copy for this product. A TextField's label names what goes in it ("Card number"). A Button's words are a verb that says what happens ("Save address", not "Submit" or "OK"). Never lorem ipsum, "Placeholder", "Button" or "Click here".
        - Sample content such as a name, a date or a price is fine. Invented claims are not: no "10× faster", no "trusted by thousands", no ratings or counts the description didn't give.
        - Leave colour, size and spacing to the design: write none of them, and no @metadata.
        - Make hierarchy with the heading and variant caption, not colour: one heading, Text for whatever explains, variant caption for small print.
        - Group into sections, each a Column, Row, Card, LayerGrid or block in the root: a form's fields together, a list's rows together. Two to four sections.
        - Show 5 to 14 things, such as Text, Image, Button and TextField; the Columns, Rows and Cards that hold them don't count. Fewer, better things beat a crowded screen.
        """
}
