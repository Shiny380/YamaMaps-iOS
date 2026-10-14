# GeoJSON Share Links — iOS Implementation Handoff

## Purpose

Implement the remaining **link-based GeoJSON document sharing** on iOS.

Direct user/member sharing is already implemented on `feature/doc-share`:
- owner/member roster
- viewer/editor/manager permissions
- add/update/remove members
- leave shared plan
- shared-plan Library filters and indicators
- viewer read-only behavior
- Save a copy
- collaborative `If-Match` conflict handling
- transient/cloud-only shared-plan handling

This handoff is specifically for **share links**. Link access must remain separate from direct user membership.

Baseline when this plan was written:
- iOS branch: `feature/doc-share` @ `44672cec7737691d7fd8c5f840dca97e56ddef7d`
- Server branch: `feature/doc-share` @ `a2029e2994608e35a402c06818e249af240a846b`

Always check/rebase against the latest branch before implementation.

---

## Product decisions — fixed

### Membership and link access are separate authorities

Direct sharing:
`geojson_document_members`

Link sharing:
`geojson_document_share_links`

Opening a link must **not** create a membership.

Do not implement a link-claim endpoint and do not convert a link recipient into a direct member.

### Revocation/expiry is global for that link

Every recipient relying on the same link token must lose remote access if that link is revoked or expires.

Direct memberships are independent and remain valid.

### Remember opened links locally

A valid opened link should remain in Yama's existing **Shared** library after the first open.

Keep implementation minimal:
- reuse `SavedCanvas` and existing canvas JSON persistence
- add optional `shareToken` to `SavedCanvasCloudState`
- do not create Core Data/SwiftData/keychain/new bookmark persistence for this

The token is not considered sensitive by the product owner. Store it in the existing persisted canvas JSON.

### Canonical user-facing URL

Use:

```text
https://yamamaps.com/share/plan/<document-id>?token=<share-token>
```

Do not expose an `api.yamamaps.com` URL to users.

---

# Backend contract

The backend support already exists on the server sharing branch.

No DB/schema changes should be needed for the iOS work.

## Authentication requirement

Share-token access currently still requires a logged-in Yama session.

GeoJSON GET handlers ultimately call `RequirePrincipal`.

Therefore:
- Universal Link may arrive before authentication
- keep the pending document ID/token
- let existing login complete
- automatically continue opening the pending share afterward

Do not design this as anonymous access.

## Share-link management

Only owner/direct manager can manage links.

### List

```http
GET /geojson/{document_id}/share-links
Authorization: ...
```

Response:

```json
{
  "shareLinks": [
    {
      "id": "uuid",
      "name": "Family trip",
      "token": "<plaintext-token>",
      "permission": "viewer",
      "expiresAt": null,
      "createdBy": "uuid",
      "createdAt": "2026-09-25T00:00:00Z"
    }
  ]
}
```

Only `viewer` and `editor` are valid link permissions.

### Create

```http
POST /geojson/{document_id}/share-links
Authorization: ...
Content-Type: application/json
```

Request:

```json
{
  "name": "Family trip",
  "permission": "viewer",
  "expiresAt": null
}
```

Response:

```json
{
  "id": "uuid",
  "name": "Family trip",
  "token": "<plaintext-token>",
  "permission": "viewer",
  "expiresAt": null,
  "createdBy": "uuid",
  "createdAt": "2026-09-25T00:00:00Z"
}
```

The plaintext token is returned on creation and when active links are listed, so any listed link can be reconstructed and copied/shared later.

### Edit

```http
PATCH /geojson/{document_id}/share-links/{link_id}
Authorization: ...
Content-Type: application/json
```

PATCH can update `name`, `expiresAt`, or both. Permission is not editable. Sending `"expiresAt": null` removes expiry; omitted fields remain unchanged. The app edit UI sends the current name and expiry together and replaces the local row with the complete object returned by the server.

### Revoke

```http
DELETE /geojson/{document_id}/share-links/{link_id}
Authorization: ...
```

Success: `204`.

## Token-authorized document operations

Header:

```http
X-GeoJSON-Share-Token: <token>
```

### Preferred open/validation request

```http
GET /geojson/{document_id}
Authorization: ...
X-GeoJSON-Share-Token: <token>
```

This returns full document metadata/content with effective permission.

### GeoJSON-only

```http
GET /geojson/{document_id}/geojson
Authorization: ...
X-GeoJSON-Share-Token: <token>
```

### Editor write

```http
PUT /geojson/{document_id}
Authorization: ...
X-GeoJSON-Share-Token: <token>
If-Match: "<version>"
Content-Type: application/geo+json
```

