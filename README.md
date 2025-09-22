# XCAssets Prefix Renamer

A safe, scriptable tool to prefix all `*.imageset` under `Assets.xcassets` and update references across source files.

## Features
- Rename imagesets with a given prefix (default: `cutel_`)
- Skip `AppIcon`, `LaunchImage`, and already-prefixed items
- Boundary-safe textual replacement in common source/resource files
- Git-friendly (uses `git mv`)

## Requirements
- macOS, bash 3.2+ (default on macOS)
- git, perl
- Run from your Xcode project root

## Usage
1. Commit your current changes as backup.
2. Run in project root:
   ```bash
   bash rename_assets_prefix.sh
