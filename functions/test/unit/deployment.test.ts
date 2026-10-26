import assert from "node:assert/strict";
import { describe, it } from "node:test";

// Unit tests run outside the emulator, so this loads the deployed definition.
import { evaluateLeakAlerts } from "../../src/index";

describe("deployment definition", () => {
  it("triggers on the firmware's frame in the database's region", () => {
    assert.notEqual(process.env.FUNCTIONS_EMULATOR, "true");
    const endpoint = (evaluateLeakAlerts as unknown as { __endpoint: any }).__endpoint;

    assert.deepEqual(endpoint.region, ["asia-southeast1"]);
    assert.equal(endpoint.eventTrigger.eventType, "google.firebase.database.ref.v1.written");
    assert.equal(endpoint.eventTrigger.eventFilterPathPatterns.ref, "water_monitoring/current");
  });
});
