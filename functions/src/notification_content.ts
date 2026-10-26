import { createHash } from "node:crypto";
import { isRecord } from "./config";

export type NotificationKind = "created" | "escalated" | "resolved";
export type Row = Record<string, unknown>;

export function notificationKind(before: unknown, after: unknown): NotificationKind | null {
  if (!isRecord(after) || typeof after.household_id !== "string" || !after.household_id ||
      !["suspect", "leak_detected"].includes(String(after.severity))) return null;
  if (!isRecord(before)) return after.status === "active" ? "created" : null;
  if (before.status === "active" && after.status === "resolved") return "resolved";
  if (before.status === "active" && after.status === "active" &&
      before.severity === "suspect" && after.severity === "leak_detected") return "escalated";
  return null;
}

export function eventNotificationId(eventId: string): string {
  return createHash("sha256").update(eventId).digest("hex");
}

export function canReceive(profile: Row, householdId: string): boolean {
  if (profile.status !== "approved") return false;
  if (profile.role === "admin") return true;
  // Mirrors the existing single-household fallback used by the Flutter app.
  const assigned = profile.household_id ?? "household-1";
  return profile.role === "user" && assigned === householdId;
}

export function inboxContent(alert: Row, kind: NotificationKind): { title: string; body: string } {
  const title = kind === "resolved" ? "Alert resolved" :
    kind === "escalated" ? "Alert escalated: leak detected" :
    alert.severity === "leak_detected" ? "Leak detected" : "Suspect condition detected";
  const segment = typeof alert.segment_label === "string" ? alert.segment_label : "Monitored pipe segment";
  const action = typeof alert.suggested_action === "string" ? alert.suggested_action : "Open the alert for details.";
  return { title, body: `${segment}. ${kind === "resolved" ? "An administrator marked this alert as resolved." : action}`.slice(0, 500) };
}

export function pushContent(notification: Row, settings: Row): { title: string; body: string } {
  return settings.notification_details === true
    ? { title: String(notification.title), body: String(notification.body) }
    : { title: "TuBerya notification", body: "A monitoring update is available. Open TuBerya to view it." };
}
