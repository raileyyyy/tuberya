/**
 * Alert configuration: thresholds, inactive hours and the trigger policy.
 *
 * Defaults mirror the Flutter app so both sides agree:
 *   - thresholds      ← lib/core/constants/sensor_thresholds.dart
 *   - inactive hours  ← lib/models/sensing_schedule.dart (SensingSchedule.defaults)
 *   - household       ← lib/core/constants/app_constants.dart
 * test/unit/parity.test.ts fails if they drift apart.
 *
 * The threshold values are the app's existing PLACEHOLDERS. None has been
 * calibrated against the rig, so alerts are provisional until they are.
 */

export interface AlertThresholds {
  /** Inlet flow during inactive hours, L/min. */
  flowSuspectLpm: number;
  flowLeakLpm: number;
  /** Pressure drop below the baseline, PSI. */
  pressureBaselinePsi: number;
  pressureDropSuspectPsi: number;
  pressureDropLeakPsi: number;
  /** Windowed vibration RMS from the firmware, m/s². */
  vibrationSuspectMs2: number;
  vibrationLeakMs2: number;
}

export const DEFAULT_THRESHOLDS: Readonly<AlertThresholds> = Object.freeze({
  flowSuspectLpm: 2.0,
  flowLeakLpm: 5.0,
  // "based on a 70 PSI baseline" in sensor_thresholds.dart. Check it against
  // the rig's real line pressure before relying on pressure alerts.
  pressureBaselinePsi: 70.0,
  pressureDropSuspectPsi: 10.0,
  pressureDropLeakPsi: 25.0,
  vibrationSuspectMs2: 0.8,
  vibrationLeakMs2: 2.0,
});

/** Times are minutes after local midnight. The window may wrap midnight. */
export interface InactiveHours {
  enabled: boolean;
  startMinute: number;
  endMinute: number;
  /** Pressure and vibration thresholds are divided by this in the window. */
  boostMultiplier: number;
}

export const DEFAULT_INACTIVE_HOURS: Readonly<InactiveHours> = Object.freeze({
  enabled: true,
  startMinute: 22 * 60,
  endMinute: 6 * 60,
  boostMultiplier: 2.0,
});

/** PROVISIONAL: chosen for a 5 s upload interval, not tuned on hardware. */
export interface AlertPolicy {
  /** Consecutive abnormal readings before an alert is raised (3 ≈ 15 s). */
  triggerFrames: number;
  /** Distinct sensor types (flow, pressure, vibration) that must all be at
   * leak level before an alert is "leak_detected" rather than "suspect". */
  minGroupsForLeak: number;
}

export const DEFAULT_POLICY: Readonly<AlertPolicy> = Object.freeze({
  triggerFrames: 3,
  minGroupsForLeak: 2,
});

/** Inactive hours are local times. The household is in Quezon City. */
export const DEFAULT_TIME_ZONE = "Asia/Manila";

export interface AlertConfig {
  thresholds: AlertThresholds;
  inactiveHours: InactiveHours;
  policy: AlertPolicy;
  timeZone: string;
}

export function defaultConfig(): AlertConfig {
  return {
    thresholds: { ...DEFAULT_THRESHOLDS },
    inactiveHours: { ...DEFAULT_INACTIVE_HOURS },
    policy: { ...DEFAULT_POLICY },
    timeZone: DEFAULT_TIME_ZONE,
  };
}

/**
 * Reads the household's `configs/{householdId}` document.
 *
 * The schedule fields are the ones the app's System Config screen already
 * saves (`inactive_start`, `inactive_end`, `boost_multiplier`, `is_enabled`).
 * `alert_thresholds`, `alert_policy` and `timezone` are optional overrides.
 * An invalid value is ignored with a warning instead of failing the alert.
 */
