# iOS Supabase Auth Migration Checklist

Derived from the Android parity migration notes and the current iOS implementation in `yama/`.

## Goal

Migrate iOS auth from the current SuperTokens-style implementation to Supabase Swift, while preserving Android parity for:

- email OTP sign-in
- Google sign-in with nonce
- startup session restore
- bearer token injection for protected requests
- single-flight refresh on `401`
- forced local sign-out on invalid refresh
- best-effort remote sign-out with guaranteed local cleanup

---

## 1) Project setup and runtime config

- [x] Link the `Supabase` product from `supabase-swift` to the `yama` app target in `yama.xcodeproj/project.pbxproj`
- [x] Add `SUPABASE_PUBLISHABLE_KEY` to `Config/Defaults.xcconfig`
- [x] Add `SUPABASE_PUBLISHABLE_KEY` to `Config/Local.xcconfig.example`
- [x] Add local `SUPABASE_PUBLISHABLE_KEY` to untracked `Config/Local.xcconfig`
- [x] Expose `SUPABASE_PUBLISHABLE_KEY` through `yama/Info.plist`
- [x] Confirm `SERVER_URL` remains the Supabase base URL source
- [x] Verify config still supports debug runtime server override behavior

### Notes

- Keep shared defaults in `Config/Defaults.xcconfig`
- Do not commit secrets to tracked config files
- Keep URL values in `.xcconfig` files using `https:/$()/...` format
- `Config/Local.xcconfig` now declares `SUPABASE_PUBLISHABLE_KEY`, but it is intentionally blank until a real per-machine value is supplied

---

## 2) Shared Supabase client and session persistence

- [x] Add a shared Supabase client provider, `yama/Auth/SupabaseClientProvider.swift`
- [x] Read Supabase URL from `SERVER_URL`
- [x] Read Supabase publishable key from runtime config
- [x] Configure Supabase Auth in the client
- [x] Persist the full Supabase session in Keychain
- [x] Add a Keychain-backed Supabase session store, `yama/Auth/SupabaseSessionStore.swift`
- [x] Support client rebuild/reset when the runtime server base URL changes
- [x] Mirror Android behavior where the client is unavailable if the publishable key is blank

### Current files likely affected

- `yama/Info.plist`
- `Config/Defaults.xcconfig`
- `Config/Local.xcconfig.example`
- `yama/Networking/ServerEnvironment.swift`
- `yama/MapCore/MapShellController.swift`

---

## 3) Replace manual auth HTTP services with Supabase auth flows

- [x] Add a central auth layer, likely `yama/Auth/SupabaseAuthRepository.swift`
- [x] Implement session restore from persisted Supabase session
- [x] Implement current user refresh after restore
- [x] Implement email OTP request using Supabase Auth APIs
- [x] Implement email OTP verification using Supabase Auth APIs
- [x] Match Android parity when Supabase OTP verification returns a user without a session by treating it as a failed sign-in
- [x] Implement Google sign-in exchange using Supabase Auth APIs
- [x] Recheck Google nonce handling against Android parity and platform SDK expectations to confirm no hashing/verification gap remains
- [x] Implement current access token lookup from Supabase session state
- [x] Implement current user lookup from Supabase session state
- [x] Implement explicit local session clear helper
- [x] Implement forced unauthorized notification hook on invalid session

### Replace or retire old auth pieces

- [x] Replace `yama/Auth/AuthServerConfiguration.swift`
- [x] Replace `yama/Auth/EmailOtpStartService.swift`
- [x] Replace `yama/Auth/EmailOtpVerifyService.swift`
- [x] Replace `yama/Auth/GoogleBackendSignInService.swift`
- [x] Remove old assumptions about auth response headers and manual token parsing

---

## 4) Startup auth gate and local auth state

- [x] Update `yama/Auth/AuthSessionController.swift` so startup restore is Supabase-session-driven, not cached-user-driven
- [x] Add startup loading state if needed so the login screen does not flash before restore completes
- [x] On restore success, refresh and persist the resolved current user
- [x] On restore failure, clear local auth state and cached user
- [x] Keep `CachedUserStore` as a local current-user cache only
- [x] Preserve unauthorized listener behavior through `UnauthorizedNotifier`
- [x] Update `yama/Auth/AppAuthGateView.swift` to use the new restore flow
- [x] Update `yama/ContentView.swift` only as needed for launch wiring

