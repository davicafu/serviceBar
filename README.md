# servicebar

A small macOS menu bar app to see and control my own local services, the ones that run as LaunchAgents (ReadVault, bgtracking, and whatever comes next).

This file started as the brief; the first version is built.

## Usage

```sh
make test           # assert-based checks (no XCTest in the Command Line Tools)
make build          # build/servicebar.app
make install        # copy to ~/Applications; copy services.example.json to ~/.config/servicebar/services.json if missing
make agent-install  # install and load ~/Library/LaunchAgents/com.servicebar.app.plist (starts at login)
make agent-uninstall
```

The config is read from `~/.config/servicebar/services.json` each time the menu opens, so edits apply without restarting. A service is "up" when launchd has it running and its health check (if any) returns 2xx. "Quit servicebar" stays quit; the agent only relaunches it after a crash.

## Goal

One icon in the menu bar. Its menu lists each service with:

- whether launchd has it running, and its PID;
- whether it answers: an HTTP health check with a short timeout;
- **Start**, **Stop** and **Restart**;
- **Open** (its web address) and **Show log** (opens the log file in Console).

The icon itself shows at a glance whether every service is up.

## Scope of the first version

- Services come from a small config file (see `services.example.json`): label, name, URL, health URL, log path.
- The menu is rebuilt each time it opens (`NSMenuDelegate.menuNeedsUpdate`), plus a light poll (every 30 s or so) to keep the icon current.
- The app starts at login with its own LaunchAgent and has no Dock icon (`LSUIElement`).

## Non-goals for now

- No SwiftUI `MenuBarExtra`: it needs macOS 13, and this machine runs macOS 12.7. Moving to it waits until the machine is on macOS 13 or later.
- No Xcode project, no dependencies, no notifications, no editing of LaunchAgents from the app, no management of services that are not mine.

## Environment

- Intel Mac, macOS 12.7.6, Swift 5.7.2 from the Command Line Tools (no Xcode). Build with `swiftc` into a hand-made `.app` bundle (`Contents/MacOS/servicebar` + `Contents/Info.plist` with `LSUIElement = true`).
- AppKit: `NSStatusBar.system.statusItem(withLength:)` + `NSMenu`.

## Controlling a LaunchAgent

The domain is `gui/$(id -u)`. Every service below has `KeepAlive`, so sending a signal is not a stop: launchd starts it again.

| Action | Command |
|---|---|
| State and PID | `launchctl print gui/<uid>/<label>` (look at `state = running` and `pid = …`); exit code 113 when the agent is not loaded |
| Start (not loaded) | `launchctl bootstrap gui/<uid> ~/Library/LaunchAgents/<label>.plist` |
| Restart | `launchctl kickstart -k gui/<uid>/<label>` |
| Stop until the next login or Start | `launchctl bootout gui/<uid>/<label>` (the plist stays, so it comes back at login) |

## Services today

| Name | Label | Open | Health | Log |
|---|---|---|---|---|
| ReadVault | `com.readvault.app` | http://localhost:3001 | `http://[::1]:8080/healthz` → `{"status":"ok"}` | `~/Library/Logs/readvault.log` |
| bgtracking | `com.bgtracking.server` | http://localhost:8000 | `http://127.0.0.1:8000/healthz` → `{"status":"ok"}` | `~/Library/Logs/bgtracking.log` |

Notes:

- ReadVault's agent is installed from its repo with `make agent-install API_ORIGIN='http://[::1]:8080'`. It starts Colima when it is down, so after a login it can take a minute or two to answer.
- Another program (`webserve`) sometimes listens on `127.0.0.1:8080`, which is why ReadVault's API is checked at `[::1]`. A health check must name the address that really belongs to the service.
- bgtracking's agent runs its server under `caffeinate -s` on port 8000, IPv4 only, which is why its health check names `127.0.0.1`. Unknown paths fall through to the SPA with 200, so only `/healthz` proves it is up.
