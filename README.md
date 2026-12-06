<p align="center">
  <img src="assets/kanki-icon.png" width="128" alt="Kanki icon">
</p>

<h1 align="center">Kanki</h1>

<p align="center">
  A native macOS flashcard app, compatible with Anki and AnkiWeb.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-000000?logo=apple&logoColor=white" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-000000?logo=apple&logoColor=white" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?logo=swift&logoColor=white" alt="Swift 6.2">
  <img src="https://img.shields.io/badge/Rust-FFI-DEA584?logo=rust&logoColor=white" alt="Rust FFI">
  <img src="https://img.shields.io/badge/License-AGPL--3.0-blue" alt="AGPL-3.0">
</p>

---

Kanki is a SwiftUI Mac app built on the official
[Anki](https://github.com/ankitects/anki) engine. Scheduling (FSRS), card
rendering, search, import and sync are the upstream Rust code, compiled for
Apple Silicon and called from Swift, so your collection behaves exactly as it
does in Anki Desktop, AnkiMobile and AnkiDroid.

Kanki started as a macOS port of [Amgi](https://github.com/antigluten/amgi),
an open-source iOS Anki client, and shares its engine and modules.

## Why Kanki: the same engine, a fraction of the weight

Anki Desktop ships its interface as Python plus Qt 6, which bundles its own
Chromium (Qt WebEngine). Kanki keeps Anki's Rust engine and replaces everything
around it with SwiftUI and the WebKit already built into macOS.

Measured on the same Apple Silicon Mac, Anki 26.9.4 against a Kanki Release
build, both sitting at the deck list:

| | Anki Desktop | Kanki | Gain |
| --- | ---: | ---: | :---: |
| App size on disk | 654 MB | 23 MB | **~28× smaller** |
| Memory in use | ~388 MB | ~45 MB | **~8.5× less** |
| Processes running | 5 | 1 | |

- **Disk:** 478 MB of Anki's size is PyQt6 and Qt WebEngine alone.
- **Memory:** Anki's total is its Python/Qt process (223 MB), three Chromium
  helpers (~150 MB) and the mpv audio player (16 MB). Kanki is one native
  process.
- **While reviewing**, Kanki shows the card in a WebKit view, which adds a
  shared system helper: an estimated 90–120 MB in total against 400 MB or more
  for Anki, still about 4× less.
- **Startup:** there is no Python interpreter or Chromium to boot, so Kanki
  opens in well under a second (an estimate, not a benchmark), where Anki
  usually takes a few seconds.

What doesn't change: scheduling, search, import and sync run the same upstream
Rust code, so they are exactly as fast and as correct as in Anki. And Anki
does more: add-ons, the full card and note-type editors, shared decks.

*Memory was read with `footprint` (compressed memory included). Anki had been
open for a while with its own collection; Kanki opened a separate one, so the
collections were not identical.*

## Features

- **Sync with AnkiWeb** or your own self-hosted sync server, including full
  upload/download when collections diverge.
- **Deck browser**: your deck tree in a sidebar with New / Learn / Due
  counts. Subdecks sit in folders under their parent; drag a deck onto
  another to nest it, and create, rename, move or delete decks without
  typing Anki's `Parent::Child` syntax.
- **Browse**: search your notes with Anki's search syntax, filter by deck,
  card state, note type or tag, and edit or delete notes.
- **Add Cards**: pick a note type and deck, fill the fields, press ⌘↩.
- **Deck options**: daily limits, learning steps, lapses, burying, FSRS and
  desired retention, per preset.
- **Keyboard-first review** with desktop Anki's shortcuts. Cards render as full
  HTML: your templates' CSS, images, audio, MathJax and dark mode.
- **Import `.apkg` decks** from the File menu, by dragging them onto the
  window, or by double-clicking them in Finder.
- **Statistics window** with reviews, a heatmap, intervals and a forecast,
  filterable by deck.
- **Settings**: appearance and theme, audio autoplay, interval labels on the
  answer buttons, scheduling (next day starts at, learn-ahead limit,
  timebox, remaining count), sync account, and a database check.
- **Offline-first**: study without a connection and sync later.
- **In your language**: English, French, German and Spanish, following macOS
  or chosen in Settings ▸ General. Anki's own texts (intervals, statistics)
  follow the same language.
- **Build cards with an AI**: click the ✨ **AI** button in the toolbar and an
  MCP client such as
  Claude Code can create decks and add, search and edit notes. See below.

## Connecting an AI assistant (MCP)

Kanki has a built-in [MCP](https://modelcontextprotocol.io) server. It is off
by default, listens on `127.0.0.1` only, and every request needs the token
shown in the AI panel. Kanki must be open while the assistant works.

1. Click ✨ **AI** in the main window's toolbar and turn on the switch (or use
   Collection ▸ **Allow AI Assistants**). The button shows a green dot while
   it is on.
2. Pick your assistant (**Claude Code**, **Claude Desktop** or **Other**) and
   press **Copy**. For Claude Code it is one Terminal command:

   ```sh
   claude mcp add --transport http kanki http://127.0.0.1:47821/mcp \
     --header "Authorization: Bearer <token>"
   ```

   Claude Desktop gets a ready-to-paste config block instead (it needs
   Node.js).
3. Ask, for example: *"Make a Japanese::Verbs deck with 20 Basic cards for
   common N5 verbs."* The panel also has example requests to copy.
4. **Recent activity** in the panel lists what the assistant created or
   changed, each with a **Show** button that opens those notes in Browse.

| Tool | What it does |
| --- | --- |
| `list_decks` | Every deck with its full `Parent::Child` name and today's counts |
| `create_deck` | Creates a deck or subdeck (missing parents too) |
| `list_note_types` | Note types and their fields |
| `add_notes` | Adds up to 500 notes to a deck in one call |
| `search_notes` | Searches with Anki's syntax, such as `deck:Japanese tag:verb` |
| `update_note` | Changes some fields or the tags of a note |

Other MCP clients connect over Streamable HTTP to the same address, with an
`Authorization: Bearer <token>` header.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Show answer | Space or Return |
| Again / Hard / Good / Easy | 1 / 2 / 3 / 4 (Space = Good) |
| Replay audio | R |
| Undo | Z or ⌘Z |
| Back to decks | Esc |
| Study selected deck | ⌘↩ |
| Add cards | ⌘N (⌘↩ adds the note) |
| New deck | ⇧⌘N |
| Browse | ⌘B |
| Save note in Browse | ⌘S |
| Sync | ⌘Y |
| Import deck | ⇧⌘I |
| Statistics | ⌘T |
| Reload decks | ⌘R |
| Settings | ⌘, |

## Getting started

1. **Sign in:** Collection ▸ Sign In…. Leave *Server* empty to use AnkiWeb
   (the account from ankiweb.net, AnkiMobile or Anki Desktop), or enter the
   URL of your own sync server.
2. **First sync:** on a new Mac the server asks for a full download; choose
   **Download from Server**.
3. **Study:** select a deck in the sidebar, then **Study Now**.

## Building from source

Requirements: a Mac with Apple Silicon, macOS 15 or later, Xcode 26, Rust
(stable), `protoc` and [mise](https://mise.jdx.dev) (which installs the pinned
Tuist version).

```bash
# Toolchain (once)
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup target add aarch64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim
brew install protobuf mise

# Source
git clone --recursive -b macos https://github.com/inuras/anki_macos.git
cd anki_macos

# Rust engine → AnkiRustLib.xcframework (takes a few minutes)
./scripts/build-xcframework.sh

# Generate the Xcode workspace
mise install
mise exec -- tuist install
mise exec -- tuist generate --path AmgiApp --no-open
```

Then either:

- **Xcode:** `open AmgiApp/AmgiApp.xcworkspace`, select the **AmgiMac**
  scheme and **My Mac**, and press ⌘R.
- **Terminal:**
  ```bash
  xcodebuild build -workspace AmgiApp/AmgiApp.xcworkspace -scheme AmgiMac \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath build
  open build/Build/Products/Debug/Kanki.app
  ```

Re-run `tuist generate` after changing a `Project.swift` or adding or removing
source files. Rebuild the XCFramework only after changes to `anki-bridge-rs/`
or `anki-upstream/`.

> **Keychain prompt:** local builds are signed ad hoc, so macOS asks for
> keychain access again after each rebuild. Enter your Mac login password and
> click **Always Allow**. Signing with an Apple development team removes the
> prompt.

## How it works

```
SwiftUI (MacFeature)
    |
@DependencyClient clients (AnkiClients)
    |
Service facades (AnkiServices)
    |
Typed protobuf requests (AnkiProtoBridge)
    |
AnkiBackend (Swift wrapper)  →  C FFI (4 functions)
    |
Anki's Rust engine (rslib), as a dynamic framework
```

Swift owns the interface; Rust owns the collection database, sync, FSRS
scheduling, card templates, search and import/export.

| Path | What |
|---|---|
| `AmgiFeatures/Sources/MacFeature/` | Every Kanki screen: sidebar, review, import, statistics, settings |
| `AmgiApp/Sources/Mac/` | `@main` app entry and collection bootstrap |
| `Sources/` | The engine surface, from Swift clients down to the Rust FFI |
| `anki-bridge-rs/`, `anki-upstream/` | The Rust crate and the upstream Anki source |
| `scripts/build-xcframework.sh` | Builds the engine for macOS and iOS |

The same repository still contains the Amgi iOS app, widget and watch targets.
See [Documentation/ARCHITECTURE.md](Documentation/ARCHITECTURE.md) and
[Documentation/RUST_BRIDGE.md](Documentation/RUST_BRIDGE.md) for details.

## License

Kanki is licensed under the **GNU Affero General Public License v3.0
(AGPL-3.0)**, because it incorporates [ankitects/anki](https://github.com/ankitects/anki)
(copyright Ankitects Pty Ltd) and [Amgi](https://github.com/antigluten/amgi),
both AGPL-3.0. See [LICENSE](LICENSE).

If you distribute this software, or run it as a network service, you must make
the complete source code available under the same license.

Kanki is an independent project and is not affiliated with or endorsed by
Ankitects. "Anki" is a trademark of Ankitects Pty Ltd.

## Acknowledgments

- **[Damien Elmes](https://github.com/dae)** and the
  [Anki](https://github.com/ankitects/anki) contributors, for the engine.
- **The [Amgi](https://github.com/antigluten/amgi) project and its
  [contributors](CONTRIBUTORS.md)**, for the iOS client this app is built on.
- **[AnkiDroid](https://github.com/ankidroid/Anki-Android)**, for pioneering
  the Rust-backend bridge on mobile.
- **[Point-Free](https://www.pointfree.co/)**, for
  [swift-dependencies](https://github.com/pointfreeco/swift-dependencies).