Existing HTTP 409 => sync conflict behavior remains valid.

## Not token-authorized

Do not send/use the token as a substitute for direct access on:
- member roster
- member mutation
- share-link management
- publishing
- document deletion

Link permission never reaches manager.

---

# iOS model/persistence changes

Primary files:
- `yama/Canvases/CanvasCloudModels.swift`
- `yama/Canvases/CanvasPersistence.swift`
- `yama/Networking/GeoJSONSharingModels.swift`

Add:

```swift
let shareToken: String?
```

to `SavedCanvasCloudState` / persisted `StoredCanvasCloudState`.

Use coding key:

```swift
case shareToken
```

Missing field decodes to nil for old records.

Meaning:
- nil: existing owned/direct-member access
- non-nil: this local plan may rely on link authorization

No keychain storage is required.

Avoid adding a separate persistence subsystem.

---

# Network layer changes

Primary files:
- `yama/Networking/GeoJSONCloudAPI.swift`
- `yama/Networking/GeoJSONCloudModels.swift`
- `yama/Networking/ServerEndpointBuilder.swift`

## Optional token on document calls

Introduce one helper for conditionally adding:

```swift
headers["X-GeoJSON-Share-Token"] = shareToken
```

Required token-aware methods:

```swift
func getPrivateDocument(
    documentID: String,
    shareToken: String? = nil
) async throws -> GeoJSONPrivateDocumentDetail

func downloadPrivateDocument(
    documentID: String,
    shareToken: String? = nil
) async throws -> String

func updatePrivateDocument(
    documentID: String,
    geoJSON: String,
    expectedVersion: Int?,
    shareToken: String? = nil
) async throws -> GeoJSONPrivateDocumentUpsertResponse
```

Use default nil to minimize churn in existing call sites/tests.

Do not add share token to delete or publish calls.

## Share-link models

Add models equivalent to:

```swift
struct GeoJSONDocumentShareLink: Equatable, Sendable, Identifiable {
    let id: String
    let name: String
    let token: String
    let permission: GeoJSONDocumentPermission
    let expiresAt: String?
    let createdBy: String?
    let createdAt: String
}
```

Validate that links only use `.viewer` or `.editor`.

## API methods

Add:
- `listDocumentShareLinks(documentID:)`
- `createDocumentShareLink(documentID:name:permission:expiresAt:)`
- `patchDocumentShareLink(documentID:linkID:name:expiresAt:)`
- `revokeDocumentShareLink(documentID:linkID:)`

Add endpoint builders:
- `/geojson/{id}/share-links`
- `/geojson/{id}/share-links/{linkID}`

Add parser/API tests for null expiry and required token on both list and create responses.

---

# Sharing management UI

Primary current UI:
- `yama/Canvases/PlanSharingUI.swift`
- existing `GeoJSONDocumentSharingSection`

Only owner/direct manager should see **Share links** management.

Do not expose it to a link-only viewer/editor.

Suggested structure:

```text
Sharing
  Direct
    [people]
    Add

  Link
    Family trip
    Viewer · No expiry · [overflow: Copy / Share / Edit / Revoke]

    Joey - Japan trip
    Editor · Expires 2 Oct · [overflow: Copy / Share / Edit / Revoke]
    Create link
```

Existing link rows should allow revoke, ideally via swipe action or menu with destructive confirmation.

## Create Link destination

Use navigation within the current Canvas Info `NavigationStack`.

Do **not** present another nested `.sheet` from the info sheet. This project already hit UIKit presentation conflicts from nested sheet presentation.

Create a dedicated small SwiftUI screen pushed by `NavigationLink`.

Fields:
- Permission:
  - Viewer default
  - Editor
- Expiry:
  - No expiry default
  - 1 day
  - 7 days
  - Custom date

Use a Picker/List radio/checkmark presentation consistent with current iOS settings UI. Custom expiry uses a date picker and sends the selected local date as an end-of-day timestamp.

After POST succeeds:
- construct public URL
- show a success/result screen
- provide:
  - `ShareLink` for native share sheet
  - Copy Link button using `UIPasteboard.general.string`
  - Done/back

Keep the immediate result screen for convenience even though the token is also recoverable later from the link list.

## Existing links

GET list on entering/refreshing Sharing for managers.

Display:
- permission
- expiry ("No expiry" or friendly date)
- optional creation date if useful

Existing listed links can reconstruct the canonical public URL from their returned token.

Each link also has a required owner-facing `name` (trimmed, 1-50 characters). POST requires it.

