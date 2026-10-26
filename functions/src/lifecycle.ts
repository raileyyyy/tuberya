/**
 * When to create, escalate or re-mark an alert. Pure: no Firestore.
 *
 * Rules:
 *   1. A condition must last [triggerFrames] consecutive readings before it
 *      counts, so a single spike never raises an alert.
 *   2. Alerts are raised on the reading where a condition *becomes*
 *      sustained (an edge). While it stays sustained nothing new happens, so
 *      if an admin resolves an alert mid-condition it is not re-raised every
 *      5 s; the condition has to clear and return first.
 *   3. Only one alert is active per segment. A sustained leak upgrades an
 *      active "suspect" alert to "leak_detected" instead of duplicating it.
 *   4. Alerts never auto-resolve: a leak that comes and goes is still a
 *      leak. An admin resolves it in the app.
 */

import { Level } from "./detection";

export const SEVERITY_SUSPECT = "suspect";
export const SEVERITY_LEAK = "leak_detected";
export type Severity = typeof SEVERITY_SUSPECT | typeof SEVERITY_LEAK;

export const STATUS_ACTIVE = "active";

export interface AlertState {
  /** Consecutive readings at suspect level or worse (capped). */
  abnormalFrames: number;
  /** Consecutive readings at leak level (capped). */
  leakFrames: number;
  /** The alert this segment last raised; it may since have been resolved. */
  activeAlertId: string | null;
}

export const EMPTY_STATE: Readonly<AlertState> = Object.freeze({
  abnormalFrames: 0,
  leakFrames: 0,
  activeAlertId: null,
});

export interface Step {
  state: AlertState;
  /** This reading made the abnormal condition sustained. */
  abnormalEdge: boolean;
  /** This reading made the leak condition sustained. */
  leakEdge: boolean;
  leakSustained: boolean;
}

/**
 * Advances the counters by one reading. Counters stop at [triggerFrames]:
 * once a condition is sustained, further identical readings change nothing,
 * which also means no database write.
 */
export function advance(
  previous: AlertState,
  level: Level,
  triggerFrames: number,
): Step {
  const cap = (n: number) => Math.min(n, triggerFrames);
  const abnormalFrames = level === "normal" ? 0 : cap(previous.abnormalFrames + 1);
  const leakFrames = level === "leak" ? cap(previous.leakFrames + 1) : 0;
  return {
    state: { abnormalFrames, leakFrames, activeAlertId: previous.activeAlertId },
    abnormalEdge:
      previous.abnormalFrames < triggerFrames && abnormalFrames >= triggerFrames,
    leakEdge: previous.leakFrames < triggerFrames && leakFrames >= triggerFrames,
    leakSustained: leakFrames >= triggerFrames,
  };
}

export interface ActiveAlert {
  id: string;
  severity: string;
  status: string;
}

export type Decision =
  | { kind: "none" }
  | { kind: "create"; severity: Severity }
  | { kind: "escalate"; alertId: string }
  | { kind: "retrigger"; alertId: string };

/**
 * [current] is the alert named by `activeAlertId`, read only on an edge, or
 * null if there is none or it no longer exists.
 */
export function decide(step: Step, current: ActiveAlert | null): Decision {
  if (!step.abnormalEdge && !step.leakEdge) return { kind: "none" };

  const active = current !== null && current.status === STATUS_ACTIVE ? current : null;
  if (active === null) {
    return {
      kind: "create",
      severity: step.leakSustained ? SEVERITY_LEAK : SEVERITY_SUSPECT,
    };
  }
  if (step.leakSustained && active.severity !== SEVERITY_LEAK) {
    return { kind: "escalate", alertId: active.id };
  }
  // The condition came back while the alert is still open: note it, but do
  // not open a second alert.
  return { kind: "retrigger", alertId: active.id };
}

export function parseState(doc: unknown): AlertState {
  if (typeof doc !== "object" || doc === null) return { ...EMPTY_STATE };
  const row = doc as Record<string, unknown>;
  const count = (v: unknown) =>
    typeof v === "number" && Number.isInteger(v) && v >= 0 ? v : 0;
  return {
    abnormalFrames: count(row.abnormal_frames),
    leakFrames: count(row.leak_frames),
    activeAlertId:
      typeof row.active_alert_id === "string" && row.active_alert_id !== ""
        ? row.active_alert_id
        : null,
  };
}

export function sameState(a: AlertState, b: AlertState): boolean {
  return (
    a.abnormalFrames === b.abnormalFrames &&
    a.leakFrames === b.leakFrames &&
    a.activeAlertId === b.activeAlertId
  );
}