### Parity requirements

- [x] Blank or failed restore signs the user out locally
- [x] Successful restore resolves current user before entering the signed-in app shell
- [x] Unauthorized session invalidation signs the user out locally from one central hook

---

## 5) Login flow updates

### Email OTP

- [x] Update `yama/Auth/LoginFlowController.swift` to call Supabase-backed email OTP services
- [x] Simplify `yama/Auth/OtpChallenge.swift` if Supabase no longer needs `deviceID` / `preAuthSessionID`
- [x] Keep the same UI flow in `yama/Auth/LoginView.swift`
- [x] Preserve validation and error handling behavior for invalid email input

### Google sign-in

- [x] Change `yama/Auth/GoogleSignInService.swift` so it returns both the Google ID token and the generated nonce
- [x] Pass the nonce through to Supabase during Google sign-in
- [x] Keep nonce generation behavior and tests
- [x] Keep Google cancel behavior distinct from other failures

### Debug behavior

- [x] Decide whether temporary debug skip login remains during migration
- [x] If retained, confirm it still does not write real auth tokens or sessions

---

## 6) Protected networking and refresh flow

- [x] Rewrite `yama/Networking/SharedAuthenticatedHTTPClient.swift` to use Supabase session state instead of `SessionTokens`
- [x] Stop sending `st-auth-mode` headers
- [x] Stop reading `st-access-token` / `st-refresh-token` response headers
- [x] Stop using `/v0/auth/session/refresh`
- [x] Inject the current Supabase bearer token on protected requests
- [x] Refresh the Supabase session on `401`
- [x] Keep single-flight refresh behavior for concurrent `401` responses
- [x] Retry the failed request once after a successful refresh
- [x] Refresh and persist the latest current user after a successful Supabase session refresh to match Android parity
- [x] If refresh proves the session invalid, clear local auth state
- [x] Notify `UnauthorizedNotifier` on invalid refresh
- [x] Align transient refresh failure handling with Android by clearing local auth state on refresh failure
- [x] Decide whether to keep iOS transient refresh failures non-fatal or align to Android's current forced local sign-out behavior on refresh failure

### Callers and integrations to verify

- [x] `yama/Auth/AppAuthGateView.swift`
- [x] `yama/MapCore/MapShellController.swift`
- [x] `yama/Networking/MapLibreResourceNetworking.swift`
- [x] `yama/Networking/FeedbackAPI.swift`
- [x] `yama/Networking/AvailableRegionsRepository.swift`
- [x] `yama/Networking/BaseMapStylesRepository.swift`

---

## 7) Logout semantics

- [x] Update `yama/Auth/LogoutService.swift` or fold its behavior into the new Supabase auth repository
- [x] Perform best-effort remote Supabase sign-out
- [x] Always clear local Supabase session state
- [x] Always clear cached user state
- [x] Always clear cached Google credential state
- [x] Ensure remote sign-out failure does not block local sign-out completion

---

## 8) Remove obsolete auth endpoint plumbing

- [x] Review `yama/Networking/ServerEndpointBuilder.swift`
- [x] Remove auth endpoint helpers no longer needed by Supabase
- [x] Keep non-auth endpoint helpers used by app networking
- [x] Remove any now-unused auth-specific config helpers

### Likely obsolete endpoint helpers

- [x] `authPasswordlessStartURL()`
- [x] `authPasswordlessVerifyURL()`
- [x] `authThirdPartySignInUpURL()`
- [x] `authSessionRefreshURL()`
- [x] `authSignOutURL()`

---

## 9) Model and storage cleanup

- [x] Review whether `yama/Auth/SessionTokens.swift` is still needed
- [x] Review whether `yama/Auth/SecureTokenStore.swift` should be removed or replaced with full-session storage
- [x] Keep `yama/Auth/CachedUserStore.swift` for local user caching if still useful
- [x] Keep `yama/Auth/User.swift` aligned with Android parity expectations
- [x] Remove dead code left from the old manual auth implementation