export function parseConfig(doc: unknown): {
  config: AlertConfig;
  warnings: string[];
} {
  const config = defaultConfig();
  const warnings: string[] = [];
  if (!isRecord(doc)) return { config, warnings };

  const start = parseClock(doc.inactive_start);
  const end = parseClock(doc.inactive_end);
  if (doc.inactive_start !== undefined && start === null) {
    warnings.push(`Ignored inactive_start "${String(doc.inactive_start)}".`);
  }
  if (doc.inactive_end !== undefined && end === null) {
    warnings.push(`Ignored inactive_end "${String(doc.inactive_end)}".`);
  }
  if (start !== null) config.inactiveHours.startMinute = start;
  if (end !== null) config.inactiveHours.endMinute = end;
  if (typeof doc.is_enabled === "boolean") {
    config.inactiveHours.enabled = doc.is_enabled;
  }
  const boost = finiteNumber(doc.boost_multiplier);
  if (boost !== null && boost >= 1) {
    config.inactiveHours.boostMultiplier = boost;
  } else if (doc.boost_multiplier !== undefined) {
    warnings.push("Ignored boost_multiplier: it must be a number ≥ 1.");
  }

  if (typeof doc.timezone === "string") {
    if (isValidTimeZone(doc.timezone)) {
      config.timeZone = doc.timezone;
    } else {
      warnings.push(`Ignored unknown timezone "${doc.timezone}".`);
    }
  }

  if (isRecord(doc.alert_thresholds)) {
    const t = doc.alert_thresholds;
    const merged: AlertThresholds = {
      flowSuspectLpm: pick(t.flow_suspect_lpm, config.thresholds.flowSuspectLpm),
      flowLeakLpm: pick(t.flow_leak_lpm, config.thresholds.flowLeakLpm),
      pressureBaselinePsi: pick(
        t.pressure_baseline_psi,
        config.thresholds.pressureBaselinePsi,
      ),
      pressureDropSuspectPsi: pick(
        t.pressure_drop_suspect_psi,
        config.thresholds.pressureDropSuspectPsi,
      ),
      pressureDropLeakPsi: pick(
        t.pressure_drop_leak_psi,
        config.thresholds.pressureDropLeakPsi,
      ),
      vibrationSuspectMs2: pick(
        t.vibration_suspect_m_s2,
        config.thresholds.vibrationSuspectMs2,
      ),
      vibrationLeakMs2: pick(
        t.vibration_leak_m_s2,
        config.thresholds.vibrationLeakMs2,
      ),
    };
    const problem = validateThresholds(merged);
    if (problem === null) {
      config.thresholds = merged;
    } else {
      warnings.push(`Ignored alert_thresholds: ${problem}`);
    }
  }

  if (isRecord(doc.alert_policy)) {
    const frames = finiteNumber(doc.alert_policy.trigger_frames);
    if (frames !== null && Number.isInteger(frames) && frames >= 1) {
      config.policy.triggerFrames = frames;
    } else if (doc.alert_policy.trigger_frames !== undefined) {
      warnings.push("Ignored trigger_frames: it must be a whole number ≥ 1.");
    }
    const groups = finiteNumber(doc.alert_policy.min_groups_for_leak);
    if (groups !== null && Number.isInteger(groups) && groups >= 1 && groups <= 3) {
      config.policy.minGroupsForLeak = groups;
    } else if (doc.alert_policy.min_groups_for_leak !== undefined) {
      warnings.push("Ignored min_groups_for_leak: it must be 1, 2 or 3.");
    }
  }

  return { config, warnings };
}

/** Mirrors ThresholdConfig.validate() in the app, plus positivity checks. */
export function validateThresholds(t: AlertThresholds): string | null {
  for (const [name, value] of Object.entries(t)) {
    if (!Number.isFinite(value) || value <= 0) {
      return `${name} must be a positive number.`;
    }
  }
  if (t.flowLeakLpm <= t.flowSuspectLpm) {
    return "Flow leak threshold must be higher than suspect threshold.";
  }
  if (t.pressureDropLeakPsi <= t.pressureDropSuspectPsi) {
    return "Pressure drop leak threshold must be higher than suspect threshold.";
  }
  if (t.vibrationLeakMs2 <= t.vibrationSuspectMs2) {
    return "Vibration leak threshold must be higher than suspect threshold.";
  }
  return null;
}

/** "HH:mm" → minutes after midnight, as SensingSchedule stores it. */
export function parseClock(value: unknown): number | null {
  if (typeof value !== "string") return null;
  const match = /^(\d{1,2}):(\d{2})$/.exec(value);
  if (!match) return null;
  const hour = Number(match[1]);
  const minute = Number(match[2]);
  if (hour > 23 || minute > 59) return null;
  return hour * 60 + minute;
}

export function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function finiteNumber(value: unknown): number | null {
  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

function pick(value: unknown, fallback: number): number {
  return value === undefined ? fallback : (finiteNumber(value) ?? Number.NaN);
}

function isValidTimeZone(zone: string): boolean {
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: zone });
    return true;
  } catch {
    return false;
  }
}
