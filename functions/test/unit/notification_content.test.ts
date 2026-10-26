import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, it } from "node:test";
import { notificationKind, canReceive, inboxContent, pushContent } from "../../src/notification_content";

const alert = { household_id: "household-1", status: "active", severity: "suspect", segment_label: "Kitchen line", suggested_action: "Inspect the pipe." };
describe("notification event policy", () => {
  it("notifies on creation, escalation and resolution, not sensor refreshes", () => {
    assert.equal(notificationKind(undefined, alert), "created");
    assert.equal(notificationKind(alert, { ...alert, last_triggered_at: 123 }), null);
    assert.equal(notificationKind(alert, { ...alert, severity: "leak_detected" }), "escalated");
    assert.equal(notificationKind(alert, { ...alert, status: "resolved" }), "resolved");
    assert.equal(notificationKind(alert, undefined), null);
    assert.equal(notificationKind(undefined, { severity: "leak_detected", status: "active" }), null);
  });
  it("excludes pending, disabled, and other-household residents", () => {
    assert.equal(canReceive({ status: "approved", role: "admin" }, "household-2"), true);
    assert.equal(canReceive({ status: "approved", role: "user", household_id: "household-1" }, "household-1"), true);
    assert.equal(canReceive({ status: "approved", role: "user", household_id: "household-2" }, "household-1"), false);
    assert.equal(canReceive({ status: "pending", role: "admin" }, "household-1"), false);
    assert.equal(canReceive({ status: "disabled", role: "user" }, "household-1"), false);
  });
  it("accepts the resident role used by the Flutter application", () => {
    const constants = readFileSync(join(__dirname, "../../../../lib/core/constants/app_constants.dart"), "utf8");
    const role = /roleResident\s*=\s*'([^']+)'/.exec(constants)?.[1];
    assert.equal(canReceive({ status: "approved", role, household_id: "household-1" }, "household-1"), true);
  });
  it("hides segment and action details unless explicitly enabled", () => {
    const inbox = inboxContent(alert, "created");
    assert.match(inbox.body, /Kitchen line/);
    assert.doesNotMatch(pushContent(inbox, {}).body, /Kitchen|Inspect/);
    assert.deepEqual(pushContent(inbox, { notification_details: true }), inbox);
    assert.doesNotMatch(pushContent(inbox, { notification_details: "true" }).body, /Kitchen/);
  });
});
