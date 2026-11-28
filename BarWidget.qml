import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "io.github.antimeme-ai.omarchy-multiplayer"

  property var statusData: null
  property var parties: []
  property var friends: []
  property var pendingInvites: []
  property var inboxDrops: []
  property int skippedInboxCount: 0
  property string errorKind: ""
  property string errorMessage: ""
  property string actionError: ""
  property bool loading: false
  property int refreshGeneration: 0

  // Quattro shell.summon/hide/toggle contract (no per-monitor IpcHandler collision).
  readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
  readonly property bool popoutSwitchClosing: panelLoader.item ? panelLoader.item.popoutSwitchClosing === true : false

  readonly property int refreshIntervalMs: Model.clampRefreshMs(root.setting("refreshIntervalSec", 15))
  readonly property bool showInboxCount: root.boolSetting("showInboxCount", true)
  readonly property bool showBadgeCount: root.boolSetting("showBadgeCount", true)

  readonly property bool inParty: statusData !== null && statusData.activePartyId > 0
  readonly property bool online: statusData !== null && statusData.controlWsConnected === true
  readonly property int alertCount: pendingInvites.length + inboxDrops.length
  readonly property bool hasAttention: alertCount > 0 || (statusData !== null && statusData.dualHostChurnAlert === true)

  readonly property var snapshotState: ({
    status: root.statusData,
    parties: root.parties,
    friends: root.friends,
    pendingInvites: root.pendingInvites,
    inboxDrops: root.inboxDrops,
    errorKind: root.errorKind,
    errorMessage: root.errorMessage
  })

  readonly property string barLabel: Model.formatBarLabel(root.snapshotState, root.showBadgeCount)
  readonly property string barTooltip: Model.formatTooltip(root.snapshotState)

  readonly property var mirroredProperties: [
    "bar", "settings", "statusData", "parties", "friends",
    "pendingInvites", "inboxDrops", "skippedInboxCount",
    "errorKind", "errorMessage", "actionError", "loading"
  ]

  function boolSetting(key, fallback) {
    var value = root.setting(key, fallback)
    if (typeof value === "boolean") return value
    if (value === undefined || value === null) return fallback
    return String(value).toLowerCase() === "true"
  }

  function injectPanel() {
    var target = panelLoader.item
    if (!target) return
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    for (var i = 0; i < root.mirroredProperties.length; i++) {
      var name = root.mirroredProperties[i]
      if (name in target) target[name] = root[name]
    }
  }

  function clearStateWithError(kind, message) {
    root.loading = false
    root.statusData = null
    root.parties = []
    root.friends = []
    root.pendingInvites = []
    root.inboxDrops = []
    root.skippedInboxCount = 0
    root.errorKind = kind
    root.errorMessage = message
    root.injectPanel()
  }

  function open() {
    if (panelLoader.item) panelLoader.item.open()
    root.refresh()
  }

  function close() {
    if (panelLoader.item) panelLoader.item.close()
  }

  function closeForPopoutSwitch() {
    if (panelLoader.item && panelLoader.item.closeForPopoutSwitch) {
      panelLoader.item.closeForPopoutSwitch()
    } else {
      root.close()
    }
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.open()
  }

  function refresh() {
    if (statusProc.running) return
    root.refreshGeneration += 1
    root.loading = true
    root.actionError = ""
    statusProc.runGen = root.refreshGeneration
    statusProc.sawExited = false
    statusProc.outText = ""
    statusProc.errText = ""
    statusProc.command = ["mp-outpost", "--json", "party", "status"]
    statusDeadlineTimer.restart()
    statusProc.running = true
    root.injectPanel()
  }

  function refreshSecondary(gen) {
    if (!partyListProc.running) {
      partyListProc.runGen = gen
      partyListProc.sawExited = false
      partyListProc.outText = ""
      partyListProc.command = ["mp-outpost", "--json", "party", "list"]
      partyListProc.running = true
    }
    if (!friendsProc.running) {
      friendsProc.runGen = gen
      friendsProc.sawExited = false
      friendsProc.outText = ""
      friendsProc.command = ["mp-outpost", "--json", "friends"]
      friendsProc.running = true
    }
    if (root.showInboxCount && !inboxProc.running) {
      inboxProc.runGen = gen
      inboxProc.sawExited = false
      inboxProc.outText = ""
      inboxProc.command = ["mp-outpost", "--json", "inbox", "read"]
      inboxProc.running = true
    } else if (!root.showInboxCount) {
      root.inboxDrops = []
      root.skippedInboxCount = 0
      root.injectPanel()
    }
  }

  onShowInboxCountChanged: {
    if (!root.showInboxCount) {
      root.refreshGeneration += 1
      if (inboxProc.running) inboxProc.running = false
      root.inboxDrops = []
      root.skippedInboxCount = 0
      root.injectPanel()
    } else if (root.statusData !== null) {
      root.refresh()
    }
  }

  function launchChat(targetArg) {
    var args = ["omarchy-launch-tui", "mp-outpost", "chat"]
    var cleaned = Model.sanitizeSingleLine(targetArg || "", 64)
    if (cleaned !== "" && !/^-/.test(cleaned) && /^[A-Za-z0-9@._-]+$/.test(cleaned)) {
      args.push(cleaned)
    }
    Quickshell.execDetached(args)
    root.close()
  }

  function launchLogin() {
    Quickshell.execDetached(["omarchy-launch-tui", "mp-outpost", "login"])
    root.close()
  }

  function launchInvite() {
    Quickshell.execDetached(["omarchy-launch-tui", "mp-outpost", "invite"])
    root.close()
  }

  function joinFriend(handle) {
    var normalized = Model.normalizeHandle(handle)
    if (normalized === "") return
    Quickshell.execDetached(["omarchy-launch-tui", "mp-outpost", "chat", "@" + normalized])
    root.close()
  }

  function joinInvite(partyId, roomCode) {
    var pid = Model.normalizePartyId(partyId)
    var code = Model.normalizeRoomCode(roomCode)
    if (code !== "") {
      // `mp-outpost chat <code>` joins and stays open in interactive party chat.
      Quickshell.execDetached(["omarchy-launch-tui", "mp-outpost", "chat", code])
      root.close()
      return
    }
    if (joinProc.running) return
    root.actionError = ""
    joinProc.targetPartyId = pid
    joinProc.sawExited = false
    joinProc.errText = ""
    joinProc.command = pid > 0
      ? ["mp-outpost", "--json", "join", String(pid)]
      : ["mp-outpost", "--json", "join"]
    joinProc.running = true
    root.injectPanel()
  }

  function leaveParty() {
    if (leaveProc.running) return
    root.actionError = ""
    leaveProc.sawExited = false
    leaveProc.errText = ""
    leaveProc.command = ["mp-outpost", "--json", "leave"]
    leaveProc.running = true
    root.injectPanel()
  }

  Timer {
    id: statusDeadlineTimer
    interval: 10000
    repeat: false
    onTriggered: {
      if (statusProc.running) {
        statusProc.running = false
        root.clearStateWithError("error", "mp-outpost status timed out")
      }
    }
  }

  Process {
    id: statusProc
    property int runGen: 0
    property bool sawExited: false
    property int exitCode: 0
    property bool outDone: false
    property bool errDone: false
    property string outText: ""
    property string errText: ""
    function maybeFinalize() {
      if (!sawExited || !outDone || !errDone) return
      statusDeadlineTimer.stop()
      if (runGen !== root.refreshGeneration) return
      root.loading = false
      if (exitCode === 0) {
        var parsed = Model.parseStatus(outText)
        if (parsed) {
          root.statusData = parsed
          root.errorKind = ""
          root.errorMessage = ""
          root.refreshSecondary(runGen)
        } else {
          root.clearStateWithError("error", "Unrecognized status payload from mp-outpost")
        }
      } else {
        var classified = Model.classifyOutpostError(exitCode, errText)
        root.clearStateWithError(classified.kind, classified.message)
      }
      outText = ""
      errText = ""
      root.injectPanel()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { statusProc.outText = text; statusProc.outDone = true; statusProc.maybeFinalize() }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { statusProc.errText = text; statusProc.errDone = true; statusProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        outDone = false
        errDone = false
      } else if (!sawExited) {
        statusDeadlineTimer.stop()
        if (runGen === root.refreshGeneration) {
          root.clearStateWithError("missing", "mp-outpost not installed")
        }
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Process {
    id: partyListProc
    property int runGen: 0
    property bool sawExited: false
    property int exitCode: 0
    property bool outDone: false
    property string outText: ""
    function maybeFinalize() {
      if (!sawExited || !outDone) return
      if (runGen !== root.refreshGeneration) return
      root.parties = exitCode === 0 ? Model.parsePartyList(outText) : []
      outText = ""
      root.injectPanel()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { partyListProc.outText = text; partyListProc.outDone = true; partyListProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        outDone = false
      } else if (!sawExited && runGen === root.refreshGeneration) {
        root.parties = []
        root.injectPanel()
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Process {
    id: friendsProc
    property int runGen: 0
    property bool sawExited: false
    property int exitCode: 0
    property bool outDone: false
    property string outText: ""
    function maybeFinalize() {
      if (!sawExited || !outDone) return
      if (runGen !== root.refreshGeneration) return
      if (exitCode === 0) {
        var parsed = Model.parseFriends(outText)
        root.friends = parsed.friends
        root.pendingInvites = parsed.pendingInvites
      } else {
        root.friends = []
        root.pendingInvites = []
      }
      outText = ""
      root.injectPanel()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { friendsProc.outText = text; friendsProc.outDone = true; friendsProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        outDone = false
      } else if (!sawExited && runGen === root.refreshGeneration) {
        root.friends = []
        root.pendingInvites = []
        root.injectPanel()
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Process {
    id: inboxProc
    property int runGen: 0
    property bool sawExited: false
    property int exitCode: 0
    property bool outDone: false
    property string outText: ""
    function maybeFinalize() {
      if (!sawExited || !outDone) return
      if (runGen !== root.refreshGeneration || !root.showInboxCount) return
      if (exitCode === 0) {
        var parsed = Model.parseInbox(outText)
        root.inboxDrops = parsed.drops
        root.skippedInboxCount = parsed.skippedCount
      } else {
        root.inboxDrops = []
        root.skippedInboxCount = 0
      }
      outText = ""
      root.injectPanel()
    }
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: { inboxProc.outText = text; inboxProc.outDone = true; inboxProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        outDone = false
      } else if (!sawExited && runGen === root.refreshGeneration) {
        root.inboxDrops = []
        root.skippedInboxCount = 0
        root.injectPanel()
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Process {
    id: joinProc
    property int targetPartyId: 0
    property bool sawExited: false
    property int exitCode: 0
    property bool errDone: false
    property string errText: ""
    function maybeFinalize() {
      if (!sawExited || !errDone) return
      if (exitCode !== 0) {
        root.actionError = Model.sanitizeSingleLine(errText || "mp-outpost join failed", 120)
        errText = ""
        root.injectPanel()
      } else {
        root.actionError = ""
        errText = ""
        var chatArgs = targetPartyId > 0
          ? ["omarchy-launch-tui", "mp-outpost", "chat", "--party", String(targetPartyId)]
          : ["omarchy-launch-tui", "mp-outpost", "chat"]
        Quickshell.execDetached(chatArgs)
        root.close()
        root.refresh()
      }
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { joinProc.errText = text; joinProc.errDone = true; joinProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        errDone = false
      } else if (!sawExited) {
        root.actionError = "Failed to launch mp-outpost join"
        root.injectPanel()
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Process {
    id: leaveProc
    property bool sawExited: false
    property int exitCode: 0
    property bool errDone: false
    property string errText: ""
    function maybeFinalize() {
      if (!sawExited || !errDone) return
      if (exitCode !== 0) {
        root.actionError = Model.sanitizeSingleLine(errText || "mp-outpost leave failed", 120)
      } else {
        root.actionError = ""
      }
      errText = ""
      root.refresh()
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: { leaveProc.errText = text; leaveProc.errDone = true; leaveProc.maybeFinalize() }
    }
    onRunningChanged: {
      if (running) {
        errDone = false
      } else if (!sawExited) {
        root.actionError = "Failed to launch mp-outpost leave"
        root.injectPanel()
      }
    }
    onExited: function(code) {
      exitCode = code
      sawExited = true
      maybeFinalize()
    }
  }

  Timer {
    id: pollTimer
    interval: root.refreshIntervalMs
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Loader {
    id: panelLoader
    active: true
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectPanel()
      Qt.callLater(root.injectPanel)
    }
  }

  onBarChanged: injectPanel()
  onSettingsChanged: injectPanel()

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barLabel
    active: root.inParty || root.hasAttention
    dimmed: !root.online && !root.inParty
    fontSize: Style.font.body
    tooltipText: root.barTooltip

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.MiddleButton) {
        root.refresh()
      } else if (mouseButton === Qt.RightButton) {
        root.launchChat("")
      } else {
        root.togglePanel()
      }
    }
  }
}
