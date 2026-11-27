# servicebar

A small macOS menu bar app to see and control my own local services, the ones that run as LaunchAgents (ReadVault, bgtracking, and whatever comes next).

Plain AppKit, built with `swiftc` from the Command Line Tools: no Xcode, no dependencies.

## Quick start

```sh
make test           # run the checks
make agent-install  # build, install to ~/Applications, start now and at every login
```

`make agent-install` also creates `~/.config/servicebar/services.json` from `services.example.json` when it does not exist yet.

## What you see

### The icon

| Icon | Meaning |
|---|---|
| ✓ `checkmark.circle` | Every service is up |
| ⚠ `exclamationmark.triangle.fill` | At least one service is down |
| ? `questionmark.circle` | The config file cannot be read |

A service is **up** when launchd has it running **and** its health check returns 2xx. A service with no health URL counts as up when it is running. The icon refreshes every 30 s and every time the menu opens. Hover over it for a tooltip with the same meaning.

### The menu

One line per service, rebuilt every time the menu opens:

```
●  ReadVault — running, pid 855, healthy
○  bgtracking — not loaded, not answering
```

`●` means up, `○` means down. The status reads:

| Text | Meaning |
|---|---|
| `running, pid N` | launchd has it running |
| `stopped` | Loaded in launchd but not running |
| `not loaded` | Not loaded in launchd (after Stop, or never bootstrapped) |
| `launchctl error` | `launchctl print` failed; the submenu shows its output |
| `healthy` / `not answering` | Health check result; left out when the service has no health URL |

Each line opens a submenu:

| Item | What it does | Enabled when |
|---|---|---|
| **Start** | `bootstrap` the plist if not loaded, otherwise `kickstart` | Not running |
| **Stop** | `bootout`: unloads it until the next login or Start; the plist stays | Loaded |
| **Restart** | `kickstart -k` (or `bootstrap` if not loaded) | Loaded |
| **Open** | Opens `url` in the default browser | `url` is set |
| **Show log** | Opens `log` in Console | `log` is set |

Actions run in the background. When one fails, an alert shows the exit code and the command output.

**Quit servicebar** closes the app. It stays closed until the next login: its agent only relaunches it after a crash.

## Configuration

`~/.config/servicebar/services.json`, read again every time the menu opens, so edits apply without restarting the app.

```json
{
  "services": [
    {
      "name": "ReadVault",
      "label": "com.readvault.app",
      "url": "http://localhost:3001",
      "health": "http://[::1]:8080/healthz",
      "log": "~/Library/Logs/readvault.log"
    }
  ]
}
```

| Field | Required | Meaning |
|---|---|---|
| `name` | yes | Shown in the menu |
| `label` | yes | The LaunchAgent label; its plist must be `~/Library/LaunchAgents/<label>.plist` |
| `url` | no | Address for **Open** |
| `health` | no | URL that must return 2xx within 2 s; `null` or missing means no health check |
| `log` | no | Log file for **Show log**; `~` is expanded |

Rules for `health`:

- It must name the address that really belongs to the service (`127.0.0.1` vs `[::1]`), not just `localhost`: another program may listen on the other one.
- It must be an endpoint that only answers 2xx when the service works. A SPA fallback that serves `index.html` with 200 for any path proves nothing.

To add a service: install its LaunchAgent the usual way, then add an entry to the config. Nothing else to rebuild or restart.

## Commands

| Command | What it does |
|---|---|
| `make test` | Builds and runs `Tests/main.swift` (assert-based; the Command Line Tools ship without XCTest) |
| `make build` | Builds `build/servicebar.app` |
| `make install` | Copies the app to `~/Applications/servicebar.app`; copies the example config if there is none |
| `make agent-install` | `install`, then writes `~/Library/LaunchAgents/com.servicebar.app.plist` and (re)loads it, which starts the app |
| `make agent-uninstall` | Stops the app and removes its agent; the app and config stay |
| `make clean` | Removes `build/` |

After changing the code, run `make agent-install` again to rebuild, reinstall and restart. It prints `make: [agent-install] Error 3 (ignored)` when the agent was not loaded yet; that is expected.

