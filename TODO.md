### Post-cloud-only-plans changes

- [x] Shared plan/activity sync-status chip and full-width sync-action button. States: local only, synced, pending, syncing, failed, paused, removing, cloud copy removed.
- [x] Delete confirmation now defaults **local-only**. Add unchecked **Also delete cloud copy** opt-in. Applied Library and map picker flows.
    - [x] Local-only activity delete preserves remote copy. Cloud delete remains explicit; pending remote-delete retries retained.
- [x] Per-item loading guards for plan/activity restore and sync. Spinner blocks duplicate taps. Keep spinner until Library local state refresh completes; show success toast only after settled state.
    - [x] Does Map-screen sheets also use same spinner.
- [x] Cross-device activity deletion reconciliation: remote-missing synced activity becomes **Cloud copy removed**; clears remote version/content hash; Enable sync creates new cloud copy. Pending local deletes and missing local files excluded.
- [x] Local and cloud-only plans now share inferred region lists and interleave by **updated time ascending**; missing legacy timestamps sort last.
- [x] add prompt for disable sync

- [ ] list timestamps: parse/cache backend `created_at` and `updated_at` fields for both activities and plans; use existing field casing whether its camel or snake.
    - [ ] Show bottom-left secondary-text **Created** date on plan and activity cards (local and cloud-only).
    - [ ] Plans sort by updated at
    - [ ] Activities sort by create at.

- [ ] iOS still shows synced doc even after deleting cloud copy from different device
- [ ] does iOS re-enable sync also use the same UUID?
- [ ] pro gate
- [ ] pull to refresh on empty list doesn't work