PATCH can update the owner-facing link name and expiry. The mobile edit UI keeps permission read-only and sends the current name plus current expiry together; `expiresAt: null` removes expiry.

Use a compact overflow menu per row:
- Copy link
- Share link
- Edit
- Revoke

Revoke:
- destructive confirmation
- DELETE
- remove/refresh row

---

# Universal Links

## Associated Domains

Current `yama/yama.entitlements` does not contain Associated Domains.

Add:

```text
applinks:yamamaps.com
```

under `com.apple.developer.associated-domains`.

Ensure Xcode signing capability remains valid for production provisioning.

## Website association file

Web/deployment team must serve:

```text
https://yamamaps.com/.well-known/apple-app-site-association
```

for the production Team ID + Bundle ID.

Limit matching paths/components to:

```text
/share/plan/*
```

where practical.

The site also needs a real fallback page at that route.

## App lifecycle handling

Primary files to review:
- `yama/yamaApp.swift`
- `yama/MapCore/AppShellView.swift`
- `yama/MapCore/MapShellController.swift`

Handle Universal Links in a single app-level coordinator, not deep inside the Library or map view.

Support:
- cold launch
- app already running
- app backgrounded

Use whichever lifecycle callback cleanly provides the webpage URL in this project:
- `.onOpenURL`
- and/or `.onContinueUserActivity(NSUserActivityTypeBrowsingWeb)`

Do not implement the parsing twice. Route both into one pure parser.

Typed model:

```swift
struct PendingGeoJSONShareLink: Equatable, Sendable {
    let documentID: String
    let token: String
}
```

Parser requirements:
- scheme https
- host yamamaps.com
- path /share/plan/{documentID}
- token query item required/non-empty

Unit test parser separately.

---

# Pending link across authentication

Server requires a user principal.

If Universal Link arrives while signed out:
1. parse and retain pending share
2. allow existing login flow
3. after authenticated app shell/controller is ready, consume pending share
4. open/save the remote shared plan
5. clear pending state only after success or explicit dismissal of terminal error

Prefer existing app state/persistence.

It does not need Keychain.

If root app/auth rebuilding would lose in-memory state, persist the small pending model in the simplest existing preferences/file mechanism until consumed.

---

# Opening and remembering the plan

## Reuse SavedCanvas

After validating the token, persist the fetched remote document as the existing `SavedCanvas` model with:

- remote document ID
- owner user ID
- effective permission
- remote version
- size
- drawings/content
- optional `shareToken`
- current sync metadata

This is a linked cache, not a copied/owned plan.

It should therefore automatically work with:
- existing local canvas storage
- offline use
- Shared filter
- read-only viewer UI
- editor sync/conflict behavior

Avoid creating a second "linked plan store."

## Dedupe by remote document ID

If a saved/local canvas already points to the same remote document:
- reuse/update it
- do not create a duplicate

If it is the current owner/direct-member canvas, merge access state.

---

# Reconciliation changes

Primary file:
- `yama/Canvases/GeoJSONSyncCoordinator.swift`

The existing private list only contains direct owner/member access.

Link-only plans will not appear in `GET /geojson/list`.

Therefore a local plan with `shareToken != nil` must have a different "missing from list" path.

## Algorithm

Fetch normal direct list as today.

### Canvas with no share token
No behavioral change.

### Token-backed canvas also appears in direct list
The user has both direct and link access.

Keep one canvas.

If token remains valid and grants higher effective permission, it may continue to be used.

If token becomes invalid but direct access still exists:
- clear `shareToken`
- fall back to direct owner/member permission
- keep the plan

Do not remove a directly accessible plan just because a stored link was revoked.

### Token-backed canvas absent from direct list
Validate with:

```http
GET /geojson/{id}
X-GeoJSON-Share-Token: token
```

Success:
- update owner/permission/version
- reconcile remote content using current version logic

Network/offline error:
- keep cached plan
- keep token
- preserve offline usability
- do not label as revoked

Definitive access/not-found result:
- token is revoked/expired/invalid or document is deleted
- stop exposing it as an accessible Shared document
- remove the linked local cache/relationship
- if open, dismiss/exit with:
  - "This share link has expired or been revoked."
- do not silently turn it into a local owned copy

A device that stays offline cannot learn about revocation until it reconnects. That is acceptable for this offline-first app.

## Editor sync

For link editor:
- PUT with token
- If-Match with version
- existing 409 conflict path

For viewer:
- existing edit guards stay active
- never write
- Save a copy remains the explicit way to make an independent plan

---

# Access capability/UI rules

