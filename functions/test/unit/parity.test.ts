/**
 * The function and the Flutter app must agree on thresholds, schedule
 * defaults and identifiers. These tests read the Dart source directly so a
 * change on one side fails here until the other side matches.
 */

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, it } from "node:test";

import { DEFAULT_TARGET } from "../../src/alert_document";
import { DEFAULT_INACTIVE_HOURS, DEFAULT_THRESHOLDS } from "../../src/config";
import { SEVERITY_LEAK, SEVERITY_SUSPECT, STATUS_ACTIVE } from "../../src/lifecycle";

const ROOT = join(__dirname, "../../../..");
const dart = (file: string) => readFileSync(join(ROOT, file), "utf8");

function constant(source: string, name: string): string {
  const match = new RegExp(`static const \\w+ ${name}\\s*=\\s*([^;]+);`).exec(source);
  assert.ok(match, `${name} not found`);
  return match[1].trim();
}
const number = (source: string, name: string) => Number(constant(source, name));
const string = (source: string, name: string) => constant(source, name).replace(/^'|'$/g, "");

describe("parity with the Flutter app", () => {
  it("thresholds match lib/core/constants/sensor_thresholds.dart", () => {
    const s = dart("lib/core/constants/sensor_thresholds.dart");
    assert.equal(DEFAULT_THRESHOLDS.flowSuspectLpm, number(s, "flowSuspect"));
    assert.equal(DEFAULT_THRESHOLDS.flowLeakLpm, number(s, "flowLeak"));
    assert.equal(DEFAULT_THRESHOLDS.pressureDropSuspectPsi, number(s, "pressureDropSuspect"));
    assert.equal(DEFAULT_THRESHOLDS.pressureDropLeakPsi, number(s, "pressureDropLeak"));
    assert.equal(DEFAULT_THRESHOLDS.vibrationSuspectMs2, number(s, "vibrationSuspect"));
    assert.equal(DEFAULT_THRESHOLDS.vibrationLeakMs2, number(s, "vibrationLeak"));
    assert.match(s, new RegExp(`${DEFAULT_THRESHOLDS.pressureBaselinePsi} PSI baseline`));
  });

  it("severity and status values match the app", () => {
    const s = dart("lib/core/constants/sensor_thresholds.dart");
    assert.equal(SEVERITY_SUSPECT, string(s, "statusSuspect"));
    assert.equal(SEVERITY_LEAK, string(s, "statusLeakDetected"));
    assert.equal(STATUS_ACTIVE, string(dart("lib/models/leak_alert.dart"), "statusActive"));
  });

  it("inactive-hours defaults match SensingSchedule.defaults", () => {
    const s = dart("lib/models/sensing_schedule.dart");
    const start = /inactiveStart: const TimeOfDay\(hour: (\d+), minute: (\d+)\)/.exec(s);
    const end = /inactiveEnd: const TimeOfDay\(hour: (\d+), minute: (\d+)\)/.exec(s);
    const boost = /this\.boostMultiplier = ([\d.]+)/.exec(s);
    assert.ok(start && end && boost);
    assert.equal(DEFAULT_INACTIVE_HOURS.startMinute, Number(start[1]) * 60 + Number(start[2]));
    assert.equal(DEFAULT_INACTIVE_HOURS.endMinute, Number(end[1]) * 60 + Number(end[2]));
    assert.equal(DEFAULT_INACTIVE_HOURS.boostMultiplier, Number(boost[1]));
  });

  it("household and segment match the app's defaults", () => {
    assert.equal(
      DEFAULT_TARGET.householdId,
      string(dart("lib/core/constants/app_constants.dart"), "defaultHouseholdId"),
    );
    const mock = dart("lib/services/mock_data_service.dart");
    assert.equal(DEFAULT_TARGET.segmentId, string(mock, "defaultSegmentId"));
    assert.ok(mock.includes(`'${DEFAULT_TARGET.segmentLabel}'`));
  });
});