---

## 10) Test updates

### Replace outdated tests

- [x] Replace SuperTokens-era assumptions in `yamaTests/SharedAuthenticatedHTTPClientTests.swift`
- [x] Replace endpoint-based auth assumptions in `yamaTests/NetworkingParityTests.swift`
- [x] Replace manual backend sign-in tests in `yamaTests/GoogleBackendSignInServiceTests.swift`
- [x] Update `yamaTests/AuthParityTests.swift` for Supabase parity

### Add or preserve coverage for required parity

- [x] Session restore success path
- [x] Session restore failure path
- [x] Failed restore clears local auth state
- [x] Email OTP request path
- [x] Email OTP verify path
- [x] Google sign-in passes nonce through correctly
- [x] Bearer token injection from Supabase session
- [x] Single-flight refresh behavior
- [x] Invalid refresh forces local sign-out and unauthorized notification
- [x] Transient refresh failure does not force local sign-out
- [x] Logout clears local state even when remote sign-out fails
- [x] Cached user remains in sync with auth state
- [x] Runtime server override remains compatible with auth wiring

---

## 11) Build and validation

- [x] Build the app successfully
- [x] Run unit tests successfully
- [ ] Verify sign-in with email OTP on device or simulator
- [ ] Verify sign-in with Google on device or simulator
- [ ] Verify app relaunch restores a valid Supabase session
- [ ] Verify protected requests still work after app relaunch
- [ ] Verify `401` refresh and retry behavior
- [ ] Verify invalid session forces sign-out
- [ ] Verify logout clears session and returns to signed-out UI

### Preferred commands

### Current validation notes

### Android parity follow-up tasks

- Remaining parity audit items to resolve:
  - None in code. Manual auth-flow validation items below still remain.

- App build passed with:
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' build`
- Unit tests passed with:
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' test -only-testing:yamaTests`
- Manual auth-flow validation items below still require an interactive simulator/device session with working backend credentials.
- Post-migration cleanup pass completed:
  - removed unused Supabase auth convenience/dead code paths
  - removed unused authenticated-client notifier plumbing
  - made MapLibre auth handler require explicit installation instead of constructing a default live client at static init time
  - revalidated targeted auth/networking repository tests after cleanup
- Additional parity follow-up completed:
  - OTP verify now rejects Supabase `user`-only responses and requires a returned session before entering signed-in state
  - post-`401` session refresh now refreshes and persists the latest current user before retrying with the new access token
  - Google nonce handling was corrected to match Android/Supabase expectations: iOS now hashes the locally generated nonce before requesting the Google ID token, validates that the returned token carries the hashed nonce claim, and still returns the raw nonce for the subsequent Supabase ID-token exchange
  - refresh failure handling now matches Android parity by clearing local auth state and notifying unauthorized listeners even when refresh fails transiently
  - access token lookup for protected requests now prefers Supabase's async valid-session API before falling back to the cached current session, so authenticated clients and MapLibre use the same guaranteed-valid JWT source as closely as possible on iOS
  - targeted validation passed: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' test -only-testing:yamaTests/SupabaseAuthRepositoryTests -only-testing:yamaTests/SharedAuthenticatedHTTPClientTests -only-testing:yamaTests/MapLibreResourceNetworkingTests`

- Build:
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' build`
- Test:
  - `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project yama.xcodeproj -scheme yama -destination 'platform=iOS Simulator,name=iPhone 17' test`

---

## Suggested implementation order

- [x] 1. Link Supabase package product and add runtime config
- [x] 2. Add shared Supabase client and Keychain-backed session persistence
- [x] 3. Add Supabase auth repository
- [x] 4. Update Google sign-in to return ID token plus nonce
- [x] 5. Migrate login flow controller and OTP models
- [x] 6. Migrate startup auth restore flow
- [x] 7. Replace authenticated HTTP client refresh behavior
- [x] 8. Update MapLibre and other protected networking integrations
- [x] 9. Rewrite and expand tests
- [x] 10. Remove old auth code and dead plumbing
- [ ] 11. Build, test, and manually validate main auth flows