## How it works

The launchd domain is `gui/$(id -u)`. Every managed service has `KeepAlive`, so sending a signal is not a stop: launchd starts it again. That is why Stop uses `bootout`.

| Action | Command |
|---|---|
| State and PID | `launchctl print gui/<uid>/<label>`: top-level `state = running` and `pid = …`; exit code 113 means not loaded |
| Start (not loaded) | `launchctl bootstrap gui/<uid> ~/Library/LaunchAgents/<label>.plist` |
| Start (loaded) | `launchctl kickstart gui/<uid>/<label>` |
| Restart | `launchctl kickstart -k gui/<uid>/<label>` |
| Stop | `launchctl bootout gui/<uid>/<label>` |

Only the top-level keys of `launchctl print` (one tab of indentation) are read: nested sections such as endpoints have `state` lines of their own.

All services are checked in parallel, so opening the menu waits at most for the slowest health check (2 s timeout). With everything up it takes about 0.1 s.

The app's own agent (`com.servicebar.app.plist.in`, filled in by `make agent-install`):

- `RunAtLoad`: starts at login.
- `KeepAlive` → `SuccessfulExit = false`: relaunched after a crash, not after Quit.
- `ProcessType = Interactive`.
- stderr goes to `~/Library/Logs/servicebar.log`.

`Info.plist` sets `LSUIElement` (no Dock icon) and `NSAllowsLocalNetworking`, so plain HTTP to local addresses is allowed.

## Troubleshooting

| Symptom | Check |
|---|---|
| No icon in the menu bar | `launchctl print gui/$(id -u)/com.servicebar.app`, then `~/Library/Logs/servicebar.log`; reinstall with `make agent-install` |
| `?` icon | The menu shows the path and the JSON error; fix `~/.config/servicebar/services.json` |
| A service shows `not answering` but runs | `curl -i <health URL>`: wrong address (`127.0.0.1` vs `[::1]`), or it is still starting |
| Start fails with a bootstrap error | The plist is not at `~/Library/LaunchAgents/<label>.plist`, or it is invalid (`plutil -lint`) |

## Code layout

| Path | Contents |
|---|---|
| `Sources/Services.swift` | Everything without AppKit: config, `launchctl` calls and parsing, health checks, status rules |
| `Sources/main.swift` | The AppKit app: status item, menu, actions, alerts |
| `Tests/main.swift` | Checks for the parser, the status rules and the example config |
| `Info.plist` | Bundle metadata |
| `com.servicebar.app.plist.in` | Template for the app's own LaunchAgent |
| `services.example.json` | Example config with the current services |

## Services today

| Name | Label | Open | Health | Log |
|---|---|---|---|---|
| ReadVault | `com.readvault.app` | http://localhost:3001 | `http://[::1]:8080/healthz` → `{"status":"ok"}` | `~/Library/Logs/readvault.log` |
| bgtracking | `com.bgtracking.server` | http://localhost:8000 | `http://127.0.0.1:8000/healthz` → `{"status":"ok"}` | `~/Library/Logs/bgtracking.log` |

- ReadVault's agent is installed from its repo with `make agent-install API_ORIGIN='http://[::1]:8080'`. It starts Colima when it is down, so after a login it can take a minute or two to answer, and a Restart can too.
- Another program (`webserve`) sometimes listens on `127.0.0.1:8080`, which is why ReadVault's API is checked at `[::1]`.
- bgtracking's agent runs its server under `caffeinate -s` on port 8000, IPv4 only, which is why its health check names `127.0.0.1`. Unknown paths fall through to the SPA with 200, so only `/healthz` proves it is up.

## Environment

Intel Mac, macOS 12.7.6, Swift 5.7.2 from the Command Line Tools.

## Non-goals for now

- No SwiftUI `MenuBarExtra`: it needs macOS 13, and this machine runs macOS 12.7. Moving to it waits until the machine is on macOS 13 or later.
- No Xcode project, no dependencies, no notifications, no editing of LaunchAgents from the app, no management of services that are not mine.
