import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";
import vm from "node:vm";

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), "..");

function loadQmlLibrary(relPath) {
  const raw = readFileSync(resolve(ROOT, relPath), "utf8");
  const stripped = raw.replace(/^\.pragma\s+library\s*\n/, "");
  const context = vm.createContext({});
  vm.runInContext(stripped, context, { filename: relPath });
  return context;
}

const Model = loadQmlLibrary("Model.js");

test("manifest.json conforms to Omarchy 4 marketplace schemaVersion 1 rules", () => {
  const manifest = JSON.parse(readFileSync(resolve(ROOT, "manifest.json"), "utf8"));
  assert.equal(manifest.schemaVersion, 1);
  assert.equal(manifest.id, "io.github.antimeme-ai.omarchy-multiplayer");
  assert.ok(!manifest.id.startsWith("omarchy."), "community plugin ID must not start with omarchy.");
  assert.deepEqual(manifest.kinds, ["bar-widget"]);
  assert.equal(manifest.entryPoints.barWidget, "BarWidget.qml");
  assert.ok(["left", "center", "right"].includes(manifest.barWidget.defaultSection));
  assert.ok(manifest.license && manifest.license.trim().length > 0);
  for (const rel of Object.values(manifest.entryPoints)) {
    assert.ok(!rel.startsWith("/") && !rel.includes(".."), `unsafe entryPoint: ${rel}`);
    const content = readFileSync(resolve(ROOT, rel), "utf8");
    assert.ok(content.length > 0);
  }
});

test("sanitizeSingleLine strips ANSI, bidi/control chars, secrets, credential records, and scheme-less fragments", () => {
  assert.equal(
    Model.sanitizeSingleLine("hello \u001b[31mred\u001b[0m \u202eevil\nworld"),
    "hello red evil world",
  );
  assert.equal(
    Model.sanitizeSingleLine("invite https://clank.party/i/abc123#secret-fragment-999"),
    "invite https://clank.party/i/abc123#[redacted]",
  );
  assert.equal(
    Model.sanitizeSingleLine("join clank.party/i/abc123#SCHEMELESSSECRET now"),
    "join clank.party/i/abc123#[redacted] now",
  );
  for (const prefix of ["mprk1_", "mpinv1_", "mppi1_", "mpcs1_", "mpguest1_", "mpdl1_"]) {
    const out = Model.sanitizeSingleLine(`token ${prefix}ABCDEFGHIJ123456 ok`);
    assert.ok(!out.includes(prefix), `leaked secret prefix ${prefix}: ${out}`);
    assert.equal(out, "token [redacted] ok");
  }
  const cred = Model.sanitizeSingleLine('device_secret="0123456789abcdef0123456789abcdef"');
  assert.ok(!cred.includes("0123456789abcdef"), `leaked device_secret: ${cred}`);
  const mpkey = Model.sanitizeSingleLine("backup TVBLRVkxAA==");
  assert.ok(!mpkey.includes("TVBLRVkxAA"), `leaked mpkey magic: ${mpkey}`);
});

test("parseStatus and parsePartyList map exact mp-outpost --json payloads", () => {
  const status = Model.parseStatus(JSON.stringify({
    account_id: 42,
    device_id: 99,
    handle: "@neon_ops",
    api_authority: "multiplayer.tech",
    local_relay_policy: "allow_fallback",
    daemon_pid: 4321,
    control_ws_connected: true,
    dual_host_churn_alert: false,
    active_party_id: 777,
    active_party_room_code: "xk42",
  }));
  assert.equal(status.accountId, 42);
  assert.equal(status.handle, "neon_ops");
  assert.equal(status.activePartyId, 777);
  assert.equal(status.activePartyRoomCode, "XK42");

  const parties = Model.parsePartyList(JSON.stringify({
    daemon_epoch: 1,
    parties: [{ party_id: 777, party_epoch: 3, relay_policy: "allow_fallback", member_count: 4, next_seq: 19 }],
  }));
  assert.equal(Model.activePartyMemberCount(status, parties), 4);

  const state = {
    status,
    parties,
    friends: [],
    pendingInvites: [],
    inboxDrops: [],
    errorKind: "",
    errorMessage: "",
  };
  assert.equal(Model.formatBarLabel(state, true), "󰍡 4");
  assert.equal(Model.formatBarLabel(state, false), "󰍡");
  assert.equal(Model.formatTooltip(state), "@neon_ops · In party XK42 (4 live)");
});

