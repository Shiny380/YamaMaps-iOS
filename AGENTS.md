# Repository Guidelines

This is a rewrite of the Android version which SHOULD be located in the parent directory under something like `../MapApp-Android/`.
This is a SwiftUI iOS app.

A very core, critical, fundamental requirement of this app is that is **NEEDS** to always function in offline mode/use which is the primary state and that it will only sometimes be able to connect to the server. This is an offline maps oriented app.

## Shape
- App code: `yama/`.
- Unit tests: `yamaTests/`.
- UI tests: `yamaUITests/`.
- Xcode project: `yama.xcodeproj`.

## Build / Test
- Use `ctx_execute` for all builds/tests.
- Prefer: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' build`
- Prefer: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' test`
- If `xcodebuild` points at CommandLineTools, run: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`

## Runtime Config
- Runtime config is wired through `yama/Info.plist` using build settings, not hardcoded values.
- Default committed values live in `Config/Defaults.xcconfig`.
- App target config includes `Config/AppConfig.xcconfig`.
- Local machine overrides belong in `Config/Local.xcconfig`.
- `Config/Local.xcconfig` is gitignored and is the iOS equivalent of Android `local.properties`.
- Copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` and fill in local values.
- In `.xcconfig` files, raw `https://...` is parsed incorrectly because `//` starts a comment. Write URLs as `https:/$()/example.com` so the resolved build setting becomes `https://example.com`.
- Current runtime keys used by auth are `SERVER_URL`, `GOOGLE_IOS_CLIENT_ID`, `GOOGLE_SERVER_CLIENT_ID`, and `GOOGLE_REVERSED_IOS_CLIENT_ID`.
- Agents should prefer updating `Config/Defaults.xcconfig` for safe shared defaults and should never commit secrets to tracked config files.
- If adding new runtime config, wire it the same way: define a default in `Config/Defaults.xcconfig`, allow override in `Config/Local.xcconfig`, and read it via `Info.plist`/build settings at runtime.

## Code Style
- SwiftUI first. Small views. Small files.
- Names clear. No cute names.
- UI on main actor. Async work with `async/await`.
- Keep logic out of views when it grows.

## Tests
- Unit tests use Swift Testing (`import Testing`).
- UI tests use XCTest (`import XCTest`).
- Add unit tests for logic.
- Add UI tests for main flows.
- Tests must pass before merge.
