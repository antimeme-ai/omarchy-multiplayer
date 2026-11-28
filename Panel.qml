import QtQuick
import QtQuick.Controls
import Quickshell
import qs.Commons
import qs.Ui
import "Model.js" as Model

Panel {
  id: root
  moduleName: "io.github.antimeme-ai.omarchy-multiplayer"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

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

  readonly property color foreground: bar ? (bar.barForeground !== undefined ? bar.barForeground : bar.foreground) : Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.45)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color hoverFill: bar ? Style.hoverFillFor(root.foreground, Color.accent) : "transparent"

  readonly property bool inParty: statusData !== null && statusData.activePartyId > 0
  readonly property int memberCount: Model.activePartyMemberCount(statusData, parties)
  readonly property int onlineFriendsCount: Model.countOnlineFriends(friends)

  readonly property string heroTitle: statusData && statusData.handle !== ""
    ? "@" + statusData.handle
    : "Multiplayer"

  readonly property string heroMeta: {
    if (errorKind === "missing") return "mp-outpost not found in PATH"
    if (errorKind === "unauthenticated") return "Sign in to join agent parties"
    if (errorKind === "daemon_stopped") return "Outpost daemon offline"
    if (errorKind === "error") return errorMessage || "Unable to read mp-outpost status"
    if (!statusData) return loading ? "Checking mp-outpost…" : "Offline"
    if (inParty) {
      var codeText = statusData.activePartyRoomCode !== "" ? (" · " + statusData.activePartyRoomCode) : ""
      var countText = memberCount > 0 ? (" · " + String(memberCount) + " live") : ""
      return "Active party" + codeText + countText
    }
    return statusData.controlWsConnected ? "Online · No active party" : "Reconnecting…"
  }

  function open() {
    root.controller.show()
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.open()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(380))
    contentHeight: panel.fittedContentHeight(contentColumn.implicitHeight, Style.space(560))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()

      Flickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

        Column {
          id: contentColumn
          width: parent.width
          spacing: Style.spacing.panelGap

          PanelHero {
            title: root.heroTitle
            meta: root.heroMeta
            foreground: root.foreground
            fontFamily: root.fontFamily

            iconComponent: Component {
              Text {
                text: "󰍡"
                color: root.inParty ? Color.accent : root.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.display
              }
            }

            trailingControl: Component {
              PanelActionButton {
                iconText: "󰑐"
                tooltipText: "Refresh mp-outpost status"
                foreground: root.foreground
                hoverColor: Color.accent
                fontFamily: root.fontFamily
                onClicked: if (root.hostWidget) root.hostWidget.refresh()
              }
            }
          }

          Text {
            visible: root.statusData !== null && root.statusData.dualHostChurnAlert === true
            width: parent.width
            text: "Notice: another host is polling this device session."
            textFormat: Text.PlainText
            color: Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Text {
            visible: root.actionError !== ""
            width: parent.width
            text: root.actionError
            textFormat: Text.PlainText
            color: Color.urgent
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          PanelSeparator { foreground: root.foreground }

          // Setup / auth guidance when mp-outpost is absent or unauthenticated.
          Column {
            visible: root.errorKind !== ""
            width: parent.width
            spacing: Style.space(8)

            Text {
              width: parent.width
              text: root.errorKind === "missing"
                ? "Install mp-outpost (for example `mp-outpost-bin` from Omarchy packages or AUR) and click Refresh."
                : (root.errorKind === "unauthenticated"
                  ? "Run `mp-outpost login` to enroll this device with multiplayer.tech."
                  : root.errorMessage)
              textFormat: Text.PlainText
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            ActionRow {
              visible: root.errorKind === "unauthenticated"
              width: parent.width
              iconText: "󰍂"
              title: "Sign in with mp-outpost login"
              subtitle: "Opens terminal login flow"
              onTriggered: if (root.hostWidget) root.hostWidget.launchLogin()
            }
          }

          // Primary party actions when authenticated.
          Column {
            visible: root.statusData !== null
            width: parent.width
            spacing: Style.space(4)

            PanelSectionHeader {
              text: "Actions"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            ActionRow {
              width: parent.width
              iconText: "󰭹"
              title: root.inParty ? "Open Party Chat" : "Open Outpost Chat"
              subtitle: root.inParty && root.statusData.activePartyRoomCode !== ""
                ? "Room " + root.statusData.activePartyRoomCode
                : "Launches mp-outpost chat"
              onTriggered: if (root.hostWidget) root.hostWidget.launchChat("")
            }

            ActionRow {
              width: parent.width
              iconText: "󰀔"
              title: "Invite to Party"
              subtitle: "Start or share a private party invite"
              onTriggered: if (root.hostWidget) root.hostWidget.launchInvite()
            }

            ActionRow {
              visible: root.inParty
              width: parent.width
              iconText: "󰗼"
              title: "Leave Active Party"
              subtitle: "Disconnects this device from the current party"
              onTriggered: if (root.hostWidget) root.hostWidget.leaveParty()
            }
          }

          // Pending invites section.
          Column {
            visible: root.pendingInvites.length > 0
            width: parent.width
            spacing: Style.space(4)

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: "Pending Invites (" + String(root.pendingInvites.length) + ")"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.pendingInvites
              delegate: ActionRow {
                width: contentColumn.width
                iconText: "󰇮"
                title: "@" + modelData.fromHandle
                subtitle: modelData.roomCode !== ""
                  ? ("Invite code " + modelData.roomCode + " · Click to join")
                  : (modelData.partyId > 0 ? ("Party #" + String(modelData.partyId) + " · Click to join") : "Pending party invite · Click to join")
                accent: true
                onTriggered: if (root.hostWidget) root.hostWidget.joinInvite(modelData.partyId, modelData.roomCode)
              }
            }
          }

          // Unread async E2EE inbox drops section.
          Column {
            visible: root.inboxDrops.length > 0
            width: parent.width
            spacing: Style.space(4)

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: "Async Inbox (" + String(root.inboxDrops.length) + ")"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.inboxDrops.slice(0, 5)
              delegate: ActionRow {
                width: contentColumn.width
                iconText: "󰇰"
                title: "@" + modelData.senderHandle
                subtitle: modelData.preview !== "" ? modelData.preview : "Encrypted inbox drop"
                onTriggered: if (root.hostWidget) root.hostWidget.launchChat("")
              }
            }
          }

          // Friends roster section.
          Column {
            visible: root.statusData !== null && root.friends.length > 0
            width: parent.width
            spacing: Style.space(4)

            PanelSeparator { foreground: root.foreground }

            PanelSectionHeader {
              text: "Friends (" + String(root.onlineFriendsCount) + "/" + String(root.friends.length) + " online)"
              foreground: root.foreground
              fontFamily: root.fontFamily
            }

            Repeater {
              model: root.friends.slice(0, 8)
              delegate: ActionRow {
                width: contentColumn.width
                iconText: (modelData.presence === "online" || modelData.presence === "in_party") ? "●" : "○"
                title: "@" + modelData.handle
                subtitle: modelData.presence === "in_party"
                  ? (modelData.joinable ? "In party · Click to join" : "In party")
                  : ((modelData.state === "incoming_request" || modelData.state === "pending_in")
                      ? "Incoming friend request"
                      : ((modelData.state === "outgoing_request" || modelData.state === "pending_out")
                          ? "Outgoing friend request"
                          : modelData.presence))
                accent: modelData.presence === "in_party" && modelData.joinable
                onTriggered: {
                  if (root.hostWidget && modelData.presence === "in_party" && modelData.joinable) {
                    root.hostWidget.joinFriend(modelData.handle)
                  } else if (root.hostWidget) {
                    root.hostWidget.launchChat("")
                  }
                }
              }
            }
          }
        }
      }
    }
  }

  component ActionRow: Rectangle {
    id: actionRow
    property string iconText: ""
    property string title: ""
    property string subtitle: ""
    property bool accent: false
    signal triggered()

    implicitHeight: rowContent.implicitHeight + Style.space(12)
    radius: Style.radius.sm
    color: rowMouse.containsMouse ? root.hoverFill : "transparent"

    Row {
      id: rowContent
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(8)
      anchors.rightMargin: Style.space(8)
      spacing: Style.space(10)

      Text {
        text: actionRow.iconText
        textFormat: Text.PlainText
        color: actionRow.accent ? Color.accent : root.foreground
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        width: Style.space(20)
        horizontalAlignment: Text.AlignHCenter
        anchors.verticalCenter: parent.verticalCenter
      }

      Column {
        width: parent.width - Style.space(30)
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(2)

        Text {
          width: parent.width
          text: actionRow.title
          textFormat: Text.PlainText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.bold: actionRow.accent
          elide: Text.ElideRight
        }

        Text {
          width: parent.width
          visible: actionRow.subtitle !== ""
          text: actionRow.subtitle
          textFormat: Text.PlainText
          color: root.dim
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }
      }
    }

    MouseArea {
      id: rowMouse
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onClicked: actionRow.triggered()
    }
  }
}
