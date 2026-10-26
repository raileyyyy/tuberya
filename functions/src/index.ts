/**
 * TuBerya Cloud Functions.
 *
 * evaluateLeakAlerts runs on every write the ESP32 makes to
 * `/water_monitoring/current` (about every 5 s) and raises leak alerts in
 * Firestore `alerts`. The firmware and its upload format are unchanged.
 *
 * The region must match the Realtime Database location
 * (tuberya-b698f-default-rtdb.asia-southeast1.firebasedatabase.app).
 */

import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import * as logger from "firebase-functions/logger";
import { onValueWritten } from "firebase-functions/v2/database";

import { SOURCE_PATH } from "./alert_document";
import { processFrame } from "./process";

initializeApp();

export { createAlertNotifications, deliverAlertPush } from "./notifications";

export const DATABASE_REGION = "asia-southeast1";

// The Firebase emulator only fires v2 database triggers registered in
// us-central1 (firebase-tools hard-codes this), so local tests use that.
// FUNCTIONS_EMULATOR is set only by the emulator; deploys use the real region.
const region =
  process.env.FUNCTIONS_EMULATOR === "true" ? "us-central1" : DATABASE_REGION;

export const evaluateLeakAlerts = onValueWritten(
  { ref: `/${SOURCE_PATH}`, region },
  async (event) => {
    const value: unknown = event.data.after.val();
    if (value === null) return; // The frame was deleted; nothing to judge.

    const result = await processFrame(getFirestore(), value, new Date(event.time));
    for (const warning of result.warnings) {
      logger.warn(`Alert config: ${warning}`);
    }
    if (result.evaluation === null) {
      logger.warn("Ignored a value that is not a sensor frame.");
      return;
    }
    if (result.decision.kind !== "none") {
      logger.info(`Alert ${result.decision.kind}`, {
        alertId: result.alertId,
        level: result.evaluation.level,
        indicators: result.evaluation.indicators
          .filter((i) => i.level !== "normal")
          .map((i) => `${i.id}=${i.value}${i.unit} (${i.level})`),
      });
    }
  },
);
