/** Independent review checks. Run only against a demo Firestore emulator. */
import assert from "node:assert/strict";
import { after, beforeEach, test } from "node:test";
import { initializeApp, deleteApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { processFrame } from "../../src/process";
import { DAY, frame } from "../support/frames";

if (!process.env.FIRESTORE_EMULATOR_HOST) {
  throw new Error("Review checks require FIRESTORE_EMULATOR_HOST; never run against production.");
}
const app = initializeApp({ projectId: "demo-tuberya" });
const db = getFirestore(app);
const countAlerts = async () => (await db.collection("alerts").get()).size;
const suspect = (timestamp: number) => frame({ vibrationA: 1, timestamp });
const send = (value: unknown) => processFrame(db, value, new Date(DAY));

beforeEach(async () => {
  await db.recursiveDelete(db.collection("alerts"));
  await db.recursiveDelete(db.collection("alert_state"));
});
after(async () => { await deleteApp(app); });

test("replaying one abnormal frame must not satisfy three distinct readings", async () => {
  const sameFrame = suspect(DAY);
  await send(sameFrame);
  await send(sameFrame);
  await send(sameFrame);
  assert.equal(await countAlerts(), 0, "one physical reading must not raise an alert");
});

test("a late old normal frame must not erase newer abnormal progress", async () => {
  await send(suspect(DAY + 5000));
  await send(suspect(DAY + 10000));
  await send(frame({ timestamp: DAY }));
  await send(suspect(DAY + 15000));
  assert.equal(await countAlerts(), 1, "three newer consecutive abnormal readings should raise");
});

test("a long telemetry outage must break a sustained-reading streak", async () => {
  await send(suspect(DAY));
  await send(suspect(DAY + 5000));
  await send(suspect(DAY + 60 * 60 * 1000));
  assert.equal(await countAlerts(), 0, "an hour apart is not sustained five-second telemetry");
});

test("an empty object must not count as a healthy normal sensor frame", async () => {
  const result = await send({});
  assert.equal(result.evaluation, null, "missing telemetry is unknown, not normal");
});
