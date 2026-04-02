# SQLite Ace

Native **macOS** app for opening SQLite databases: browse tables in a grid, run ad hoc SQL, and switch between **Data** and **SQL** views. It uses Apple’s system **SQLite** (`libsqlite3`) and **SwiftUI**.

This repository is an **entirely AI-generated** [Sequel Ace](https://sequel-ace.com/)–inspired **SQLite viewer**. It is not affiliated with Sequel Ace (which targets MySQL/MariaDB, not SQLite).

## Requirements

- **macOS 13** (Ventura) or later
- **Xcode 15** or newer with the **macOS SDK** (see [Install Xcode](#install-xcode) below)
- Apple Silicon or Intel Mac

There are no Swift Package Manager or CocoaPods dependencies—only the SDK and `libsqlite3`.

## Install Xcode

1. **Install the app**  
   - **Mac App Store**: search for “Xcode” and install (large download; Apple ID required).  
   - Or **Apple Developer** downloads: [developer.apple.com/download/applications](https://developer.apple.com/download/applications/) if you use a `.xip` or beta build.

2. **Open Xcode once**  
   Launch it from `/Applications/Xcode.app` and finish any prompts (additional components, platform support). This ensures compilers and SDKs are fully installed.

3. **Command-line builds**  
   Point the active developer directory at this Xcode (needed if you have more than one version or only ever used Command Line Tools):

   ```bash
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   ```

   Accept the license (required for `xcodebuild` and other tools in scripts/CI):

   ```bash
   sudo xcodebuild -license accept
   ```

4. **Command Line Tools vs full Xcode**  
   Installing only **Xcode Command Line Tools** (`xcode-select --install`) is **not** enough to open `sqlite-ace.xcodeproj` and use the IDE. You need the full **Xcode** application for the workflow described in this README.

## Build and run (Xcode)

1. Open `sqlite-ace.xcodeproj` in Xcode.
2. Select the **sqlite-ace** scheme and **My Mac** as the run destination.
3. Press **Run** (⌘R).

Xcode builds `sqlite-ace.app` and launches it. The built app is under Derived Data, for example:

`~/Library/Developer/Xcode/DerivedData/sqlite-ace-*/Build/Products/Debug/sqlite-ace.app`

(Exact folder name varies; use **Product → Show Build Folder in Finder** in Xcode if you want the precise path.)

## Build from the command line

From the repository root (the folder that contains `sqlite-ace.xcodeproj`):

```bash
xcodebuild -project sqlite-ace.xcodeproj -scheme sqlite-ace -configuration Debug -destination 'platform=macOS' build
```

For a release build, use `-configuration Release`.

To put the build in a known folder (handy for CI or copying the `.app`):

```bash
xcodebuild -project sqlite-ace.xcodeproj -scheme sqlite-ace -configuration Release \
  -derivedDataPath ./build -destination 'platform=macOS' build
```

Then open:

`build/Build/Products/Release/sqlite-ace.app`

## Using the app

The app is **sandboxed** with **user-selected file** read/write access. You must open databases with **Open…** in the toolbar (or the file importer); dragging arbitrary paths onto the app without prior consent is not supported the same way as unsandboxed tools.

Supported extensions include `.sqlite`, `.db`, `.sqlite3`, and `.sqlitedb` (see `ContentView` for the full list).

## Optional: regenerating the app icon

`scripts/render_distinct_icon.swift` generates distinct branding from a source PNG. See the comments at the top of that file for compile and run commands, and for how it relates to `Assets.xcassets/AppIcon.appiconset`.

## Project layout

| Path | Purpose |
|------|---------|
| `sqlite-ace.xcodeproj/` | Xcode project |
| `sqlite-ace/` | Swift sources, assets, entitlements |
| `scripts/` | Optional tooling (e.g. icon script) |

## Entitlements

`sqlite-ace/sqlite-ace.entitlements` enables App Sandbox and **com.apple.security.files.user-selected.read-write**, which matches opening databases via the system file UI.
