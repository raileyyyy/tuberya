/**
 * Evaluates one `/water_monitoring/current` frame from tuberya_final.ino.
 *
 * Each sensor reading becomes an indicator at "normal", "suspect" or "leak"
 * level. The frame's overall level needs corroboration: "leak" only when
 * enough different sensor types are at leak level at once (default 2 of
 * flow, pressure and vibration); one abnormal sensor alone is "suspect".
 */

import {
  AlertConfig,
  InactiveHours,
  finiteNumber,
  isRecord,
} from "./config";

export type Level = "normal" | "suspect" | "leak";
export type IndicatorGroup = "flow" | "pressure" | "vibration";
export type IndicatorId = "flow_in" | "pressure" | "vibration_a" | "vibration_b";

export interface Indicator {
  id: IndicatorId;
  group: IndicatorGroup;
  /** Human-readable, e.g. "Vibration RMS at Sensor A". */
  label: string;
  level: Level;
  /** The compared quantity: flow, pressure *drop*, or vibration RMS. */
  value: number;
  unit: string;
  /** Effective thresholds after the inactive-hours boost. */
  suspectAt: number;
  leakAt: number;
}

/** The values read from a frame. Null means absent or unavailable. */
export interface FrameReadings {
  flowInLpm: number | null;
  flowOutLpm: number | null;
  pressurePsi: number | null;
  vibrationARmsMs2: number | null;
  vibrationBRmsMs2: number | null;
  /** Firebase server time the board's write landed, ms since epoch. */
  timestampMs: number | null;
}

export interface Evaluation {
  level: Level;
  /** Every indicator that could be evaluated, abnormal or not. */
  indicators: Indicator[];
  /** Why some indicators were not evaluated. */
  skipped: string[];
  inactiveHours: boolean;
  readings: FrameReadings;
  /** The instant the evaluation refers to. */
  at: Date;
}

/** Reads the frame shape written by `buildPayload` in tuberya_final.ino. */
export function readFrame(value: unknown): FrameReadings | null {
  if (!isRecord(value)) return null;

  const flow = (key: string): number | null => {
    const block = value[key];
    return isRecord(block) ? finiteNumber(block.flow_rate_lpm) : null;
  };
  const vibration = (key: string): number | null => {
    const block = value[key];
    if (!isRecord(block) || block.available !== true) return null;
    return finiteNumber(block.rms_m_s2);
  };
  const pressure = isRecord(value.pressure) ? value.pressure : null;

  return {
    flowInLpm: flow("flow_in"),
    flowOutLpm: flow("flow_out"),
    pressurePsi:
      pressure !== null && pressure.available === true
        ? finiteNumber(pressure.pressure_psi)
        : null,
    vibrationARmsMs2: vibration("vibration_a"),
    vibrationBRmsMs2: vibration("vibration_b"),
    timestampMs: finiteNumber(value.timestamp),
  };
}

/** Minutes after local midnight at [at] in [timeZone]. */
export function localMinuteOfDay(at: Date, timeZone: string): number {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(at);
  const hour = Number(parts.find((p) => p.type === "hour")?.value);
  const minute = Number(parts.find((p) => p.type === "minute")?.value);
  return hour * 60 + minute;
}

/** Whether [at] falls in the inactive window; handles windows past midnight. */
export function isWithinInactiveHours(
  at: Date,
  hours: InactiveHours,
  timeZone: string,
): boolean {
  if (!hours.enabled || hours.startMinute === hours.endMinute) return false;
  const minute = localMinuteOfDay(at, timeZone);
  return hours.startMinute < hours.endMinute
    ? minute >= hours.startMinute && minute < hours.endMinute
    : minute >= hours.startMinute || minute < hours.endMinute;
}

export function levelFor(value: number, suspectAt: number, leakAt: number): Level {
  if (value >= leakAt) return "leak";
  if (value >= suspectAt) return "suspect";
  return "normal";
}

/** Corroboration rule; see the file comment. */
export function overallLevel(
  indicators: readonly Indicator[],
  minGroupsForLeak: number,
): Level {
  const leakGroups = new Set(
    indicators.filter((i) => i.level === "leak").map((i) => i.group),
  );
  if (leakGroups.size >= minGroupsForLeak) return "leak";
  return indicators.some((i) => i.level !== "normal") ? "suspect" : "normal";
}

/**
 * Evaluates [readings] at instant [at].
 *
 * Inactive hours change the rules in two ways, following the app's
 * existing definitions:
 *   - Flow is only an indicator inside the window ("sustained flow during
 *     quiescent periods is suspect"); daytime flow is normal water use.
 *   - Pressure and vibration thresholds are divided by the boost multiplier
 *     ("alerts are more sensitive during these times").
 */
export function evaluateReadings(
  readings: FrameReadings,
  config: AlertConfig,
  at: Date,
): Evaluation {
  const t = config.thresholds;
  const inactive = isWithinInactiveHours(at, config.inactiveHours, config.timeZone);
  const boost = inactive ? config.inactiveHours.boostMultiplier : 1;
  const indicators: Indicator[] = [];
  const skipped: string[] = [];

  const add = (
    id: IndicatorId,
    group: IndicatorGroup,
    label: string,
    value: number,
    unit: string,
    suspectAt: number,
    leakAt: number,
  ) =>
    indicators.push({
      id,
      group,
      label,
      value,
      unit,
      suspectAt,
      leakAt,
      level: levelFor(value, suspectAt, leakAt),
    });

  if (!inactive) {
    skipped.push("Flow is only checked during inactive hours.");
  } else if (readings.flowInLpm === null) {
    skipped.push("Flow reading missing.");
  } else {
    add("flow_in", "flow", "Inlet flow", readings.flowInLpm, "L/min", t.flowSuspectLpm, t.flowLeakLpm);
  }

  if (readings.pressurePsi === null) {
    skipped.push("Pressure sensor unavailable.");
  } else {
    add(
      "pressure",
      "pressure",
      "Pressure drop",
      t.pressureBaselinePsi - readings.pressurePsi,
      "PSI",
      t.pressureDropSuspectPsi / boost,
      t.pressureDropLeakPsi / boost,
    );
  }

  for (const [id, label, rms] of [
    ["vibration_a", "Vibration RMS at Sensor A", readings.vibrationARmsMs2],
    ["vibration_b", "Vibration RMS at Sensor B", readings.vibrationBRmsMs2],
  ] as const) {
    if (rms === null) {
      skipped.push(`${label.replace("Vibration RMS at ", "")} unavailable.`);
    } else {
      add(id, "vibration", label, rms, "m/s²", t.vibrationSuspectMs2 / boost, t.vibrationLeakMs2 / boost);
    }
  }

  return {
    level: overallLevel(indicators, config.policy.minGroupsForLeak),
    indicators,
    skipped,
    inactiveHours: inactive,
    readings,
    at,
  };
}

/**
 * Reads and evaluates a raw database value. Returns null when the value is
 * not a frame. The frame's own server timestamp is preferred over
 * [fallbackTime] so inactive hours follow when the reading was taken.
 */
export function evaluateFrame(
  value: unknown,
  config: AlertConfig,
  fallbackTime: Date,
): Evaluation | null {
  const readings = readFrame(value);
  if (readings === null) return null;
  const at =
    readings.timestampMs !== null ? new Date(readings.timestampMs) : fallbackTime;
  return evaluateReadings(readings, config, at);
}
