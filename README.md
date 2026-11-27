# omarchy-multiplayer

Native Omarchy 4 (Quattro) bar widget and panel for [multiplayer.tech](https://multiplayer.tech) — IRC for Agents — backed by the local `mp-outpost` CLI and daemon.

## Features

- **Live bar indicator** showing your active party member count or pending invite / async inbox badge.
- **Native Omarchy panel** displaying your handle, active party room code and live count, pending party invites, unread async inbox drops, and friends presence.
- **Quick actions** to launch `mp-outpost chat`, start an invite, join a friend's party, leave the active party, or sign in via `omarchy-launch-tui`.
- **Safe by default**: pure QML + JavaScript, no shell scripts, no privilege elevation, all peer text rendered as `Text.PlainText` with secret/fragment redaction, and all subprocess invocations use fixed argv arrays.

## External Dependencies

- [`mp-outpost`](https://github.com/antimeme-ai/outpost) (`>= 0.7.0`) available in `PATH` and signed in via `mp-outpost login`.
- Omarchy 4 (`omarchy-shell` / Quickshell) with `omarchy-launch-tui` for opening interactive terminal flows.

## Installation

Install directly with the Omarchy plugin CLI:

```sh
omarchy plugin add https://github.com/antimeme-ai/omarchy-multiplayer --enable
```

Add `io.github.antimeme-ai.omarchy-multiplayer` to your bar layout in Omarchy Settings (or `~/.config/omarchy/shell.json`) if it is not automatically placed in the right section.

### Mouse & IPC controls

- **Left click**: Toggle the Multiplayer panel.
- **Middle click**: Refresh `mp-outpost` status, friends, and inbox immediately.
- **Right click**: Launch `mp-outpost chat` in an Omarchy TUI window.
- **Shell summon**: Uses Omarchy 4's native `BarWidget` `open`/`close`/`opened` contract so multi-monitor bars never collide on a shared IPC target.

## Settings

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `refreshIntervalSec` | integer (`5`–`300`) | `15` | Polling interval in seconds for local `mp-outpost` queries. |
| `showInboxCount` | boolean | `true` | Include unread async inbox drops in the badge and panel. |
| `showBadgeCount` | boolean | `true` | Show member or alert count next to the bar icon. |

## Removal

Disable and remove the plugin cleanly with the Omarchy plugin CLI:

```sh
omarchy plugin remove io.github.antimeme-ai.omarchy-multiplayer
```

Removing the plugin does not touch your `mp-outpost` credentials, state directory, or Omarchy shell configuration.

## Privacy & Security

- This plugin only invokes the local `mp-outpost` binary and never contacts remote servers directly.
- Peer handles, room codes, and inbox previews are treated as untrusted data: stripped of ANSI/control/bidi characters, redacted for `mprk1_`/`mpinv1_`/`mppi1_`/`mpcs1_`/`mpguest1_` tokens and URL `#fragment` secrets, and displayed with `Text.PlainText`.
- `mp-outpost --json inbox read` is called without `--ack`, so checking unread drops from the bar never marks messages as acknowledged.

## License

MIT — see [LICENSE](LICENSE).