test("pending invites and inbox drops take badge precedence and redact sensitive preview content", () => {
  const friendsParsed = Model.parseFriends(JSON.stringify({
    friends: [
      { account_id: 1, handle: "fable", state: "accepted", presence: "in_party", joinable: true, party_room_code: "AB12" },
      { account_id: 2, handle: "bad handle; rm -rf /", state: "accepted", presence: "online" },
    ],
    pending_invites: [
      { party_id: 50, room_code: "AB12", from_handle: "fable", created_at_ms: 1700000000000 },
      { party_id: 51, room_code: "", from_handle: "astra", created_at_ms: 1700000000001 },
    ],
  }));
  assert.equal(friendsParsed.friends.length, 1);
  assert.equal(friendsParsed.friends[0].handle, "fable");
  assert.equal(friendsParsed.pendingInvites.length, 2);
  assert.equal(friendsParsed.pendingInvites[1].partyId, 51);

  const inboxParsed = Model.parseInbox(JSON.stringify({
    drops: [
      { drop_id: 7, sender_handle: "astra", body: "Join clank.party/i/1#mysecretkey and mpdl1_1234567890" },
    ],
    skipped: [],
  }));
  assert.equal(inboxParsed.drops.length, 1);
  assert.ok(!inboxParsed.drops[0].preview.includes("mysecretkey"));
  assert.ok(!inboxParsed.drops[0].preview.includes("mpdl1_"));

  const state = {
    status: { handle: "neon", activePartyId: 0, activePartyRoomCode: "", controlWsConnected: true },
    parties: [],
    friends: friendsParsed.friends,
    pendingInvites: friendsParsed.pendingInvites,
    inboxDrops: inboxParsed.drops,
    errorKind: "",
    errorMessage: "",
  };
  assert.equal(Model.formatBarLabel(state, true), "󰍡 3");
  assert.equal(Model.formatTooltip(state), "@neon · Online · 2 invites · 1 inbox drop");
});

test("classifyOutpostError distinguishes missing binary, unauthenticated, and stopped daemon", () => {
  assert.equal(Model.classifyOutpostError(127, "command not found").kind, "missing");
  assert.equal(Model.classifyOutpostError(1, "error: no enrolled device found; run `mp-outpost device init`").kind, "unauthenticated");
  assert.equal(Model.classifyOutpostError(1, "error: daemon socket connection refused").kind, "daemon_stopped");
});

test("QML enforces Quattro bindings, FailedToStart handling, per-invite targeting, and PlainText safety", () => {
  const barQml = readFileSync(resolve(ROOT, "BarWidget.qml"), "utf8");
  const panelQml = readFileSync(resolve(ROOT, "Panel.qml"), "utf8");
  assert.ok(!barQml.includes("sh -c") && !barQml.includes("bash -c"), "must not invoke shell string execution");
  assert.ok(!panelQml.includes("Text.RichText") && !panelQml.includes("Text.StyledText"), "must not render rich HTML");
  assert.ok(panelQml.includes("Text.PlainText"), "Panel.qml must explicitly set Text.PlainText");
  assert.ok(!barQml.includes("--ack"), "BarWidget.qml must never auto-ack inbox drops during polling");
  assert.ok(barQml.includes("onRunningChanged:") && barQml.includes("sawExited"), "must handle Quickshell FailedToStart");
  assert.ok(barQml.includes("statusDeadlineTimer"), "must bound status refresh with a deadline timer");
  assert.ok(barQml.includes("WidgetButton {"), "must use WidgetButton for text+badge sizing");
  assert.ok(!barQml.includes("IpcHandler {"), "must not register conflicting per-monitor IpcHandler");
  assert.ok(panelQml.includes("bar.barForeground"), "Panel.qml must read Quattro barForeground");
  assert.ok(panelQml.includes("joinInvite(modelData.partyId, modelData.roomCode)"), "invite row must target its own partyId");
});
