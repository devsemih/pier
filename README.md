<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Pier">
</p>

<h1 align="center">Pier</h1>

<p align="center">
  <b>See every local server on your Mac, right from the menu bar.</b><br>
  Open it, copy it or stop it in one click. Native, tiny and private.
</p>

<p align="center">
  <a href="https://github.com/devsemih/pier/releases/latest"><b>Download for macOS</b></a>
  &nbsp;·&nbsp;
  <a href="#how-it-works">How it works</a>
  &nbsp;·&nbsp;
  <a href="#build-from-source">Build from source</a>
</p>

<p align="center">
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-111111">
  <img alt="Free and open source" src="https://img.shields.io/badge/price-free-111111">
  <img alt="MIT license" src="https://img.shields.io/badge/license-MIT-111111">
</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/demo-dark.gif">
    <img src="docs/images/demo-light.gif" width="560" alt="Pier's menu bar panel: seven dev servers shown as glowing segments of a dot-matrix bar, a server being stopped and a new one appearing">
  </picture>
</p>

## Why Pier

`Port 3000 is already in use.` Again. Which terminal tab was that? Was it the old Next.js app or the API you forgot about yesterday?

Pier answers that before you have to ask. Every dev server, database and tool listening on your Mac shows up in the menu bar with the project it belongs to, so you can open it, copy its address or stop it without hunting for a PID.

## Features

- **Knows your projects.** Sees `next-server` and shows **storefront · Next.js**. Recognizes Next.js, Vite, Astro, Nuxt, Remix, Expo, Storybook, Remotion, Wrangler, Bun, Deno, Django, Flask, Uvicorn, Rails, PHP, Postgres, MySQL, MongoDB, Redis, Docker, Ollama and more.
- **A living bar.** Every server is a segment sized by its memory. The busier it is, the more its dots sparkle. Point at one to light it up.
- **One click away.** Click a server to open it in your browser. Hover for copy and stop. Right-click to copy the PID or reveal the project in Finder.
- **Stops safely.** The first click asks, the second click stops. Pier sends a polite `SIGTERM` and only forces it if the server doesn't quit.
- **Spots forgotten servers.** If something has been idle for over a day, Pier tells you how much memory it's holding and offers to stop it.
- **Menu bar at a glance.** The icon is a 3×3 grid of dots. One dot lights up per running server.
- **Stays out of the way.** Apps and macOS services (AirPlay, Rapport, Figma, Discord…) are tucked into their own section with their real icons.
- **Feels like a Mac app.** Light and dark mode, smooth spring animations, keyboard shortcuts (`⌘R` rescan, `Esc` close, `⌘Q` quit) and launch at login.

## Install

1. Download the latest `Pier.dmg` from [Releases](https://github.com/devsemih/pier/releases/latest).
2. Drag Pier to Applications and open it. It's signed and notarized by Apple.
3. Look for the dot grid in your menu bar.

Pier requires macOS 15 or later.

Pier doesn't show a Dock icon. To quit, open the panel and choose **Quit Pier** from the `···` menu, or right-click the menu bar icon.

## How it works

Pier reads listening TCP sockets straight from the kernel with `libproc`, the same source `lsof` uses, without spawning a single process. A scan takes a fraction of a second and barely touches the CPU. It runs every 1.5 seconds while the panel is open and every 5 seconds otherwise.

For each process it looks at the executable, its arguments and its working directory, then walks up to the nearest `package.json`, `pyproject.toml`, `Gemfile`, `go.mod` or `.git` to find the project name.

**Private by design.** Pier has no network code, no analytics and no account. It never asks for an administrator password, so it only sees processes that belong to you, just like `lsof` without `sudo`.

## Build from source

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/devsemih/pier.git
cd pier
xcodegen generate
open Pier.xcodeproj
```

The project signs with "Sign to Run Locally" by default, so it builds without a developer account. To use your own team, copy `Config/Signing.xcconfig.example` to `Config/Signing.xcconfig`.

### Handy flags

```bash
# Print what Pier sees and exit
Pier.app/Contents/MacOS/Pier -dump YES

# Run with made-up servers (for screenshots)
Pier.app/Contents/MacOS/Pier -demo YES -appearance dark
```

`scripts/make-gif.sh` records the demo tour above and turns it into the README GIFs. `scripts/release.sh` builds a signed, notarized DMG and, with `--publish`, tags the version and creates the GitHub release.

## License

MIT © 2026 Semih Aslan
