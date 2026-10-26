import { getFirestore, FieldValue, Firestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { onDocumentWritten, onDocumentCreated } from "firebase-functions/v2/firestore";
import { notificationKind, eventNotificationId, canReceive, inboxContent, pushContent } from "./notification_content";

const region = "asia-southeast1";

export const createAlertNotifications = onDocumentWritten(
  { document: "alerts/{alertId}", region, retry: true },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    const kind = notificationKind(before, after);
    if (kind === null || after === undefined) return;
    const db = getFirestore();
    const recipients = await db.collection("profiles").where("status", "==", "approved").get();
    const notificationId = eventNotificationId(event.id);
    const content = inboxContent(after, kind);
    // Sequential transactions keep fanout bounded and are safe on event retries.
    for (const recipient of recipients.docs) {
      if (!canReceive(recipient.data(), String(after.household_id))) continue;
      const inbox = recipient.ref.collection("notifications").doc(notificationId);
      const job = db.collection("notification_outbox").doc(`${recipient.id}_${notificationId}`);
      const preferences = db.collection("user_settings").doc(recipient.id);
      await db.runTransaction(async (tx) => {
        const [existing, profile, settings] = await Promise.all([
          tx.get(inbox), tx.get(recipient.ref), tx.get(preferences),
        ]);
        if (existing.exists || !canReceive(profile.data() ?? {}, String(after.household_id))) return;
        tx.create(inbox, {
          alert_id: event.params.alertId,
          household_id: after.household_id,
          kind, ...content,
          created_at: new Date(event.time),
          read_at: null,
        });
        tx.create(job, {
          recipient_id: recipient.id, notification_id: notificationId,
          push_requested: settings.data()?.push_notifications !== false,
          created_at: FieldValue.serverTimestamp(),
          delivered_device_ids: [],
        });
      });
    }
  },
);

/** Delivery is retried independently so a push failure never loses an inbox entry. */
export const deliverAlertPush = onDocumentCreated(
  { document: "notification_outbox/{jobId}", region, retry: true, timeoutSeconds: 120 },
  async (event) => {
    if (event.data === undefined) return;
    await deliverPush(getFirestore(), event.params.jobId);
  },
);

async function deliverPush(db: Firestore, jobId: string): Promise<void> {
  const jobRef = db.collection("notification_outbox").doc(jobId);
  const job = await db.runTransaction(async (tx) => {
    const current = (await tx.get(jobRef)).data();
    if (!current || current.completed_at) return null;
    const leaseUntil = current.lease_until?.toMillis?.() ?? 0;
    if (leaseUntil > Date.now()) throw new Error("Push delivery is already in progress.");
    // Longer than the invocation timeout so concurrent retries cannot send twice.
    tx.update(jobRef, { lease_until: new Date(Date.now() + 180_000) });
    return current;
  });
  if (!job || job.completed_at) return;
  try {
    const uid = String(job.recipient_id);
    const profileRef = db.collection("profiles").doc(uid);
    const notificationRef = profileRef.collection("notifications").doc(String(job.notification_id));
    const [profile, settings, notification, deviceSnapshot] = await Promise.all([
      profileRef.get(), db.collection("user_settings").doc(uid).get(), notificationRef.get(),
      profileRef.collection("devices").get(),
    ]);
    const content = notification.data();
    if (!content || job.push_requested === false || settings.data()?.push_notifications === false ||
        !canReceive(profile.data() ?? {}, String(content.household_id))) {
      await jobRef.update({ completed_at: FieldValue.serverTimestamp(), skipped: true });
      return;
    }
    const sent = new Set(Array.isArray(job.delivered_device_ids) ? job.delivered_device_ids : []);
    const devices = deviceSnapshot.docs.filter((doc) => typeof doc.get("token") === "string" && !sent.has(doc.id));
    const preview = pushContent(content, settings.data() ?? {});
    for (let offset = 0; offset < devices.length; offset += 500) {
      const batch = devices.slice(offset, offset + 500);
      const response = await getMessaging().sendEachForMulticast({
        tokens: batch.map((doc) => String(doc.get("token"))),
        notification: preview,
        data: { alert_id: String(content.alert_id), notification_id: String(job.notification_id), recipient_id: uid },
        android: { priority: "high", notification: { tag: String(job.notification_id) } },
        webpush: { headers: { Urgency: "high" }, notification: { tag: String(job.notification_id) } },
      });
      let retry = false;
      const delivered: string[] = [];
      for (let index = 0; index < response.responses.length; index++) {
        const result = response.responses[index];
        if (result.success) delivered.push(batch[index].id);
        else if (["messaging/registration-token-not-registered", "messaging/invalid-registration-token"].includes(result.error?.code ?? "")) {
          await batch[index].ref.delete();
          delivered.push(batch[index].id);
        } else { retry = true; }
      }
      if (delivered.length > 0) await jobRef.update({ delivered_device_ids: FieldValue.arrayUnion(...delivered) });
      if (retry) throw new Error("Some push deliveries failed; retrying outstanding devices.");
    }
    await jobRef.update({ completed_at: FieldValue.serverTimestamp() });
  } finally {
    await jobRef.update({ lease_until: FieldValue.delete() });
  }
}
