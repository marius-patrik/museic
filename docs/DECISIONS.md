# Decisions carried from web v0 (2026-12-27)

- Native iPhone app now: background playback required (web space cannot).
- Apple Music layout geometry as closely as possible; overrides: no page
  titles, OLED black, accent parameter, tabs Home/Search/Library/Settings.
- One responsive component tree, mobile-first; no separate mobile/desktop.
- Minimal components; ease of use = UX; every mentioned UI element adjustable.
- Catalogue: Deezer primary + iTunes CZ (30s previews, honest labels).
- YouTube: automatic match (official audio/Topic preferred, duration check,
  cached, quota-aware), official embed only, user's own Data API key in
  Settings. No downloader/extraction. YouTube embed cannot background-play
  (platform limit) — local/stream playback does.
- Local files = offline library. Torrent/magnet attach per entry
  (user-pasted only, no index built in); native download engine later.
- Free-stream providers (Audius/Archive/Radio/Podcasts/Openverse/Jamendo)
  from web v0: port after core playback proven on device.
