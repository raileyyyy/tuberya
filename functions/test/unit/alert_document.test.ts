import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, it } from "node:test";

import {
  DEFAULT_TARGET,
  buildAlertDocument,
  escalationUpdate,
} from "../../src/alert_document";
import { defaultConfig } from "../../src/config";
import { evaluateFrame } from "../../src/detection";
import { NIGHT, frame } from "../support/frames";

const config = defaultConfig();

/** Firestore stores Dates as Timestamps; the fixture stores them as ms. */
function asJson(doc: Record<string, unknown>): unknown {
  return JSON.parse(
    JSON.stringify(doc, (_key, value) =>
      typeof value === "string" && /^\d{4}-\d{2}-\d{2}T/.test(value)
        ? Date.parse(value)
        : value,
    ),
  );
}

const FIXTURE = join(__dirname, "../../../test/fixtures/alert_document.json");

describe("alert document", () => {
  const nightLeak = evaluateFrame(
    frame({ timestamp: NIGHT, flowInLpm: 6, vibrationA: 1.2, vibrationB: 0.3, pressurePsi: 68 }),
    config,
    new Date(0),
  )!;

  it("matches the shared fixture the Flutter app parses", () => {
    const doc = buildAlertDocument(nightLeak, "leak_detected", DEFAULT_TARGET, config);
    const fixture = JSON.parse(readFileSync(FIXTURE, "utf8"));
    assert.deepEqual(asJson(doc), fixture);
  });

  it("uses the app's severity, status and segment values", () => {
    const doc = buildAlertDocument(nightLeak, "suspect", DEFAULT_TARGET, config);
    assert.equal(doc.severity, "suspect");
    assert.equal(doc.status, "active");
    assert.equal(doc.household_id, "household-1");
    assert.equal(doc.pipe_segment_id, "segment-1");
    assert.equal(doc.created_by, "system");
    assert.deepEqual(doc.triggered_at, new Date(NIGHT));
  });

  it("explains a leak with the readings that crossed leak level", () => {
    const doc = buildAlertDocument(nightLeak, "leak_detected", DEFAULT_TARGET, config);
    const text = String(doc.explanation);
    assert.match(text, /^Leak-level readings from 2 sensor types/);
    assert.match(text, /3 consecutive readings during inactive hours/);
    assert.match(text, /inlet flow 6\.00 L\/min \(leak level 5\.00 L\/min\)/);
    assert.match(text, /vibration RMS at Sensor A 1\.20 m\/s² \(leak level 1\.00 m\/s²\)/);
    assert.doesNotMatch(text, /Sensor B/);
    assert.match(String(doc.suggested_action), /Shut off the main valve/);
  });

  it("explains a suspect condition with every abnormal reading", () => {
    const daySuspect = evaluateFrame(
      frame({ vibrationA: 0.9, pressurePsi: 58 }),
      config,
      new Date(0),
    )!;
    const doc = buildAlertDocument(daySuspect, "suspect", DEFAULT_TARGET, config);
    const text = String(doc.explanation);
    assert.match(text, /^Readings above the suspect level for 3 consecutive readings:/);
    assert.match(text, /pressure drop 12\.00 PSI \(suspect level 10\.00 PSI\)/);
    assert.match(text, /vibration RMS at Sensor A 0\.90 m\/s²/);
    assert.doesNotMatch(text, /inactive hours/);
    assert.match(String(doc.suggested_action), /^Monitor the segment/);
  });

  it("escalation rewrites severity and evidence but keeps the trigger time", () => {
    const update = escalationUpdate(nightLeak, config);
    assert.equal(update.severity, "leak_detected");
    assert.deepEqual(update.escalated_at, new Date(NIGHT));
    assert.equal("triggered_at" in update, false);
    assert.equal("status" in update, false);
  });
});
