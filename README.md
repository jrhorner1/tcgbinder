# TCG Binder

A trading card game collection manager, starting with Magic: The Gathering. Cards are
looked up on [Scryfall](https://scryfall.com), the collection is stored locally as
JSON, and the app tracks what you paid, current market value, value over time, and
set completion. Collections can be imported from EchoMTG, ManaBox, Moxfield, Deckbox,
TCGplayer, Dragon Shield, Archidekt, or any CSV with recognizable column names, and
cards can be scanned with the iPhone's camera.

Written in Rust with [Tauri](https://tauri.app): one HTML/CSS/JavaScript interface for
macOS, Windows, Linux, iPhone and iPad, and the browser (`--web`).

## Documentation

See [docs/](docs/README.md): user guide, web API, architecture and data sources.

## Usage

```
tcgbinder [OPTIONS]           open the desktop app
tcgbinder --web [OPTIONS]     serve the app in a web browser

      --data-dir <FOLDER>    data folder (default: the one chosen in Settings → Data) [env: TCGBINDER_DATA_DIR]
      --log-file <PATH>      log file (default: tcgbinder.log in the app's folder; "-" for stderr only)
      --log-level <LEVEL>    debug, info, warn or error (default: the Log detail setting)
      --web                  serve the web app instead of opening the desktop window
      --listen <ADDRESS>     address for --web [default: 127.0.0.1:8080]
      --open                 with --web, open the app in the default browser
  -h, --help                 show help
  -V, --version              print the version
```

Prices refresh automatically (at startup, then hourly checks refresh them once a day).

The web app is the same app as the desktop window and works on phone-sized screens.
It listens on this computer only by default. `--listen 0.0.0.0:8080` makes it
reachable from other devices on your network, but **it has no login**, so anyone who
can reach it can view and change your collection. Only one copy of the app (desktop or
web) can use a data folder at a time.

Logs are written with `tracing`; the log file is rotated to `.1` at startup once it
passes 10 MB.

## Layout

```
ui/                 the user interface: Svelte 5 and TypeScript, built by Vite into ui/dist
src-tauri/          the desktop app: flags, data folder, logging, games; Tauri window or --web server
ios/                the iPhone and iPad app: SwiftUI over the Rust core (see ios/README.md)
crates/api/         the JSON API and the embedded UI, one request → response handler
crates/core/        game-neutral cards and copies, the collection file, the records files
                    (lots, lists, watchlist, sealed, sales), price history, stats, filters,
                    settings, the Game trait, and the service for one game
crates/mtg/         Magic: Scryfall client, CSV importer, MTGJSON price history, scan matching
crates/pokemon/     Pokémon: TCGdex client (cards and prices), CSV importer, the card back
crates/vision/      Apple Vision text reading (macOS and iOS; Objective-C built with cc)
crates/app/         starting the app (games, folders, settings, the API), for every front end
crates/ffi/         the C interface the iPhone app calls the Rust core through
```

`core` depends on nothing else in the app; each game builds on `core`; `api` and the
UI work only through `core::game::Game` and never name a game. See
[docs/architecture.md](docs/architecture.md).

### Adding a game

1. Create `crates/<game>/` with a type implementing `core::game::Game` (catalog
   search, price refresh, set sizes, CSV import, filters, editor details) and,
   optionally, `PriceHistorySource` and `Scanner`.
2. Keep game-specific card fields in `Card::attrs` (`set_attr`, `attr_str`); they are
   saved alongside the common fields.
3. Register it in `games()` in `crates/app/src/lib.rs`.

The game gets its own folder (`<data>/<id>/`) with its own `collection.json` and
`price-history.json`.

## Develop

New to the code? Start with [docs/contributing.md](docs/contributing.md): how to run
it against a scratch folder, what the words mean, where things are, and step-by-step
recipes for common changes.

Needs Rust (stable), Node.js (to build the UI) and, on Linux, Tauri's
[system libraries](https://tauri.app/start/prerequisites/) (WebKitGTK).

Build the UI once before running the app (and again after changing it); the app
serves `ui/dist`, and without it shows a page saying how to build it:

```bash
cd ui && npm ci && npm run build && cd ..
```

```bash
cargo run -p tcgbinder                         # the desktop app
cargo run -p tcgbinder -- --web --open         # the web app
cargo test --workspace                         # unit and API tests (offline)
cargo clippy --workspace --all-targets -- -D warnings
cargo fmt --all
(cd ui && npm run check)                       # the UI's types and templates
```

Working on the UI, run the web app on a scratch folder and Vite beside it. Vite
reloads the page as you save and passes `/api` on to the app:

```bash
cargo run -p tcgbinder -- --web --data-dir /tmp/tcgbinder-dev   # serves the API on :8080
(cd ui && npm run dev)                                         # open http://localhost:5173
```

Debug builds read `ui/dist` from disk, so after `npm run build` a reload shows the new
UI without rebuilding the app. Release builds carry it inside.

Tests that use live services are skipped unless enabled:

```bash
MTG_IMPORT_FILE=$PWD/export.csv cargo test -p tcgbinder-mtg live_import -- --nocapture
POKEMON_IMPORT_FILE=$PWD/export.csv cargo test -p tcgbinder-pokemon live_import -- --nocapture
MTG_SCAN_DIR=<folder of card photos> cargo test -p tcgbinder-vision live -- --nocapture
```

Name scan photos `<set>-<number>-<anything>.jpg` (e.g. `m19-156-shock.jpg`) to check
they're identified as that printing; `MTG_SCAN_TEXT=1` prints the text read.

Installers for this computer: `cargo install tauri-cli --version '^2'`, build the UI
(above), then `cargo tauri build` (writes `target/release/bundle/`). On macOS, Apple's
`/usr/bin/codesign` must come first on your `PATH` (Anaconda ships a `codesign` that
can't sign apps).

## CI and releases

GitHub Actions run two workflows:

- **CI** (`.github/workflows/ci.yml`), on every pull request and push to `main`:
  rustfmt, clippy (warnings are errors), the UI (`npm run check` and a build), the
  tests on Linux, macOS and Windows, and a build of the iPhone app's Rust library.
- **Release** (`.github/workflows/release.yml`), on a version tag: builds the
  installers with Tauri on each platform's own runner and publishes a GitHub release
  with `SHA256SUMS.txt`. The installers are named like:

  | Download | Platform |
  |---|---|
  | `TCG Binder_<version>_universal.dmg` | macOS 11+, Apple silicon and Intel |
  | `TCG Binder_<version>_x64-setup.exe`, `_x64_en-US.msi` | Windows 10+ |
  | `tcg-binder_<version>_amd64.deb`, `.AppImage`, `.rpm` (and `arm64`/`aarch64`) | Linux, x86-64 and ARM64 |

To release, tag a commit on `main` and push the tag. The tag sets the version. A tag
with a hyphen (`v0.2.0-beta.1`) is published as a pre-release (Windows gets only the
`.exe` installer then: MSI versions must be plain numbers).

```bash
git tag -s v0.2.0 -m "TCG Binder 0.2.0"
git push origin v0.2.0
```

To try the builds without releasing: **Actions → Release → Run workflow**. The
installers are attached to the run as artifacts.

Notes for people downloading a release:
- **macOS:** the app is ad-hoc signed, not notarized, so the first launch is blocked.
  Right-click the app → **Open**, or run `xattr -d com.apple.quarantine "/Applications/TCG Binder.app"`.
- **Windows:** SmartScreen may warn about an unrecognized app. Choose **More info →
  Run anyway**. The app has no console window, so `--help` and `--version` print
  nothing there; use them on macOS or Linux. The app uses Microsoft Edge WebView2, which Windows 10 and 11 include
  (the installer fetches it if missing).
- **Linux:** the `.deb` and `.rpm` pull in WebKitGTK; the `.AppImage` runs anywhere
  with it installed.

## iPhone / iPad

The iPhone and iPad app is a SwiftUI app in `ios/`, over the same Rust core: the same
collection, lots, prices and data files, called in-process through `crates/ffi`. It needs
Xcode, XcodeGen and the iOS Rust targets; [ios/README.md](ios/README.md) has the build
steps.

## Price history

The Value Over Time chart uses real daily prices. MTGJSON's free
[AllPrices](https://mtgjson.com/downloads/all-files/) file supplies the last 90 days
of TCGplayer prices (about a 50 MB download, streamed and matched to your cards
through MTGJSON's per-set files); after that, the app records Scryfall's prices each
day it is opened. Desktop and web load the history automatically on first run; on
phones it waits for **Load price history** on the Home page. Before recorded prices
begin, a grey line estimates value at today's prices.

## Data

The app uses two folders. Its own folder (the **local folder**:
`~/Library/Application Support/io.github.jrhorner1.tcgbinder/` on macOS,
`%APPDATA%\io.github.jrhorner1.tcgbinder\` on Windows,
`~/.local/share/io.github.jrhorner1.tcgbinder/` on Linux, the app's private storage
on iPhone) holds this device's settings, log, locks and caches. The **data folder**
holds the collections: the local folder unless you choose another in Settings → Data
(for example one in iCloud Drive or Dropbox, to share it between computers).
`--data-dir` or `TCGBINDER_DATA_DIR` sets the data folder for one run.

```
<local>/settings.json              settings for this device
<local>/tcgbinder.log              the log
<local>/locks/<hash>.lock          one lock per data folder in use
<local>/mtg/scryfall-sets.json     cached set sizes (refreshed weekly)
<data>/mtg/collection.json         Magic collection
<data>/mtg/price-history.json      daily prices per printing, for the value chart
<data>/mtg/backups/                the last 10 backups of the collection
```

Settings used to live in the data folder: when the local folder has no
`settings.json` yet, those of a `--data-dir` folder are copied in once.

**Import** accepts CSV exports from other collection apps and collection `.json`
files written by this app (a backup or another device's collection). A JSON file is
checked against the game it belongs to; cards you already own gain the imported
purchases.

Only one copy of the app can use a data folder at a time: opening the desktop app
again brings its window forward, and starting `--web` while it runs (or the other way
round) stops with "already running". The lock (in the local folder's `locks/`, named
after the data folder) is an OS file lock, so it is released automatically even if
the app crashes.
