.pragma library

var SECRET_PATTERNS = [
  /\bmprk1_[A-Za-z0-9_-]{8,}/gi,
  /\bmpinv1_[A-Za-z0-9_-]{8,}/gi,
  /\bmppi1_[0-9]+_[A-Za-z0-9_-]{8,}/gi,
  /\bmppi1_[A-Za-z0-9_-]{8,}/gi,
  /\bmpcs1_[A-Za-z0-9_-]{8,}/gi,
  /\bmpguest1_[A-Za-z0-9_-]{8,}/gi,
  /\bmpdl1_[A-Za-z0-9_-]{8,}/gi,
  /["']?(?:device_secret|device_cwt|root_key_hex|root_secret)["']?\s*[:=]\s*["']?[A-Za-z0-9+/=_-]{12,}/gi,
  /(?:"format"\s*:\s*"mpkey"|MPKEY1|TVBLRVkxAA)/gi,
  /-----(?:BEGIN|END) [A-Z0-9 -]{0,48}(?:PRIVATE|RECOVERY|SECRET) KEY-----/gi
]

var SCHEME_FRAGMENT_RE = /(https?:\/\/[^\s#"']+?)#[A-Za-z0-9_-]+/gi
var SCHEMELESS_INVITE_FRAGMENT_RE = /((?:www\.)?(?:clank\.party|multiplayer\.tech|mp\.gg)\/[^\s#"']+?)#[A-Za-z0-9_-]+/gi

function sanitizeSingleLine(value, maxLen) {
  var limit = typeof maxLen === "number" && maxLen > 0 ? maxLen : 120
  var text = String(value === null || value === undefined ? "" : value)
  // Strip ANSI CSI/OSC sequences and control/bidi characters.
  text = text
    .replace(/\u001b\[[0-9;?]*[ -/]*[@-~]/g, "")
    .replace(/\u001b\][^\u0007\u001b]*(?:\u0007|\u001b\\)/g, "")
    .replace(/[\u0000-\u001f\u007f-\u009f\u202a-\u202e\u2066-\u2069\u200b-\u200f\ufeff]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
  // Strip URL fragments on both full URLs and scheme-less invite links.
  text = text.replace(SCHEME_FRAGMENT_RE, "$1#[redacted]")
  text = text.replace(SCHEMELESS_INVITE_FRAGMENT_RE, "$1#[redacted]")
  for (var i = 0; i < SECRET_PATTERNS.length; i++) {
    text = text.replace(SECRET_PATTERNS[i], "[redacted]")
  }
  if (text.length > limit) {
    text = text.slice(0, Math.max(1, limit - 1)) + "…"
  }
  return text
}

function normalizeHandle(value) {
  var cleaned = sanitizeSingleLine(value, 64).replace(/^@+/, "")
  if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$/.test(cleaned)) {
    return ""
  }
  return cleaned
}

function normalizeRoomCode(value) {
  var cleaned = sanitizeSingleLine(value, 32).toUpperCase()
  if (!/^[A-Z0-9-]{2,24}$/.test(cleaned)) {
    return ""
  }
  return cleaned
}

function normalizePartyId(value) {
  var num = Number(value)
  if (!isFinite(num) || Math.floor(num) !== num || num < 1 || num > 9007199254740991) {
    return 0
  }
  return num
}

function parseJsonSafe(rawText) {
  var text = String(rawText || "").trim()
  if (text === "") return null
  try {
    var parsed = JSON.parse(text)
    if (parsed && typeof parsed === "object") return parsed
    return null
  } catch (e) {
    return null
  }
}

function classifyOutpostError(exitCode, stderrText) {
  var err = sanitizeSingleLine(stderrText, 180)
  var lower = err.toLowerCase()
  if (
    exitCode === 127 ||
    lower.indexOf("no such file or directory") !== -1 ||
    lower.indexOf("command not found") !== -1 ||
    lower.indexOf("failed to start") !== -1
  ) {
    return { kind: "missing", message: "mp-outpost not installed" }
  }
  if (
    lower.indexOf("no enrolled device") !== -1 ||
    lower.indexOf("not signed in") !== -1 ||
    lower.indexOf("device init") !== -1 ||
    lower.indexOf("login") !== -1
  ) {
    return { kind: "unauthenticated", message: "Sign in with mp-outpost login" }
  }
  if (
    lower.indexOf("daemon") !== -1 ||
    lower.indexOf("socket") !== -1 ||
    lower.indexOf("connection refused") !== -1
  ) {
    return { kind: "daemon_stopped", message: "Outpost daemon offline" }
  }
  return { kind: "error", message: err || "mp-outpost exited with code " + String(exitCode) }
}

function parseStatus(rawText) {
  var data = parseJsonSafe(rawText)
  if (!data || Array.isArray(data)) return null
  var activePartyId = normalizePartyId(data.active_party_id)
  return {
    accountId: typeof data.account_id === "number" ? data.account_id : 0,
    deviceId: typeof data.device_id === "number" ? data.device_id : 0,
    handle: normalizeHandle(data.handle),
    apiAuthority: sanitizeSingleLine(data.api_authority || "multiplayer.tech", 64),
    relayPolicy: sanitizeSingleLine(data.local_relay_policy || "", 32),
    controlWsConnected: data.control_ws_connected === true,
    dualHostChurnAlert: data.dual_host_churn_alert === true,
    daemonPid: typeof data.daemon_pid === "number" ? data.daemon_pid : 0,
    activePartyId: activePartyId,
    activePartyRoomCode: normalizeRoomCode(data.active_party_room_code)
  }
}

function parsePartyList(rawText) {
  var data = parseJsonSafe(rawText)
  if (!data || !Array.isArray(data.parties)) return []
  var out = []
  for (var i = 0; i < data.parties.length; i++) {
    var p = data.parties[i]
    if (!p || typeof p !== "object") continue
    var pid = normalizePartyId(p.party_id)
    if (pid <= 0) continue
    out.push({
      partyId: pid,
      partyEpoch: typeof p.party_epoch === "number" ? p.party_epoch : 0,
      relayPolicy: sanitizeSingleLine(p.relay_policy || "", 32),
      memberCount: typeof p.member_count === "number" && p.member_count >= 0 ? p.member_count : 0,
      nextSeq: typeof p.next_seq === "number" && p.next_seq >= 0 ? p.next_seq : 0
    })
  }
  return out
}

function parseFriends(rawText) {
  var data = parseJsonSafe(rawText)
  if (!data || typeof data !== "object" || Array.isArray(data)) {
    return { friends: [], pendingInvites: [] }
  }
  var friends = []
  var rawFriends = Array.isArray(data.friends) ? data.friends : []
  for (var i = 0; i < rawFriends.length; i++) {
    var f = rawFriends[i]
    if (!f || typeof f !== "object") continue
    var handle = normalizeHandle(f.handle)
    if (handle === "") continue
    friends.push({
      accountId: typeof f.account_id === "number" ? f.account_id : 0,
      handle: handle,
      state: sanitizeSingleLine(f.state || "accepted", 24),
      presence: sanitizeSingleLine(f.presence || "offline", 24),
      client: sanitizeSingleLine(f.client || "", 32),
      partyRoomCode: normalizeRoomCode(f.party_room_code),
      joinable: f.joinable === true
    })
  }
  var pendingInvites = []
  var rawInvites = Array.isArray(data.pending_invites) ? data.pending_invites : []
  for (var j = 0; j < rawInvites.length; j++) {
    var inv = rawInvites[j]
    if (!inv || typeof inv !== "object") continue
    pendingInvites.push({
      partyId: normalizePartyId(inv.party_id),
      roomCode: normalizeRoomCode(inv.room_code),
      fromHandle: normalizeHandle(inv.from_handle) || "peer",
      createdAtMs: typeof inv.created_at_ms === "number" ? inv.created_at_ms : 0
    })
  }
  return { friends: friends, pendingInvites: pendingInvites }
}

function parseInbox(rawText) {
  var data = parseJsonSafe(rawText)
  if (!data || !Array.isArray(data.drops)) return { drops: [], skippedCount: 0 }
  var drops = []
  for (var i = 0; i < data.drops.length; i++) {
    var d = data.drops[i]
    if (!d || typeof d !== "object") continue
    drops.push({
      dropId: typeof d.drop_id === "number" ? d.drop_id : 0,
      senderHandle: normalizeHandle(d.sender_handle) || "peer",
      createdAtMs: typeof d.created_at_ms === "number" ? d.created_at_ms : 0,
      preview: sanitizeSingleLine(d.body || "", 72)
    })
  }
  var skippedCount = Array.isArray(data.skipped) ? data.skipped.length : 0
  return { drops: drops, skippedCount: skippedCount }
}

function activePartyMemberCount(status, parties) {
  if (!status || status.activePartyId <= 0) return 0
  if (!Array.isArray(parties)) return 0
  for (var i = 0; i < parties.length; i++) {
    if (parties[i].partyId === status.activePartyId) {
      return parties[i].memberCount
    }
  }
  return 0
}

function countOnlineFriends(friends) {
  if (!Array.isArray(friends)) return 0
  var count = 0
  for (var i = 0; i < friends.length; i++) {
    if (friends[i].presence === "online" || friends[i].presence === "in_party") {
      count += 1
    }
  }
  return count
}

function formatBarLabel(state, showBadgeCount) {
  var icon = "󰍡"
  if (!state) return icon
  if (state.errorKind === "missing" || state.errorKind === "unauthenticated") {
    return icon
  }
  if (!showBadgeCount) return icon
  var alerts = (state.pendingInvites ? state.pendingInvites.length : 0) +
    (state.inboxDrops ? state.inboxDrops.length : 0)
  if (alerts > 0) {
    return icon + " " + String(alerts)
  }
  if (state.status && state.status.activePartyId > 0) {
    var members = activePartyMemberCount(state.status, state.parties)
    return members > 0 ? (icon + " " + String(members)) : icon
  }
  return icon
}

function formatTooltip(state) {
  if (!state) return "Multiplayer"
  if (state.errorKind === "missing") {
    return "Multiplayer — mp-outpost not installed"
  }
  if (state.errorKind === "unauthenticated") {
    return "Multiplayer — Sign in with mp-outpost login"
  }
  if (state.errorKind === "daemon_stopped") {
    return "Multiplayer — Outpost daemon offline"
  }
  if (state.errorKind === "error") {
    return "Multiplayer — " + sanitizeSingleLine(state.errorMessage || "Status unavailable", 80)
  }
  if (!state.status) return "Multiplayer — Checking status…"

  var parts = []
  if (state.status.handle !== "") {
    parts.push("@" + state.status.handle)
  } else {
    parts.push("Multiplayer")
  }
  if (state.status.activePartyId > 0) {
    var members = activePartyMemberCount(state.status, state.parties)
    var code = state.status.activePartyRoomCode !== "" ? (" " + state.status.activePartyRoomCode) : ""
    parts.push("In party" + code + (members > 0 ? (" (" + String(members) + " live)") : ""))
  } else if (state.status.controlWsConnected) {
    parts.push("Online")
  } else {
    parts.push("Reconnecting")
  }
  var invites = state.pendingInvites ? state.pendingInvites.length : 0
  if (invites > 0) {
    parts.push(String(invites) + (invites === 1 ? " invite" : " invites"))
  }
  var drops = state.inboxDrops ? state.inboxDrops.length : 0
  if (drops > 0) {
    parts.push(String(drops) + (drops === 1 ? " inbox drop" : " inbox drops"))
  }
  return parts.join(" · ")
}

function clampRefreshMs(seconds) {
  var parsed = Number(seconds)
  if (!isFinite(parsed) || parsed < 5) parsed = 15
  if (parsed > 300) parsed = 300
  return Math.round(parsed) * 1000
}
