# TCG Binder for iPhone

A SwiftUI app over TCG Binder's Rust core. The screens are Swift (`TCGBinder/`); the
collection, lots, import, Scryfall and prices are the same Rust code the desktop app
runs, called in-process through `crates/ffi` (the same JSON API, `docs/web-api.md`).
The data files are the same too, so the phone and a computer can share one data folder
(in iCloud Drive, say): Settings → Data → Choose a folder… on each.

## Building

Needs Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and the Rust targets:

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
cd ios && xcodegen          # makes TCGBinder.xcodeproj from project.yml (not committed)
open TCGBinder.xcodeproj    # or build with xcodebuild
```

The build runs `scripts/build-rust.sh` first, which builds `crates/ffi` for the phone
or the simulator; the app links it from `target/<target>/<debug|release>`.

From the command line:

```bash
xcodebuild -project ios/TCGBinder.xcodeproj -scheme TCGBinder -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -derivedDataPath ios/build build
```

A device build signs with the team in `project.yml`; pass `-allowProvisioningUpdates`
the first time.

## How it fits together

- `TCGBinder/Core.swift` opens the core (`tcgb_open`) and sends API requests
  (`tcgb_request`) off the main thread. Models in `Models.swift` mirror the API's JSON.
- The app's local folder is `Library/Application Support/io.github.jrhorner1.tcgbinder`,
  the same as the earlier (Tauri) iPhone app, so its data carries over.
- `FolderAccess.swift`: a folder chosen with the Files picker is kept as a bookmark
  (the app may only open folders outside its own that way), and files iCloud Drive
  has offloaded are downloaded before the core reads them. Changing folders closes
  and reopens the core, with no restart.
- Web connections use iOS's own encryption: pictures load through `URLSession`, and the
  Rust core's requests go through `native-tls` (iOS's Security framework). Every other
  platform uses rustls. The choice is made per platform in each game crate's
  `Cargo.toml` (`crates/mtg`, `crates/pokemon`), and CI fails if a TLS library gets into the iPhone build.
