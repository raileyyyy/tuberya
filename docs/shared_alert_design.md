# Future design: shared incidents from an approved publisher

Status: proposal only. Nothing in this document is implemented or deployed. The current milestone keeps incidents on each device (see [detection_policy.md](detection_policy.md#where-incidents-and-notifications-live)) and does not change who may write `alerts` or inbox entries.

## Why incidents are device-local today

- The published `firestore.rules` deny client creation of `alerts/{id}` and `profiles/{uid}/notifications/{id}`. Only the server function (Admin SDK) could write them, and it is not deployed because billing is disabled.
- Opening those collections to every signed-in client would let any resident fabricate, duplicate or suppress household alerts. This milestone does not weaken the rules.

Consequences of the current design: no cross-device synchronization, no closed-app detection, resident-device incidents are resolvable only by an administrator on that device, and no FCM push for locally detected incidents.

## Option A — deploy the server function (preferred when billing allows)

Port the app classifier (`lib/core/detection`, `lib/core/monitoring`) to `functions/src`, including the review fixes: frame identity and ordering inside the transaction, gap breaks, Insufficient Data for empty frames, and the three-of-three policy. The Admin SDK writes `alerts`, `alert_state` and inbox entries; clients keep read and admin-resolve permissions only. This gives closed-app detection and FCM push. It requires the Blaze plan and is outside the current scope.

## Option B — an approved client publisher (no billing)

One designated, always-on device (for example an administrator's phone or a tablet at the site) runs the app classifier and is the only client allowed to write shared incidents for its household.

### Authorization

- `publishers/{householdId}` holds `{uid, approved_by, approved_at}`. Only admins may create, update or delete it (`isAdmin()` plus field validation).
- `alerts/{alertId}` create is allowed only when `request.auth.uid == get(/publishers/$(householdId)).data.uid`, the publisher's profile is approved, and the document passes strict validation: `hasOnly` field list, `severity in ['suspect','leak_detected']`, `status == 'active'`, `created_by == request.auth.uid`, `source == 'app_classifier'`, `triggered_at == request.time`, bounded strings for explanation and versions, and numeric readings within physical ranges.
- The publisher may update only `last_observed_at`, `escalated_at`, `severity` (suspect → leak_detected only), `recurrence_count` (+1 only) and `evidence`. It may not resolve. Resolution stays admin-only, unchanged.
- Residents keep read access by household (`inMyHousehold`).

### Concurrent writers and deduplication

- `segment_state/{householdId}_{segmentId}` stores `{active_alert_id, version, armed}`. Creating an alert and setting `active_alert_id` happen in one transaction; the rule uses `getAfter()`/`existsAfter()` so an alert can be created only together with a state update that points to it, and only when the previous `active_alert_id` is null or refers to a resolved alert. This enforces one active incident per segment even if two publishers or two app instances race.
- The alert ID is deterministic: `{householdId}_{segmentId}_{firstObservationServerMs}`. A retried write produces the same ID, so `create` fails instead of duplicating.
- Each escalation or recurrence update carries `expected_version`; the rule requires `request.resource.data.version == resource.data.version + 1`.
- If an administrator resolves an alert while the publisher's transaction is pending, the transaction retries, sees the resolved alert and follows the rearm rules.

### Inbox without server fan-out

Instead of writing one inbox document per user (which needs the server), each client derives its inbox from the shared alerts it can read and stores per-user read markers at `profiles/{uid}/alert_reads/{alertId}` (owner-writable, `hasOnly(['read_at'])`). The existing server inbox remains for a future deployed function.

### Limits that remain

- A client publisher is less trustworthy than a server: a modified app on that device could publish false incidents. Rules can restrict who publishes and what fields look like, not whether the classification is honest.
- The ESP32 writes to Realtime Database without authentication (`tuberya_final.ino` uses `NoAuth` and relies on open RTDB rules). Any shared incident is only as trustworthy as that unauthenticated telemetry. Device credentials and RTDB rules need their own work.
- Detection still stops when the publisher's app is closed or the device is offline; no FCM push is sent without a server.

## Verification plan

Extend `tool/firestore_rules_check.mjs` (emulator only) with: publisher create allowed; non-publisher and resident create denied; second active alert for the same segment denied; duplicate deterministic ID denied; publisher resolve denied; admin resolve allowed; version skips denied; read markers owner-only. Add Dart tests for the publisher's transaction and retry behaviour against the emulator before any deployment.