A plan can be:
1. owner
2. direct member
3. link-only
4. direct member + token

Avoid checking only `ownerUserID != userID`.

Add a small central access/capability helper.

For link-only:
- viewer/editor label visible
- no member roster request
- no Add People
- no Share Links management
- no publish
- no remote delete
- Save a copy allowed
- local remove allowed

For direct manager:
- existing sharing UI
- share-link management allowed

For direct viewer/editor:
- existing member roster rules
- no share-link management

For direct access + token:
- keep direct roster behavior
- effective editing may use link token if needed

---

# Library behavior

No new Library tab.

Remembered link-backed plans use the existing plan rows and should naturally match **Shared**.

Requirements:
- appears after first valid open
- survives app relaunch
- no duplicate row for same remote document
- local remove forgets cached link-backed plan only
- local remove does not revoke link
- owner/manager revocation is done only in Share Links management

If link validation later fails, remove/unavailable the row after authoritative server response.

---

# Error UX

Use deliberate messages.

### Invalid URL
"Invalid share link."

### Auth required
Route to login; do not surface raw 401.

### Revoked/expired/deleted
"This share link has expired or been revoked."

### Offline
Use cached plan and existing offline/sync status. Do not interpret network failure as revocation.

### Viewer edit
Existing read-only behavior.

### Editor version conflict
Existing conflict UI.

Do not expose raw server error bodies in normal UI.

---

# Tests

## URL/deep-link parser

Swift Testing:
- valid URL
- wrong host
- non-HTTPS
- wrong path
- missing document ID
- missing/empty token
- extra query parameters
- percent encoding

## Persistence

- `shareToken` encodes/decodes
- legacy stored canvas without token still decodes

## Network

- detail GET sends token
- GeoJSON GET sends token
- PUT sends token + If-Match
- nil token omits header
- share-link GET/POST/PATCH/DELETE endpoint construction
- create response name/token parsed
- list response name/token parsed
- PATCH supports null and future non-null expiry
- list null expiry parsed
- name validation enforces 1-50 characters

## Reconciliation

- token-backed doc absent from list is validated individually
- offline error retains cached doc
- invalid token removes link-only access
- invalid token + direct membership falls back to direct
- viewer never uploads
- editor token write preserves conflict behavior
- no duplicate remote document IDs

## Capability/UI model

- link-only editor cannot manage people/links/publish
- direct manager can
- direct member + token still has one row

## UI/manual

- create viewer link
- create editor link
- native ShareLink sends canonical URL
- revoke confirmation
- cold Universal Link launch
- warm Universal Link
- signed-out link resumes after sign-in
- viewer opens read-only
- editor edits and syncs
- link plan persists under Shared after relaunch
- offline cached access works
- revoked token disappears/fails after online validation
- direct member remains after link revoked
- existing member-sharing features remain intact

---

# Website / deployment dependency

Another repo/team must provide:

## AASA

```text
https://yamamaps.com/.well-known/apple-app-site-association
```

with:
- production Team ID
- Yama bundle ID
- route matching `/share/plan/*`

No redirect for the AASA file.

## Fallback page

```text
https://yamamaps.com/share/plan/<document-id>?token=<token>
```

Should:
- identify Yama
- explain a plan was shared
- offer App Store / Play Store links
- offer Open in Yama where appropriate

The same canonical URL should be what the apps create/share.

---

# Recommended implementation sequence

1. Add network models + share-link endpoints/tests.
2. Add `shareToken` to cloud state persistence/tests.
3. Add token-aware detail/download/PUT/tests.
4. Implement token-backed reconciliation.
5. Add capability distinction for link-only vs direct access.
6. Add Universal Link parser and app-level dispatch.
7. Add pending-link-through-auth.
8. Persist/open valid link as SavedCanvas.
9. Add Share Links management UI.
10. Add Create Link navigation screen/result/native ShareLink.
11. Add Associated Domains.
12. Coordinate AASA + website fallback.
13. Run full test/build suite and manual cold/warm/offline/revocation testing.

---

# Definition of done

Complete when:

- owner/manager can create viewer/editor links
- created URL can be copied/shared natively
- active links can be listed/revoked
- Universal Link opens Yama
- signed-out user resumes link after login
- valid link opens correct remote document
- opened link remains in Shared across relaunch
- cached linked plan works offline
- viewer stays read-only
- editor PUT uses token + If-Match
- link revocation/expiry removes token-only remote access after online validation
- direct membership is unaffected by revoking a link
- opening a link never creates a server membership
- no duplicate Library item exists for a document
- no regression to existing direct member sharing, publish, sync or offline behavior
