import assert from "node:assert/strict";
import { describe, it } from "node:test";

import {
  DEFAULT_THRESHOLDS,
  defaultConfig,
  parseClock,
  parseConfig,
} from "../../src/config";

describe("parseConfig", () => {
  it("uses defaults when there is no config document", () => {
    const { config, warnings } = parseConfig(undefined);
    assert.deepEqual(config, defaultConfig());
    assert.deepEqual(warnings, []);
  });

  it("reads the schedule the System Config screen saves", () => {
    const { config } = parseConfig({
      inactive_start: "23:30",
      inactive_end: "05:15",
      boost_multiplier: 3,
      is_enabled: false,
    });
    assert.equal(config.inactiveHours.startMinute, 23 * 60 + 30);
    assert.equal(config.inactiveHours.endMinute, 5 * 60 + 15);
    assert.equal(config.inactiveHours.boostMultiplier, 3);
    assert.equal(config.inactiveHours.enabled, false);
  });

  it("applies valid threshold, policy and timezone overrides", () => {
    const { config, warnings } = parseConfig({
      alert_thresholds: { vibration_suspect_m_s2: 0.5, pressure_baseline_psi: 55 },
      alert_policy: { trigger_frames: 6, min_groups_for_leak: 1 },
      timezone: "UTC",
    });
    assert.deepEqual(warnings, []);
    assert.equal(config.thresholds.vibrationSuspectMs2, 0.5);
    assert.equal(config.thresholds.vibrationLeakMs2, DEFAULT_THRESHOLDS.vibrationLeakMs2);
    assert.equal(config.thresholds.pressureBaselinePsi, 55);
    assert.equal(config.policy.triggerFrames, 6);
    assert.equal(config.policy.minGroupsForLeak, 1);
    assert.equal(config.timeZone, "UTC");
  });

  it("ignores invalid overrides with a warning", () => {
    const { config, warnings } = parseConfig({
      inactive_start: "25:00",
      boost_multiplier: 0.5,
      timezone: "Mars/Olympus",
      alert_thresholds: { flow_suspect_lpm: 6, flow_leak_lpm: 5 },
      alert_policy: { trigger_frames: 0, min_groups_for_leak: 4 },
    });
    assert.deepEqual(config, defaultConfig());
    assert.equal(warnings.length, 6);
  });

  it("rejects non-numeric threshold values", () => {
    const { config, warnings } = parseConfig({
      alert_thresholds: { vibration_leak_m_s2: "high" },
    });
    assert.deepEqual(config.thresholds, defaultConfig().thresholds);
    assert.equal(warnings.length, 1);
  });
});

describe("parseClock", () => {
  it("parses HH:mm", () => {
    assert.equal(parseClock("00:00"), 0);
    assert.equal(parseClock("06:00"), 360);
    assert.equal(parseClock("23:59"), 1439);
    assert.equal(parseClock("24:00"), null);
    assert.equal(parseClock("6pm"), null);
    assert.equal(parseClock(600), null);
  });
});
