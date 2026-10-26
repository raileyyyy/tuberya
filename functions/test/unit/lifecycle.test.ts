import assert from "node:assert/strict";
import { describe, it } from "node:test";

import { Level } from "../../src/detection";
import {
  ActiveAlert,
  AlertState,
  Decision,
  EMPTY_STATE,
  advance,
  decide,
  parseState,
  sameState,
} from "../../src/lifecycle";

const TRIGGER = 3;

/**
 * Feeds readings through advance/decide the way processFrame does,
 * simulating the alert store so create/escalate/resolve can be followed.
 */
class Segment {
  state: AlertState = { ...EMPTY_STATE };
  alerts = new Map<string, { severity: string; status: string }>();
  private nextId = 1;

  feed(level: Level): Decision {
    const step = advance(this.state, level, TRIGGER);
    let current: ActiveAlert | null = null;
    const id = this.state.activeAlertId;
    if ((step.abnormalEdge || step.leakEdge) && id !== null && this.alerts.has(id)) {
      current = { id, ...this.alerts.get(id)! };
    }
    const decision = decide(step, current);
    this.state = step.state;
    if (decision.kind === "create") {
      const newId = `alert-${this.nextId++}`;
      this.alerts.set(newId, { severity: decision.severity, status: "active" });
      this.state = { ...this.state, activeAlertId: newId };
    } else if (decision.kind === "escalate") {
      this.alerts.get(decision.alertId)!.severity = "leak_detected";
    }
    return decision;
  }

  feedMany(level: Level, count: number): Decision[] {
    return Array.from({ length: count }, () => this.feed(level));
  }

  resolveAll() {
    for (const alert of this.alerts.values()) alert.status = "resolved";
  }
}

const kinds = (decisions: Decision[]) => decisions.map((d) => d.kind);

describe("alert lifecycle", () => {
  it("needs sustained readings before raising an alert", () => {
    const s = new Segment();
    assert.deepEqual(kinds(s.feedMany("suspect", 3)), ["none", "none", "create"]);
    assert.equal([...s.alerts.values()][0].severity, "suspect");
  });

  it("ignores a short spike", () => {
    const s = new Segment();
    s.feedMany("leak", 2);
    s.feed("normal");
    s.feedMany("leak", 2);
    assert.equal(s.alerts.size, 0);
  });

  it("does nothing more while a condition simply continues", () => {
    const s = new Segment();
    s.feedMany("suspect", 3);
    const before = { ...s.state };
    assert.deepEqual(kinds(s.feedMany("suspect", 5)), Array(5).fill("none"));
    assert.ok(sameState(before, s.state), "counters cap, so no writes");
    assert.equal(s.alerts.size, 1);
  });

  it("raises a leak directly when every reading is at leak level", () => {
    const s = new Segment();
    assert.deepEqual(kinds(s.feedMany("leak", 3)), ["none", "none", "create"]);
    assert.equal([...s.alerts.values()][0].severity, "leak_detected");
  });

  it("escalates an active suspect alert instead of adding another", () => {
    const s = new Segment();
    s.feedMany("suspect", 3);
    assert.deepEqual(kinds(s.feedMany("leak", 3)), ["none", "none", "escalate"]);
    assert.equal(s.alerts.size, 1);
    assert.equal([...s.alerts.values()][0].severity, "leak_detected");
  });

  it("notes a recurrence on the open alert without duplicating it", () => {
    const s = new Segment();
    s.feedMany("leak", 3);
    s.feed("normal");
    assert.deepEqual(kinds(s.feedMany("leak", 3)), ["none", "none", "retrigger"]);
    assert.equal(s.alerts.size, 1);
  });

  it("does not re-raise a resolved alert while the condition continues", () => {
    const s = new Segment();
    s.feedMany("leak", 3);
    s.resolveAll();
    assert.deepEqual(kinds(s.feedMany("leak", 4)), Array(4).fill("none"));
    assert.equal(s.alerts.size, 1);
  });

  it("raises a new alert when the condition returns after resolution", () => {
    const s = new Segment();
    s.feedMany("leak", 3);
    s.resolveAll();
    s.feed("normal");
    assert.deepEqual(kinds(s.feedMany("suspect", 3)), ["none", "none", "create"]);
    assert.equal(s.alerts.size, 2);
    assert.equal(s.state.activeAlertId, "alert-2");
  });

  it("raises a leak if a resolved suspect condition worsens", () => {
    const s = new Segment();
    s.feedMany("suspect", 3);
    s.resolveAll();
    assert.deepEqual(kinds(s.feedMany("leak", 3)), ["none", "none", "create"]);
    assert.equal(s.alerts.get("alert-2")!.severity, "leak_detected");
  });

  it("treats a missing alert document as no active alert", () => {
    const s = new Segment();
    s.feedMany("suspect", 3);
    s.alerts.clear(); // e.g. deleted in the console
    s.feed("normal");
    assert.deepEqual(kinds(s.feedMany("suspect", 3)), ["none", "none", "create"]);
  });
});

describe("advance", () => {
  it("a suspect reading resets the leak count", () => {
    let state: AlertState = { ...EMPTY_STATE };
    state = advance(state, "leak", TRIGGER).state;
    state = advance(state, "leak", TRIGGER).state;
    state = advance(state, "suspect", TRIGGER).state;
    assert.equal(state.leakFrames, 0);
    assert.equal(state.abnormalFrames, 3);
  });
});

describe("parseState", () => {
  it("tolerates missing or invalid fields", () => {
    assert.deepEqual(parseState(undefined), EMPTY_STATE);
    assert.deepEqual(
      parseState({ abnormal_frames: -1, leak_frames: 1.5, active_alert_id: "" }),
      EMPTY_STATE,
    );
    assert.deepEqual(
      parseState({ abnormal_frames: 2, leak_frames: 1, active_alert_id: "a1" }),
      { abnormalFrames: 2, leakFrames: 1, activeAlertId: "a1" },
    );
  });
});
