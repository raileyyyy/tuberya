/**
 * Applies one frame to Firestore inside a transaction, so overlapping
 * invocations (the board writes every 5 s, deliveries may be retried) can
 * never create two alerts for the same condition.
 *
 * Firestore usage per frame: 1 read of the state document; the alert is read
 * only on an edge; writes happen only when something changed. A segment that
 * stays normal costs no writes at all.
 */

import type { Firestore } from "firebase-admin/firestore";

import { AlertConfig, parseConfig } from "./config";
import {
  AlertTarget,
  DEFAULT_TARGET,
  buildAlertDocument,
  escalationUpdate,
} from "./alert_document";
import { Evaluation, evaluateFrame } from "./detection";
import {
  ActiveAlert,
  Decision,
  advance,
  decide,
  parseState,
  sameState,
} from "./lifecycle";

export const ALERTS_COLLECTION = "alerts";
export const STATE_COLLECTION = "alert_state";
export const CONFIGS_COLLECTION = "configs";

export interface ProcessResult {
  decision: Decision;
  evaluation: Evaluation | null;
  alertId: string | null;
  warnings: string[];
}

const CONFIG_TTL_MS = 60_000;
let cachedConfig:
  | { householdId: string; fetchedAt: number; config: AlertConfig; warnings: string[] }
  | null = null;

/** Reads `configs/{householdId}`, cached briefly across warm invocations. */
export async function loadConfig(
  db: Firestore,
  householdId: string,
  now = Date.now(),
): Promise<{ config: AlertConfig; warnings: string[] }> {
  if (
    cachedConfig !== null &&
    cachedConfig.householdId === householdId &&
    now - cachedConfig.fetchedAt < CONFIG_TTL_MS
  ) {
    return cachedConfig;
  }
  const snapshot = await db.collection(CONFIGS_COLLECTION).doc(householdId).get();
  const parsed = parseConfig(snapshot.data());
  cachedConfig = { householdId, fetchedAt: now, ...parsed };
  return parsed;
}

export async function processFrame(
  db: Firestore,
  value: unknown,
  eventTime: Date,
  target: AlertTarget = DEFAULT_TARGET,
): Promise<ProcessResult> {
  const { config, warnings } = await loadConfig(db, target.householdId);
  const evaluation = evaluateFrame(value, config, eventTime);
  if (evaluation === null) {
    return { decision: { kind: "none" }, evaluation: null, alertId: null, warnings };
  }

  const alerts = db.collection(ALERTS_COLLECTION);
  const stateRef = db
    .collection(STATE_COLLECTION)
    .doc(`${target.householdId}_${target.segmentId}`);

  return db.runTransaction(async (tx) => {
    // All reads first, as Firestore transactions require.
    const stateSnapshot = await tx.get(stateRef);
    const previous = parseState(stateSnapshot.data());
    const step = advance(previous, evaluation.level, config.policy.triggerFrames);

    let current: ActiveAlert | null = null;
    if ((step.abnormalEdge || step.leakEdge) && previous.activeAlertId !== null) {
      const alertSnapshot = await tx.get(alerts.doc(previous.activeAlertId));
      if (alertSnapshot.exists) {
        current = {
          id: alertSnapshot.id,
          severity: String(alertSnapshot.get("severity")),
          status: String(alertSnapshot.get("status")),
        };
      }
    }

    const decision = decide(step, current);
    let next = step.state;
    let alertId: string | null = null;

    switch (decision.kind) {
      case "create": {
        const ref = alerts.doc();
        tx.set(ref, buildAlertDocument(evaluation, decision.severity, target, config));
        next = { ...next, activeAlertId: ref.id };
        alertId = ref.id;
        break;
      }
      case "escalate":
        tx.update(alerts.doc(decision.alertId), escalationUpdate(evaluation, config));
        alertId = decision.alertId;
        break;
      case "retrigger":
        tx.update(alerts.doc(decision.alertId), {
          last_triggered_at: evaluation.at,
        });
        alertId = decision.alertId;
        break;
      case "none":
        break;
    }

    if (!sameState(previous, next)) {
      tx.set(stateRef, {
        abnormal_frames: next.abnormalFrames,
        leak_frames: next.leakFrames,
        active_alert_id: next.activeAlertId,
        updated_at: evaluation.at,
      });
    }

    return { decision, evaluation, alertId, warnings };
  });
}
