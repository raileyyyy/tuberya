import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { AlertConfig, defaultConfig } from "../../src/config";
import {
  evaluateFrame,
  isWithinInactiveHours,
  localMinuteOfDay,
  readFrame,
} from "../../src/detection";
import { DAY, NIGHT, frame } from "../support/frames";

const config = defaultConfig();
const evaluate = (f: unknown, c: AlertConfig = config) =>
  evaluateFrame(f, c, new Date(0))!;
const level = (id: string, f: unknown, c?: AlertConfig) =>
  evaluate(f, c).indicators.find((i) => i.id === id)?.level;

/** Manila local time on 2026-10-23 as a UTC instant. */
const manila = (hour: number, minute = 0) =>
  new Date(Date.UTC(2026, 9, 23, hour - 8, minute));

describe("readFrame", () => {
  it("reads the firmware frame", () => {
    const r = readFrame(frame({ flowInLpm: 2.4, pressurePsi: 60, vibrationA: 0.31 }))!;
    assert.equal(r.flowInLpm, 2.4);
    assert.equal(r.pressurePsi, 60);
    assert.equal(r.vibrationARmsMs2, 0.31);
    assert.equal(r.timestampMs, DAY);
  });

  it("treats unavailable sensors as missing, not zero", () => {
    const r = readFrame(frame({ pressureAvailable: false, vibrationB: null }))!;
    assert.equal(r.pressurePsi, null);
    assert.equal(r.vibrationBRmsMs2, null);
  });

  it("ignores values that are not frames", () => {
    assert.equal(readFrame(null), null);
    assert.equal(readFrame("x"), null);
    assert.equal(readFrame([1, 2]), null);
  });

  it("ignores non-numeric fields", () => {
    const f = frame();
    (f.flow_in as Record<string, unknown>).flow_rate_lpm = "fast";
    (f.vibration_a as Record<string, unknown>).rms_m_s2 = null;
    const r = readFrame(f)!;
    assert.equal(r.flowInLpm, null);
    assert.equal(r.vibrationARmsMs2, null);
  });
});

describe("inactive hours", () => {
  const hours = config.inactiveHours; // 22:00–06:00
  const zone = "Asia/Manila";

  it("computes local time in the configured zone", () => {
    assert.equal(localMinuteOfDay(manila(2, 30), zone), 150);
    assert.equal(localMinuteOfDay(manila(2, 30), "UTC"), 18 * 60 + 30);
  });

  it("wraps past midnight", () => {
    assert.equal(isWithinInactiveHours(manila(21, 59), hours, zone), false);
    assert.equal(isWithinInactiveHours(manila(22, 0), hours, zone), true);
    assert.equal(isWithinInactiveHours(manila(0, 0), hours, zone), true);
    assert.equal(isWithinInactiveHours(manila(5, 59), hours, zone), true);
    assert.equal(isWithinInactiveHours(manila(6, 0), hours, zone), false);
  });

  it("handles a window within one day", () => {
    const window = { ...hours, startMinute: 60, endMinute: 300 };
    assert.equal(isWithinInactiveHours(manila(0, 59), window, zone), false);
    assert.equal(isWithinInactiveHours(manila(1, 0), window, zone), true);
    assert.equal(isWithinInactiveHours(manila(5, 0), window, zone), false);
  });

  it("is never active when disabled or empty", () => {
    assert.equal(
      isWithinInactiveHours(manila(2), { ...hours, enabled: false }, zone),
      false,
    );
    assert.equal(
      isWithinInactiveHours(manila(2), { ...hours, startMinute: 0, endMinute: 0 }, zone),
      false,
    );
  });
});

