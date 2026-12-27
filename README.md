# museic (native iOS)

Proper phone app replacing the web space: real background playback,
lock-screen controls, local library, catalogue search, YouTube auto-match.

## Build / run (Mac)

1. Copy this repo to the Mac (or clone once a remote exists — local-only for now).
2. Open `MediaPlayer.xcodeproj` in Xcode.
3. Signing & Capabilities: pick your personal team (free Apple ID works).
4. Plug in iPhone, select it, Run (⌘R). Trust the developer cert on phone:
   Settings → General → VPN & Device Management.

Free Apple ID signing limits: app expires after 7 days (re-run from Xcode to
refresh), max 3 sideloaded apps, no TestFlight/App Store. Paid developer
account ($99/yr) removes expiry and enables TestFlight.

Simulator: pick any iPhone simulator, Run. Background audio/lock screen
only meaningful on a real device.

## Background playback

- Local files + direct streams: `AVAudioSession .playback` + `audio`
  background mode + Now Playing / remote commands → plays locked/background.
- YouTube embed: foreground only (YouTube/platform limit, honest label in UI).
  Matched catalogue tracks play full via embed in-app; for gym/background,
  attach a local file to the entry.

## YouTube key

Settings → YouTube API key. Free key: console.cloud.google.com → project →
enable YouTube Data API v3 → Credentials → API key → restrict to that API.
Auto-match runs on search/play, results cached on device.

## Status 2026-12-27

- v0.1.0 builds: `xcodebuild -sdk iphoneos` BUILD SUCCEEDED on Mac
  (Xcode 27.3, unsigned). Simulator runtime on Mac is out of date vs Xcode
  (CoreSimulator mismatch) — device build is the verified path.
- Copy already on Mac at `~/dev/media-player-app` for Xcode Run.
- Parity pass 2026-12-27: artist/album pages (Deezer top/albums/singles/
  related, auto-match), free streams (Audius, Internet Archive, Radio
  Browser, Podcasts, Openverse, Jamendo optional key — toggles in Settings),
  synced lyrics (LRCLIB), queue (play next/add/reorder/remove/jump),
  repeat off/all/one, swipe Like/Play Next/Queue, playlist detail + add-to,
  video playback local/stream in Now Playing, app icon, display name museic.
- Torrent engine: evaluated, deferred honestly (docs/TORRENT-EVAL.md);
  magnet attach stored per entry, no index, no downloader redirect.
- Still unverified on device: bg playback, lock screen, embed audio,
  swipe feel — needs Xcode Run to iPhone.
