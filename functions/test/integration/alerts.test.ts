/**
 * End-to-end test in the Firebase emulators: write firmware-shaped frames to
 * Realtime Database, let the deployed-style trigger run, and check the alerts
 * it writes to Firestore. Uses the demo-tuberya project, so nothing touches
 * real Firebase resources.
 *
 *   npm run test:emulator
 */

import assert from "node:assert/strict";
import { after, before, beforeEach, describe, it } from "node:test";

import { initializeApp } from "firebase-admin/app";
import { getDatabase } from "firebase-admin/database";
import { getFirestore } from "firebase-admin/firestore";

import { FrameOptions, frame } from "../support/frames";

const PROJECT = "demo-tuberya";
if (!process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_DATABASE_EMULATOR_HOST) {
  throw new Error("Run through `npm run test:emulator`, which starts the emulators.");
}

const app = initializeApp({
  projectId: PROJECT,
  databaseURL: `https://${PROJECT}-default-rtdb.firebaseio.com`,
});
const rtdb = getDatabase(app);
const db = getFirestore(app);
const stateDoc = db.collection("alert_state").doc("household-1_segment-1");

/** 2026-10-23 at hh:mm in Manila, as epoch ms. */
const manila = (hour: number, minute = 0) => Date.UTC(2026, 9, 23, hour - 8, minute);

let uptime = 100_000;
let clock = manila(14);

/** Writes one frame, as the board does every 5 s. */
async function send(options: FrameOptions = {}) {
  uptime += 5000;
  clock = options.timestamp ?? clock + 5000;
  await rtdb
    .ref("water_monitoring/current")
    .set(frame({ ...options, uptimeMs: uptime, timestamp: clock }));
}

async function waitFor<T>(
  what: string,
  probe: () => Promise<T | undefined>,
  timeoutMs = 30_000,
): Promise<T> {
  const deadline = Date.now() + timeoutMs;
  for (;;) {
    const value = await probe();
    if (value !== undefined) return value;
    if (Date.now() > deadline) throw new Error(`Timed out waiting for ${what}`);
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
}

const settle = () => new Promise((resolve) => setTimeout(resolve, 2500));

async function abnormalFrames(): Promise<number> {
  const snapshot = await stateDoc.get();
  return snapshot.exists ? Number(snapshot.get("abnormal_frames")) : 0;
}

/** Sends a frame and waits until the function has counted it. */
async function sendCounted(options: FrameOptions, expectedCount: number) {
  await send(options);
  await waitFor(`abnormal_frames = ${expectedCount}`, async () =>
    (await abnormalFrames()) === expectedCount ? true : undefined,
  );
}

async function alerts() {
  const snapshot = await db.collection("alerts").orderBy("triggered_at").get();
  return snapshot.docs.map((d) => ({ id: d.id, ...d.data() }) as Record<string, any>);
}

async function waitForAlerts(count: number, check: (a: Record<string, any>[]) => boolean = () => true) {
  return waitFor(`${count} alert(s)`, async () => {
    const list = await alerts();
    return list.length === count && check(list) ? list : undefined;
  });
}

const SUSPECT: FrameOptions = { vibrationA: 1.0 };
const LEAK: FrameOptions = { vibrationA: 2.5, pressurePsi: 40 };
const NORMAL: FrameOptions = {};

describe("evaluateLeakAlerts in the emulator", () => {
  before(async () => {
    // Written before any frame so the function's first config read sees it.
    // Moving the window start to 21:00 (default 22:00) proves the function
    // reads the schedule the app saves.
    await db.collection("configs").doc("household-1").set({
      inactive_start: "21:00",
      inactive_end: "06:00",
      boost_multiplier: 2.0,
      is_enabled: true,
    });
  });

  beforeEach(async () => {
    await settle();
    await db.recursiveDelete(db.collection("alerts"));
    await db.recursiveDelete(db.collection("alert_state"));
    clock = manila(14);
  });

  after(async () => {
    await rtdb.app.delete?.();
  });

  it("raises one suspect alert after sustained readings, then escalates it", async () => {
    await sendCounted(SUSPECT, 1);
    await sendCounted(SUSPECT, 2);
    assert.equal((await alerts()).length, 0, "no alert before 3 readings");

    await send(SUSPECT);
    const [created] = await waitForAlerts(1);
    assert.equal(created.severity, "suspect");
    assert.equal(created.status, "active");
    assert.equal(created.household_id, "household-1");
    assert.equal(created.pipe_segment_id, "segment-1");
    assert.equal(created.created_by, "system");
    assert.match(created.explanation, /vibration RMS at Sensor A 1\.00 m\/s²/);
    assert.equal(created.triggered_at.toMillis(), clock);

    for (let i = 0; i < 3; i++) await send(LEAK);
    const [escalated] = await waitForAlerts(1, (list) => list[0].severity === "leak_detected");
    assert.equal(escalated.id, created.id, "same alert, not a duplicate");
    assert.equal(escalated.triggered_at.toMillis(), created.triggered_at.toMillis());
    assert.ok(escalated.escalated_at, "escalation time recorded");
    assert.match(escalated.explanation, /^Leak-level readings from 2 sensor types/);
  });

  it("does not re-raise a resolved alert until the condition clears and returns", async () => {
    for (let i = 0; i < 3; i++) await send(LEAK);
    const [first] = await waitForAlerts(1);
    assert.equal(first.severity, "leak_detected");

    // An admin resolves it in the app while the leak readings continue.
    await db.collection("alerts").doc(first.id).update({
      status: "resolved",
      resolved_at: new Date(),
      resolved_by: "admin-test",
    });
    await send(LEAK);
    await send(LEAK);
    await settle();
    assert.equal((await alerts()).length, 1, "no re-raise mid-condition");

    await sendCounted(NORMAL, 0);
    for (let i = 0; i < 3; i++) await send(LEAK);
    const list = await waitForAlerts(2);
    assert.equal(list[0].status, "resolved");
    assert.equal(list[1].status, "active");
    assert.equal((await stateDoc.get()).get("active_alert_id"), list[1].id);
  });

  it("never alerts on normal readings and writes nothing for them", async () => {
    for (let i = 0; i < 4; i++) await send(NORMAL);
    await settle();
    assert.equal((await alerts()).length, 0);
    assert.equal((await stateDoc.get()).exists, false);
  });

  it("ignores a short spike", async () => {
    await sendCounted(LEAK, 1);
    await sendCounted(LEAK, 2);
    await sendCounted(NORMAL, 0);
    await settle();
    assert.equal((await alerts()).length, 0);
  });

  it("counts night-time flow using the saved schedule", async () => {
    // 21:30 is inside the saved 21:00–06:00 window but outside the default.
    const night: FrameOptions = { flowInLpm: 6, vibrationA: 1.2 };
    await send({ ...night, timestamp: manila(21, 30) });
    await send(night);
    await send(night);
    const [alert] = await waitForAlerts(1);
    assert.equal(alert.severity, "leak_detected");
    assert.equal(alert.inactive_hours, true);
    assert.match(alert.explanation, /inlet flow 6\.00 L\/min/);
  });

  it("treats the same flow in the daytime as normal use", async () => {
    for (let i = 0; i < 4; i++) await send({ flowInLpm: 6 });
    await settle();
    assert.equal((await alerts()).length, 0);
  });
});
