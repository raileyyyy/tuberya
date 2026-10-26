/**
 * The Firestore `alerts/{alertId}` document. The Flutter app reads it with
 * `LeakAlert.fromDocument` (lib/models/leak_alert.dart); field names are
 * shared with test/fixtures/alert_document.json, which both sides test.
 */

import { AlertConfig } from "./config";
import { Evaluation, Indicator } from "./detection";
import { SEVERITY_LEAK, STATUS_ACTIVE, Severity } from "./lifecycle";

export interface AlertTarget {
  householdId: string;
  segmentId: string;
  segmentLabel: string;
}

/** The single segment tuberya_final.ino monitors; matches the app's seed. */
export const DEFAULT_TARGET: Readonly<AlertTarget> = Object.freeze({
  householdId: "household-1",
  segmentId: "segment-1",
  segmentLabel: "Main Line (Sensor A - Sensor B)",
});

export const SOURCE_PATH = "water_monitoring/current";

/** Dates are JS Dates; the Admin SDK stores them as Firestore Timestamps. */
export type AlertDocument = Record<string, unknown>;

export function buildAlertDocument(
  evaluation: Evaluation,
  severity: Severity,
  target: AlertTarget,
  config: AlertConfig,
): AlertDocument {
  return {
    household_id: target.householdId,
    pipe_segment_id: target.segmentId,
    segment_label: target.segmentLabel,
    location_estimate: {
      kind: "segment",
      segment_id: target.segmentId,
      distance_from_a_m: null,
      hardware_validated: false,
    },
    severity,
    status: STATUS_ACTIVE,
    triggered_at: evaluation.at,
    last_triggered_at: evaluation.at,
    escalated_at: null,
    resolved_at: null,
    resolved_by: null,
    created_by: "system",
    source: SOURCE_PATH,
    ...describe(evaluation, severity, config),
    detection: {
      trigger_frames: config.policy.triggerFrames,
      min_groups_for_leak: config.policy.minGroupsForLeak,
      thresholds_provisional: true,
    },
  };
}

/** The fields rewritten when a suspect alert is escalated to a leak. */
export function escalationUpdate(
  evaluation: Evaluation,
  config: AlertConfig,
): AlertDocument {
  return {
    severity: SEVERITY_LEAK,
    escalated_at: evaluation.at,
    last_triggered_at: evaluation.at,
    ...describe(evaluation, SEVERITY_LEAK, config),
  };
}

function describe(
  evaluation: Evaluation,
  severity: Severity,
  config: AlertConfig,
): AlertDocument {
  const r = evaluation.readings;
  return {
    explanation: explain(evaluation, severity, config),
    suggested_action:
      severity === SEVERITY_LEAK
        ? "Shut off the main valve and inspect the pipe segment between " +
          "Sensor A and Sensor B immediately."
        : "Monitor the segment between Sensor A and Sensor B; inspect it " +
          "if the condition persists.",
    inactive_hours: evaluation.inactiveHours,
    indicators: evaluation.indicators.map((i) => ({
      id: i.id,
      label: i.label,
      level: i.level,
      value: round(i.value),
      unit: i.unit,
      suspect_at: round(i.suspectAt),
      leak_at: round(i.leakAt),
    })),
    readings: {
      flow_in_lpm: r.flowInLpm,
      flow_out_lpm: r.flowOutLpm,
      pressure_psi: r.pressurePsi,
      vibration_a_rms_m_s2: r.vibrationARmsMs2,
      vibration_b_rms_m_s2: r.vibrationBRmsMs2,
    },
  };
}

/** e.g. "Leak-level readings from 2 sensor types for 3 consecutive
 * readings during inactive hours: inlet flow 5.40 L/min (leak level
 * 5.00 L/min); vibration RMS at Sensor A 2.30 m/s² (leak level 2.00 m/s²)." */
export function explain(
  evaluation: Evaluation,
  severity: Severity,
  config: AlertConfig,
): string {
  const wanted = severity === SEVERITY_LEAK ? "leak" : null;
  const shown = evaluation.indicators.filter((i) =>
    wanted === "leak" ? i.level === "leak" : i.level !== "normal",
  );
  const groups = new Set(shown.map((i) => i.group)).size;
  const frames = config.policy.triggerFrames;
  const when = evaluation.inactiveHours ? " during inactive hours" : "";
  const lead =
    severity === SEVERITY_LEAK
      ? `Leak-level readings from ${groups} sensor types`
      : `Readings above the suspect level`;
  const details = shown.map(describeIndicator).join("; ");
  return `${lead} for ${frames} consecutive readings${when}: ${details}.`;
}

function describeIndicator(i: Indicator): string {
  const label = i.label.charAt(0).toLowerCase() + i.label.slice(1);
  const threshold = i.level === "leak" ? i.leakAt : i.suspectAt;
  return (
    `${label} ${format(i.value)} ${i.unit} ` +
    `(${i.level} level ${format(threshold)} ${i.unit})`
  );
}

function format(value: number): string {
  return value.toFixed(2);
}

function round(value: number): number {
  return Math.round(value * 1000) / 1000;
}
