# Media player — plan (2026-12-27, pre-build, decisions open)

Context: Spotify Premium Family cancelled unexpectedly, no money for Individual.
Goal: custom player replacing it. Audio + video. Local files, catalogue APIs,
torrent downloader, free-stream APIs, multi-API support. Nothing built yet —
Patrik stopped the first build to plan first.

## Hard truth up front

A player is buildable. Spotify's catalogue is not cloneable for free.
Free full-track streams exist only where rights allow: Audius, Jamendo (CC),
Internet Archive, Openverse (CC), radio, podcasts. Commercial catalogue APIs
(Deezer/iTunes) give metadata + 30s previews only. So the real replacement
mix = local library (owned/downloaded files) + free-stream providers +
previews for discovery. Torrent = user-supplied magnet/.torrent only,
no pirate index built in.

## Recommended stack (my pick, undecided)

Desktop-first native app, phone companion later. Rationale: torrent engine,
filesystem library, mkv/HEVC video, offline files all need native; a browser
tab can't do real torrents (WebTorrent = WebRTC peers only, most swarms
unreachable) or reliable background/offline playback on iPhone.

- Shell: Tauri 2 (Windows + macOS first, Linux free, mobile later)
- UI: React 19 + TypeScript + Vite, Bun tooling — matches Patrik defaults
- Styling: Tailwind + shadcn/Base UI, OLED grayscale, accent parameter,
  every element adjustable (settings/drag/context menu/persistence)
- State/data: TanStack Query + Router + Virtual, Zustand, dnd-kit,
  lucide icons, tinykeys keybindings, zod validation
- Core: Rust — librqbit (torrent: DHT/uTP/resume/seeding, in-process),
  sqlx + SQLite (library, FTS5 search; Postgres only if sync server appears),
  lofty (audio metadata/tags), notify (folder watching), reqwest + serde
  (provider APIs), blake3 (file identity/dedupe), tracing
- Playback: HTML media element v1 (mp3/flac?/mp4/webm), mpv/libmpv embedded
  phase 2 for mkv/HEVC/AV1/DTS + half-downloaded torrent streaming.
  WebAudio for EQ/visualizer/gapless-ish audio in UI layer.
- Config: .df blocks = component parameters, same convention as big system;
  provider registry is data, not code paths.

Alternatives rejected: Electron (heavy, same webview codec limits, no Rust
core synergy), pure PWA (no real torrent, iOS offline/background weak),
Rune/framework build (right long-term home as workspace plugin, wrong for
getting music back this week — port later, provider/core design stays portable).

## Provider layer (multi-API core design)

One trait/interface, providers are plugins with declared capabilities:
search / catalogue / stream(full|preview) / download / lyrics / artwork.
Toggle per provider, search one or all, unified results with source badges,
honest labels (full vs 30s preview vs radio), per-provider settings/keys,
rate-limit + cache layer in Rust core, failures shown per provider, never
silently empty.

Catalogue/metadata:
- MusicBrainz + Cover Art Archive — free, no key, ~1 req/s, canonical IDs
- iTunes Search — no key, ~20/min, artwork + 30s previews, podcasts
- Deezer — catalogue + 30s previews; new app access reportedly paused, verify
- TMDB (video catalogue, free key) / TVmaze (TV, no key)
- LRCLIB — synced lyrics, free

Free full streams:
- Audius — no key (app_name), full tracks, indie/electronic skew
- Jamendo — free client_id, full CC tracks, non-commercial terms
- Internet Archive — audio + video, public domain/CC, direct files
- Openverse — CC audio index, anonymous rate limits
- Radio Browser — live radio streams, no key
- Podcasts — RSS + iTunes podcast search, full episodes

Local:
- Folder watch + import, tag scan, dedupe by hash, playlists, queue,
  liked, history, resume positions (audio + video), subtitles .srt/.vtt,
  PiP/fullscreen/speed for video, MediaSession/OS media keys.

Torrent:
- librqbit in Rust core: magnet/.torrent add, file picker, sequential
  download for stream-while-downloading, pause/resume/seeding, speed/disk
  limits, completed files land in library with metadata match attempt.

## Phases

0. Spike (prove riskiest first): Tauri shell + play local mp3/mp4 + Audius
   stream + librqbit download one legal torrent (e.g. Archive/Wikimedia).
1. Library v1: import/watch/tags/search/playlists/queue, provider search
   (Audius/Jamendo/Archive/Radio + MusicBrainz/iTunes previews), audio UI.
2. Video + torrent UI: mpv embed, subtitles, resume, torrent manager,
   stream-while-downloading.
3. Phone/offline: PWA companion or Tauri mobile, sync library/playlists,
   download-for-offline from own library/providers where terms allow.
4. Fold into big system as workspace plugin when framework exists.

## Risks / open questions

- iPhone is where gym playback happens; desktop-first delays that. Mitigation:
  phase 3, or flip order (PWA first, torrent desktop-only later).
- Jamendo/Deezer terms + access can change; provider layer isolates it.
- Codec matrix in webview is poor for video until mpv lands.
- Where does the library live: desktop, Mac, s001 media server, all synced?
- Spotify playlist export: import track lists, match against providers/local,
  report unmatched honestly (no audio comes with it).

## Decisions for Patrik (in order)

1. Target first: DECIDED 2026-12-27 — phone has to work today. PWA/space
   v0 first (local import, free-stream providers, catalogue entries with
   user-pasted torrent link per entry), Tauri desktop core after.
   YouTube dropped entirely (embed useless to Patrik, downloader not built).
   Offline = local files + torrent downloads + providers that allow it.
2. Stack confirm: Tauri+React+Rust as above, or Electron / pure web
3. Library home: desktop / Mac / s001 / synced
4. Providers v1 set: Audius+Jamendo+Archive+Radio+MusicBrainz+iTunes, trim/add
5. Video depth v1: basic local playback now, mpv phase 2 — or mpv from start
6. Name