describe("evaluateFrame", () => {
  it("normal daytime readings are normal", () => {
    const e = evaluate(frame());
    assert.equal(e.level, "normal");
    assert.equal(e.inactiveHours, false);
  });

  it("uses the frame's timestamp, not the fallback time", () => {
    assert.equal(evaluate(frame({ timestamp: NIGHT })).inactiveHours, true);
    assert.equal(evaluate(frame({ timestamp: DAY })).inactiveHours, false);
    const untimed = frame();
    delete untimed.timestamp;
    assert.equal(evaluateFrame(untimed, config, new Date(NIGHT))!.inactiveHours, true);
  });

  it("ignores daytime flow, which is normal water use", () => {
    const e = evaluate(frame({ flowInLpm: 12, timestamp: DAY }));
    assert.equal(e.level, "normal");
    assert.equal(level("flow_in", frame({ flowInLpm: 12 })), undefined);
    assert.match(e.skipped.join(" "), /inactive hours/);
  });

  it("flags flow during inactive hours", () => {
    assert.equal(level("flow_in", frame({ flowInLpm: 1.9, timestamp: NIGHT })), "normal");
    assert.equal(level("flow_in", frame({ flowInLpm: 2.0, timestamp: NIGHT })), "suspect");
    assert.equal(level("flow_in", frame({ flowInLpm: 5.0, timestamp: NIGHT })), "leak");
  });

  it("measures pressure as a drop from the baseline", () => {
    assert.equal(level("pressure", frame({ pressurePsi: 61 })), "normal");
    assert.equal(level("pressure", frame({ pressurePsi: 60 })), "suspect");
    assert.equal(level("pressure", frame({ pressurePsi: 45 })), "leak");
    const drop = evaluate(frame({ pressurePsi: 45 })).indicators.find(
      (i) => i.id === "pressure",
    )!;
    assert.equal(drop.value, 25);
    assert.equal(drop.unit, "PSI");
  });

  it("makes pressure and vibration more sensitive at night", () => {
    // Boost 2.0: vibration suspect 0.8 → 0.4, leak 2.0 → 1.0 m/s².
    assert.equal(level("vibration_a", frame({ vibrationA: 0.5, timestamp: DAY })), "normal");
    assert.equal(level("vibration_a", frame({ vibrationA: 0.5, timestamp: NIGHT })), "suspect");
    assert.equal(level("vibration_a", frame({ vibrationA: 1.0, timestamp: NIGHT })), "leak");
    assert.equal(level("pressure", frame({ pressurePsi: 64, timestamp: NIGHT })), "suspect");
  });

  it("skips unavailable sensors instead of alerting on them", () => {
    const e = evaluate(frame({ pressureAvailable: false, pressurePsi: 0, vibrationB: null }));
    assert.equal(e.level, "normal");
    assert.deepEqual(
      e.indicators.map((i) => i.id),
      ["vibration_a"],
    );
    assert.equal(e.skipped.length, 3);
  });

  it("one abnormal sensor type is only suspect", () => {
    assert.equal(evaluate(frame({ vibrationA: 0.9 })).level, "suspect");
    // A leak-level reading on one sensor type still needs corroboration.
    assert.equal(evaluate(frame({ vibrationA: 5 })).level, "suspect");
    assert.equal(evaluate(frame({ pressurePsi: 10 })).level, "suspect");
  });

  it("both vibration sensors count as one sensor type", () => {
    assert.equal(evaluate(frame({ vibrationA: 3, vibrationB: 3 })).level, "suspect");
  });

  it("leak-level readings on two sensor types are a leak", () => {
    assert.equal(evaluate(frame({ pressurePsi: 40, vibrationA: 2.5 })).level, "leak");
    assert.equal(
      evaluate(frame({ flowInLpm: 6, vibrationB: 1.2, timestamp: NIGHT })).level,
      "leak",
    );
  });

  it("respects the corroboration setting", () => {
    const single = defaultConfig();
    single.policy.minGroupsForLeak = 1;
    assert.equal(evaluate(frame({ vibrationA: 5 }), single).level, "leak");
  });

  it("returns null for a value that is not a frame", () => {
    assert.equal(evaluateFrame(undefined, config, new Date()), null);
  });
});
