# Torrent engine evaluation (2026-12-27)

Options for native iOS:
- librqbit (Rust): mature, but needs Rust XCFramework cross-compile +
  Swift FFI bridge; binary size + build complexity high, iOS background
  download limits (no long-running bg torrenting; foreground + BGProcessingTask
  windows only).
- SwiftTorrent / libtorrent Swift wrappers: libtorrent XCFramework builds
  exist but unmaintained for current Xcode; App Store review risk for
  torrent clients (fine for personal sideload).
- WebTorrent: WebRTC peers only, not real swarm — dishonest as "torrent".

Decision: DEFERRED, labelled in UI. Magnet attach stored per entry today.
Next step when prioritised: librqbit XCFramework spike (1-2 days), foreground
download to Documents/Media, then entry becomes Local · full (bg playback).
No torrent index/search built in; user pastes own magnet per entry.
