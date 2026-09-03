# Activity cloud sync plan

## Scope

Private GPX only. Manual per-activity sync default. Settings adds `Automatic activity syncing`. Cloud-only activities infer region from bbox/centroid where possible.

## Slice 1 — Local activity cloud backup

Deliver manual enable/sync, update, and delete for existing local recordings.

1. Add activity routes, `ActivityCloudAPI`, models, raw GPX `Data` handling, and status mapping for `403`, `409`, `413`, and transient failures. Reuse authenticated transport and token refresh.
2. Add user-scoped durable sidecar state: client UUID, GPX hash/file reference, server version, sync state, and last error. Keep it consistent through save, import, rename, and confirmed delete/`404` cleanup.
3. Preserve imported GPX bytes without rewrite. Keep Yama-only region/recording metadata outside raw GPX. Existing recordings sync their current bytes without migration.
4. Add manual per-activity enable/disable/retry UI and coordinator. Use idempotent POST for first upload, PUT for changed bytes, persist returned version, and pause gated operations on `403`.
5. Tests: API routes/parsing/errors, exact byte preservation, UUID persistence across restart/rename, POST retry, PUT/version, delete convergence, entitlement pause.

## Slice 2 — Reconciliation and automatic sync

Deliver remote discovery/restoration, lifecycle sync, automatic mode, and resilient retry.

1. Reconcile remote list on Library load and foreground. Cache remote summaries; infer Library region from bbox/centroid.
2. Show cloud-only summaries and restore/download raw GPX only when opened or explicitly restored.
3. Add persisted bounded exponential backoff for network/5xx. Stop on invalid GPX/size, entitlement, and unresolved UUID-byte conflict; resume entitlement-paused work after server confirms Pro.
4. Add Settings `Automatic activity syncing`; queue new/changed recordings when enabled. Wire lifecycle, Library refresh, and sync-state/error UI through `MapShellController`, `LibraryStore`, and `LibraryDataLoader`.
5. Tests: local/remote reconciliation, cloud-only grouping/restoration, offline restart/backoff, `400`/`413` stop, `403` resume, `409` handling, automatic queueing.

## Android implementation guardrails

- **Never block local delete on network.** Delete local GPX and metadata first. For uploaded activities, retain durable per-user tombstone containing remote activity UUID/version; retry remote `DELETE` later. Remove tombstone only after `DELETE` succeeds or server returns `404`.
- **Route every delete path through same workflow.** Library and map/detail screens must not call local repository delete directly, or remote activities and sidecars orphan.
- **Remote list alone is insufficient.** Cache summaries, exclude activity IDs linked to local sidecars, display remaining cloud-only activities, and download GPX only after explicit restore/open. Preserve downloaded bytes; avoid overwrite by generating collision-safe local filename.
- **Automatic sync must queue mutations, not only retry existing sidecars.** Hook save, import, rename/edit, and foreground reconciliation. Default remains local-only while automatic setting disabled.
- **Backoff must terminate.** Persist retry count and next-at; retry only network/5xx. Stop automatic retry for `400`, `413`, invalid GPX, `409`, and exhausted attempts. `403` stays paused until confirmed Pro entitlement, then resume.
- **Surface state.** Show local, waiting, syncing, synced, paused, and failed states plus actionable retry/restore feedback. Keep cached cloud-only summaries visible offline.
- **Test delete convergence and offline paths.** Cover local delete while offline, later `DELETE` success/`404`, map/detail delete parity, cloud-only restore, filename collision, mutation queueing, terminal retry behavior, and entitlement resumption.
