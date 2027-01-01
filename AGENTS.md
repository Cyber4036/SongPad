# SongPad — Native iOS Target (`AGENTS.md`)

This document is the architectural blueprint and Android-to-iOS parity audit for building **SongPad for iOS** natively in **Swift + SwiftUI** (no cross-platform UI frameworks). It maps every model, database table, state machine, navigation route, binary file format, design token, and platform API from the Android codebase so agents and engineers can scaffold and implement the full app with 100% feature and file-format parity.

---

## 0. Toolchain, Target & Skills

- **Platform & Language**: Native iOS 17.0+ (Swift 6 strict concurrency, SwiftUI). Use `#available(iOS 18.0, *)` / `#available(iOS 26.0, *)` with fallbacks for newer APIs.
- **Installed SwiftUI Skill**: Always consult `.agents/skills/swiftui-expert-skill/SKILL.md` (and its `references/` topic files) before writing or reviewing SwiftUI views. Key invariants from the skill:
  - Use `@Observable` + `@State` (for view-owned models) and `@Bindable` (for injected observables needing bindings).
  - Treat each `View` as an invalidation boundary; keep high-frequency state (e.g., 10 Hz waveform amplitudes, playback playhead) scoped to the smallest leaf view.
  - Use stable IDs in `ForEach` (UUIDv7 `id`, never `.indices`); keep `@State` and `@FocusState` `private`.
  - Prefer native SwiftUI APIs over UIKit bridging unless required (e.g., custom multi-touch piano keyboard or `AVAudioEngine` integration).
  - Do **not** adopt Liquid Glass unless explicitly requested.

---

## 1. Repository Audit & Module-to-Package Mapping

The Android repo is strictly layered with zero cross-feature dependencies. Mirror this modularization in iOS using a root Xcode project (`ios/SongPad.xcodeproj`) backed by local Swift Packages (`ios/Packages/`):

| Android Module | Role | Proposed iOS Target / SPM Library | Direct Reuse from Android? |
|---|---|---|---|
| `:core:model` | Pure domain entities, enums, use cases, repository/engine contracts | `SongPadModel` (pure Swift) | Port 1:1 (logic & constants) |
| `:core:data` | Room 2.8 + `BundledSQLiteDriver`, FTS5, DAOs, repos, DataStore, maintenance workers | `SongPadData` (Swift + **GRDB.swift**) | Reuse exact SQLite + FTS5 DDL & triggers |
| `:core:data:testing` | In-memory fakes for all repository contracts | `SongPadDataTesting` | Port 1:1 for XCTest / Swift Testing |
| `:core:audio` | Oboe C++ capture, C++ piano sampler, LAME MP3, Media3 playback, transcoding, FGS | `SongPadAudio` (Swift + C++/ObjC++ target `CSongPadAudio`) | **Directly reuse** `piano_engine.h/.cpp`, `ring_buffer.h`, `sampler_tap.h`, 26 `.pcm` samples + `manifest.json`, and `lame/` C sources |
| `:core:midi` | Crash-safe `events.log`, SMF Type 0 serializer (480 PPQ), clock mapping | `SongPadMIDI` (pure Swift) | Port 1:1 (byte-exact tests) |
| `:core:ui` | Semantic color tokens, 4 themes, typography, waveform, ribbon player, sheets | `SongPadUI` (SwiftUI) | **Directly reuse** `caprasimo_regular.ttf` & `figtree_variable.ttf` |
| `:feature:capture` | MVI Record screen, multi-touch piano keyboard, mic permission, review-before-save | `FeatureCapture` | Port state machine + UI |
| `:feature:song` | Library screen, Song Detail (Home, Lyrics, Takes, Notes), PianoNotesInspector | `FeatureSong` | Port state machines + UI |
| `:feature:search` | Global & in-song FTS5 search with highlighted snippets & category filters | `FeatureSearch` | Port ViewModel + UI |
| `:feature:nudges` | User-controlled reminders (`Later today`, `Tomorrow`, `In 3 days`), local notifications | `FeatureNudges` | Port to `UNUserNotificationCenter` |
| `:feature:export` | `.songpad`/`.zip` bundle writer, WAV/MP3/M4A/FLAC/MIDI/TXT export, 2-stage unified importer | `FeatureExport` | Port with `ZIPFoundation` + `ExtAudioFile` + `libmp3lame` |
| `:app` | DI root, Navigation host, deep links, Settings, floating dock/rail, Share/Open-With | `SongPadApp` + `SongPadShareExtension` | Port to `NavigationStack` + Share Extension |

---

## 2. Data Models, Database Schema & FTS5 Search

### 2.1 Database Choice: **GRDB.swift** (Not SwiftData)
Android uses SQLite (schema **v2**) with **FTS5 virtual tables**, `unicode61 remove_diacritics 2`, `prefix = '2 3 4'`, `bm25(4.0, 1.0)`, `snippet()`, **12 SQLite triggers**, and **UUIDv7 TEXT primary keys**. SwiftData does not support FTS5 virtual tables or custom SQLite triggers. Use **GRDB.swift** (with `ValueObservation` for reactive streams) so the exact SQLite schema, triggers, and queries port verbatim.

Enable `PRAGMA foreign_keys = ON` on every database connection.

### 2.2 Tables & Columns (Schema v2)
Every user-data table embeds the 6 **SyncColumns** (written in V1, read by nothing; `sync_state` stays `'LOCAL_ONLY'`):
- `created_at INTEGER NOT NULL` (epoch ms)
- `updated_at INTEGER NOT NULL` (epoch ms)
- `deleted INTEGER NOT NULL DEFAULT 0` (0/1 soft delete)
- `deleted_at INTEGER` (nullable epoch ms)
- `sync_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY'` (`LOCAL_ONLY | PENDING_UPLOAD | SYNCED | PENDING_DELETE`)
- `revision INTEGER NOT NULL DEFAULT 1`

| Table | Primary Key & Columns | Foreign Keys & Indexes |
|---|---|---|
| `song` | `id TEXT PK`, `name TEXT`, `status TEXT` (`ONGOING\|FINISHED\|ARCHIVED`), `is_favorite INTEGER DEFAULT 0`, + SyncColumns | Indexes: `updated_at`, `sync_state`, `status` |
| `take` | `id TEXT PK`, `song_id TEXT NULL` (NULL = unfiled take), `name TEXT`, `type TEXT` (`VOICE\|PIANO\|VOICE_PIANO`), `status TEXT` (`RECORDING\|TRANSCODING\|READY\|ORPHANED\|FAILED`), `duration_ms INTEGER`, `audio_asset_id TEXT NULL`, `midi_asset_id TEXT NULL`, + SyncColumns | FK `song_id → song(id) ON DELETE CASCADE`. Indexes: `song_id`, `status`, `updated_at`, `sync_state` |
| `audio_asset` | `id TEXT PK`, `take_id TEXT`, `relative_path TEXT`, `mime_type TEXT` (`audio/x-songpad-pcm\|audio/mp4\|audio/flac`), `sample_rate INTEGER`, `bit_depth INTEGER`, `byte_size INTEGER`, `peaks_path TEXT NULL`, + SyncColumns | FK `take_id → take(id) ON DELETE CASCADE`. Unique index on `take_id`; indexes on `updated_at`, `sync_state` |
| `midi_asset` | `id TEXT PK`, `take_id TEXT`, `relative_path TEXT`, `ppq INTEGER`, `byte_size INTEGER`, `event_count INTEGER DEFAULT 0`, + SyncColumns | FK `take_id → take(id) ON DELETE CASCADE`. Unique index on `take_id`; indexes on `updated_at`, `sync_state` |
| `lyrics_document` | `id TEXT PK`, `song_id TEXT NULL` (NULL = standalone lyrics), `name TEXT DEFAULT ''`, + SyncColumns | FK `song_id → song(id) ON DELETE CASCADE`. Unique index on `song_id`; indexes on `updated_at`, `sync_state` |
| `section` | `id TEXT PK`, `document_id TEXT`, `tag TEXT` (`INTRO\|VERSE\|PRE_CHORUS\|CHORUS\|POST_CHORUS\|BRIDGE\|OUTRO\|CUSTOM`), `custom_label TEXT NULL`, `number INTEGER NULL`, `body_text TEXT` (may be empty), `sort_order INTEGER`, + SyncColumns | FK `document_id → lyrics_document(id) ON DELETE CASCADE`. Indexes: `(document_id, sort_order)`, `updated_at`, `sync_state` |
| `note` | `id TEXT PK`, `song_id TEXT`, `body_text TEXT`, `voice_take_id TEXT NULL`, `media_uri TEXT NULL`, `section_ref_id TEXT NULL`, `take_ref_id TEXT NULL`, + SyncColumns | FK `song_id → song(id) ON DELETE CASCADE`; FK `voice_take_id → take(id) ON DELETE SET NULL`. Indexes: `song_id`, `voice_take_id`, `updated_at`, `sync_state` |
| `nudge` | `id TEXT PK`, `target_song_id TEXT NULL`, `target_take_id TEXT NULL`, `kind TEXT` (`EMPTY_SECTION\|UNASSIGNED_TAKE\|STALE_INVESTED_SONG\|USER_REMINDER`), `title TEXT`, `body TEXT`, `is_read INTEGER DEFAULT 0`, + SyncColumns | FK `target_song_id → song(id) ON DELETE SET NULL`. Indexes: `target_song_id`, `updated_at`, `sync_state` |

### 2.3 FTS5 Virtual Table (`search_index`)
Port `core/data/src/main/kotlin/com/songpad/core/data/db/fts/SearchIndexDdl.kt` verbatim:
- Virtual table: `CREATE VIRTUAL TABLE IF NOT EXISTS search_index USING fts5(search_title, search_content, entity_id UNINDEXED, song_id UNINDEXED, entity_type UNINDEXED, tokenize = "unicode61 remove_diacritics 2", prefix = '2 3 4')`.
- 12 triggers (`AFTER INSERT/UPDATE/DELETE` on `song`, `section`, `note`, `take`) skipping `deleted = 1` rows and computing human-readable section labels (`Pre-Chorus 2`, etc.) in SQL.
- Query: `snippet(search_index, -1, '<b>', '</b>', '…', 24)` + `bm25(search_index, 4.0, 1.0)` with optional `song_id` scope, `LIMIT 50`.

### 2.4 Core Domain Rules to Port 1:1
- **UUIDv7**: Time-ordered RFC 9562 UUIDv7 string IDs (`core/model/.../UuidV7.kt`).
- **SectionOrdering** (`Lyrics.kt`): Contiguous `sortOrder` normalization; auto-numbering only when a tag appears >1 time (`Chorus` → `Chorus 1`, `Chorus 2`; `CUSTOM` never numbered).
- **LyricsDraftStore**: Immediate local auto-save of in-flight section text edits (e.g., to UserDefaults/lightweight scratch file) flushed to DB on blur/pause so process kill never loses typed lyrics.
- **NoteValidation** (`Note.kt`): Valid iff `bodyText` is non-blank OR `voiceTakeId != nil` OR `mediaUri != nil`. `@mention` regex: `@([\p{L}\p{N}_-]+(?: \d+)?)` resolves tappable links to sections/takes.
- **ReminderCodec** (`Reminder.kt`): Encodes reminder metadata in `nudge.body` as `songpad_reminder_v1:{dueAtMillis}|{presetName}|{message}`. Presets: `LATER_TODAY` (+4h), `TOMORROW` (+24h), `IN_3_DAYS` (+72h).
- **SongStatusTransitions** (`Song.kt`): Reversible `ONGOING ↔ FINISHED` and `ONGOING ↔ ARCHIVED`. `SongFilter.ALL` excludes `ARCHIVED`.

---

## 3. State Management & Feature Audit

Map Android `ViewModel` + `StateFlow` to `@MainActor @Observable` classes in SwiftUI. Keep `CaptureStore` as a formal serial MVI state machine (`send(_ intent: CaptureIntent)`).

### 3.1 Capture (`:feature:capture`) — Formal MVI
- **11 States (`CaptureState`)**: `ready`, `recording(session, elapsedMs)`, `paused(session, elapsedMs, review, confirmDiscard)`, `reviewing(session, elapsedMs, review, confirmDiscard)`, `saving(session)`, `saved(take)`, `discarded`, `interrupted(session, reason, elapsedMs, confirmDiscard)`, `failed(error)`, `permissionDenied(permanent)`, `lowStorage(freeBytes)`.
- **Intents**: `selectType(VOICE|PIANO|VOICE_PIANO)`, `permissionResult`, `start`, `pause`, `resume`, `playReview`, `pauseReview`, `scrub(fraction)`, `save(takeName, newSongName?)`, `requestDiscard`, `confirmDiscard`, `cancelDiscard`, `reset`, `keyDown(note, velocity, eventTimeNanos)`, `keyUp(note, eventTimeNanos)`, `engineChanged`, `playbackChanged`.
- **Rules**:
  - **Never auto-resume** after an audio interruption (`INTERRUPTED` requires explicit user Resume / Save / Discard).
  - Preload piano samples asynchronously on screen entry (`loadAsync()`), not when Piano mode is tapped.
  - Review-before-save scrubs the in-flight `audio.pcm.tmp` via the single app-wide `PlaybackController`.
  - Cold-start recovery (`AudioRecoveryManager` + `RecoverTakeUseCase`): scan DB for `status = RECORDING` and disk for `.pcm.tmp` files ≥ 1,000 ms (`AudioFormat.MIN_RECOVERABLE_MS`); prompt user to recover or discard.

### 3.2 Library (`:feature:song/library`)
- **States (`LibraryState`)**: `loading`, `emptyLibrary`, `populated`, `filtered`.
- **Filters (`LibraryFilter`)**: `All`, `Favorites`, `Ongoing`, `Finished`, `Reminders`, `Archived`.
- **Sort (`LibrarySortOrder`)**: `Last updated`, `Date created`, `Title (A–Z)` (opened via `⇅` sheet).
- **Sections**: Unfiled takes (with multi-select batch delete mode & inline playback) + Unfiled standalone lyrics + Songs list (with reminder badge & `•••` options).
- **Sheets (`LibrarySheet`)**: Sort options, Unfiled take options (Play, Add to Song, New Song, Rename, Duplicate, Delete, Batch Delete), Standalone lyrics options (Edit, Add to Song, New Song, Rename, Delete), Song options (Rename, Favorite, Mark Finished/Ongoing, Archive/Unarchive, Set Reminder, Export, Delete), Import sheet.

### 3.3 Song Detail (`:feature:song/detail`)
- **States (`SongDetailState`)**: `loading`, `notFound`, `loaded(song, tab, activity, takes, lyrics, notes, nowPlaying, selectionMode, reminders)`.
- **4 Tabs**:
  1. **Home**: Recent `SongActivity` feed, quick actions (Record, Piano, Lyrics), song status/favorite/reminder badges.
  2. **Lyrics (`LyricsState`)**: `empty`, `editing(document, dirtySectionId)`, `autosaved`, `sectionInserting(atIndex)`. Supports section insert, reorder, retag, delete, inline editing with auto-scroll.
  3. **Takes (`TakeListState`)**: `empty`, `populated`, `playing`, `transcoding` (playable immediately from raw PCM — no spinner!), `unavailable`. Filter pills: `All`, `Voice`, `Piano`, `Voice + Piano`. Includes `RibbonPlayer` (waveform seekbar from `peaks.wave`) and **`PianoNotesInspector`** (piano-roll timeline from `performance.mid` / `events.log`). Multi-select batch delete, Move to Song, Duplicate, Export single take, Set take reminder.
  4. **Notes (`NotesState`)**: `empty`, `composing`, `mediaAttached`, `voiceRecording`, `saved`, `invalidEmpty`. Supports text, `@section`/`@take` tappable mentions, attached image (`notes/{noteId}/image.jpg`), and voice note takes.

### 3.4 Search (`:feature:search`)
- **States (`SearchState`)**: `idle`, `searching`, `noResults`, `results(SearchResults)`, `failed`.
- **Behavior**: 200 ms debounce; minimum 2 characters (matches FTS5 `prefix='2 3 4'`). Works globally (`songId == nil`) or scoped to a single song. 5 instant display filter tabs: `All`, `Songs`, `Lyrics`, `Notes`, `Takes`. Highlights `<b>…</b>` spans using `AttributedString`.

### 3.5 Export & Unified Import (`:feature:export` + `:app/importing`)
- **Export (`ExportState`)**: `selecting(request, summary)`, `preparing(progress, currentItem)`, `success(bundleName, byteSize, mimeType)`, `failure`, `cancelled`.
  - **Modes**: `EVERYTHING`, `AUDIO_TAKES`, `LYRICS_ONLY`, `MIDI_ONLY`.
  - **Bundle container**: `.songpad` (`application/vnd.songpad.project`) or `.zip`.
  - **Audio formats**: `STORED` (direct copy of `.m4a` or `.flac`), `WAV` (16-bit PCM), `MP3` (192 kbps via LAME).
  - **Honesty rule**: Never label WAV decoded from `.m4a` as lossless (`"Uncompressed — for DAWs (decoded from compressed source)"`).
- **Unified 2-Stage Import (`ImportFlowUiState`)**:
  - **Stage 1 (Stage & Validate)**: Copies incoming streams into `tmp/`, computes content hash for duplicate detection, detects `SONG_BUNDLE | AUDIO | MIDI | LYRICS`, extracts preview metadata (duration, take/section/note counts, lyrics snippet).
  - **Stage 2 (Preview & Commit)**: User chooses destination (`Unfiled`, `ExistingSong`, `NewSong(name)`), removes unwanted items, and commits.

### 3.6 Settings (`:app/settings`)
- **Sections**: Appearance (independent **Style**: `SongPad` / `MelodyStudio` and **Theme**: `System` / `Light` / `Dark`), Audio Quality (`Standard` M4A ~0.96 MB/min vs `Lossless` FLAC ~2.9 MB/min — applies to **new** recordings only), Permissions, Storage & Data (computed disk usage + take count), Reminders toggle + Reminders sheet, Backup & Export (unified import trigger), About & Open-Source Licenses (Caprasimo OFL, Figtree OFL, Piano CC0, LAME LGPL).

---

## 4. Navigation, Deep Links & System Integration

### 4.1 Route Table (`NavigationStack`)
Map Android Navigation 3 `NavKey` directly to a `Hashable, Codable` `AppRoute` enum:

| Android `NavKey` | iOS `AppRoute` | Presentation |
|---|---|---|
| `LibraryKey` | Root of `NavigationStack` | Owns floating dock (`SongPadBottomBar`) / landscape rail (`SongPadActionRail`), hidden when keyboard is visible or in multi-select mode |
| `RecordKey(songId?, initialType, autoStart, openLyrics)` | `.record(songId: UUID?, initialType: TakeType, autoStart: Bool, openLyrics: Bool)` | Pushed or `.fullScreenCover` (prevent accidental swipe-back while recording) |
| `SongDetailKey(songId, tab, targetId?)` | `.songDetail(songId: String, tab: SongDetailTab, targetId: String?)` | Pushed |
| `SearchKey(songId?)` | `.search(songId: String?)` | Pushed |
| `ExportKey(songId, takeId?)` | `.export(songId: String, takeId: String?)` | Pushed |
| `SettingsKey` | `.settings` | Pushed |
| `RemindersSheet` / `UnifiedImportPreviewSheet` / `QuickExportSheet` | `.sheet(item:)` on root view | Modal sheets |

### 4.2 Deep Links (`songpad://`)
Register URL scheme `songpad` in `Info.plist` and handle via `.onOpenURL` and `UNUserNotificationCenterDelegate`:
- `songpad://song/{id}` → `.songDetail(songId: id, tab: .home, targetId: nil)` (fallback: Library if deleted)
- `songpad://take/{id}` → `.songDetail(songId: take.songId, tab: .takes, targetId: id)` (fallback: Library)
- `songpad://library` → pop to root

### 4.3 File Associations & Share Sheet Integration
- **Exported UTType (`UTExportedTypeDeclarations`)**: `com.songpad.project` with extension `.songpad`, MIME `application/vnd.songpad.project`, conforming to `public.zip-archive`.
- **Document Types (`CFBundleDocumentTypes`)**: `.songpad`, `.zip`, audio (`public.audio`: m4a, mp3, wav, flac, aac, ogg), MIDI (`public.midi-audio`), plain text (`public.plain-text`).
- **Share Extension (`SongPadShareExtension`)**: Required for parity with Android `ACTION_SEND` / `ACTION_SEND_MULTIPLE`. Stages shared audio/MIDI/project files or plain text lyrics into an **App Group** shared container (`group.com.songpad.app/staged_imports/`) and opens the main app via `songpad://import` to display `UnifiedImportPreviewSheet`.

---

## 5. Platform-Specific API Mapping (Android → iOS)

| Subsystem | Android Implementation | Native iOS Equivalent | Critical Invariants |
|---|---|---|---|
| **Audio Capture** | Oboe C++ (`CaptureEngine`) + `URGENT_AUDIO` thread + lock-free ring buffer | `AVAudioEngine` inputNode tap (or Core Audio `AURemoteIO`) → C++ `RingBuffer` → dedicated `Thread` (`.userInteractive` / real-time audio priority) | **48 kHz · 16-bit · mono linear PCM**. Never allocate, lock, or do disk I/O in the audio callback. Never write on Swift cooperative pool. `fsync()` `audio.pcm.tmp` every ~1.0s; atomic rename to `audio.pcm` on stop. |
| **Piano Sampler** | C++ `PianoEngine` (32 voices, 26 `.pcm` regions) + Oboe output | **Reuse `piano_engine.h/.cpp` + `sampler_tap.h`** inside an `AVAudioSourceNode` render block on `AVAudioEngine` | Zero allocations/locks in render callback. For `VOICE_PIANO`, mix `sampler_tap` into the capture writer stream so vocal + piano render into one take. |
| **Clock Sync (Voice + Piano)** | `System.nanoTime()` anchored to audio frame counter | `mach_continuous_time()` / `AVAudioTime.hostTime` anchored to `framesWritten` | Keep MIDI events aligned within **< 10 ms** over a 5-minute take. Ticks derived from `frameIndex / 50` (480 PPQ @ 120 BPM @ 48 kHz). |
| **Playback** | Single app-wide Media3 `ExoPlayer` + `RawPcmDataSource` | Single app-wide `AVAudioEngine` + `AVAudioPlayerNode` (for `.pcm`/`.pcm.tmp` scrubbing & committed files) or `AVPlayer` for `.m4a`/`.flac` + `AVAudioPlayerNode` for raw PCM | Must seamlessly play and scrub headerless `.pcm.tmp` during review-before-save and `.pcm` while transcoding. |
| **Background Recording & Interruptions** | `CaptureForegroundService` (`microphone` FGS) + `AudioFocusGuard` | `UIBackgroundModes = ["audio"]` + `AVAudioSession` (`.playAndRecord`, options: `.defaultToSpeaker`, `.allowBluetoothHFP`, `.allowBluetoothA2DP`). Observe `AVAudioSession.interruptionNotification` & `routeChangeNotification` | Map interruptions/headphone-unplug/BT-disconnect to `CaptureState.interrupted`. **Never auto-resume**. |
| **Transcoding** | `MediaCodec` + `MediaMuxer` in `TranscodeWorker` | `AudioToolbox` `ExtAudioFile` (or `AVAssetWriter`): AAC-LC 128 kbps → `.m4a`, native `kAudioFormatFLAC` → `.flac`. Run immediately via `UIApplication.beginBackgroundTask` + `BGProcessingTask` fallback | Native iOS supports FLAC encoding/decoding out of the box (iOS 11+). Update DB `take.status = READY` and delete `.pcm` only after verifying output file. |
| **Export Encoders** | `MediaCodec` (WAV), vendored `libmp3lame` (MP3), `ZipOutputStream` | `ExtAudioFile` (WAV), **reuse vendored `libmp3lame`** C library (192 kbps MP3), `ZIPFoundation` (`.songpad` / `.zip`), `ShareLink` / `.fileExporter` | Keep `song.json` (`schemaVersion: 1`) byte-compatible with `SongBundleManifest.kt` for Android ↔ iOS project transfer. |
| **Reminders** | `WorkManager` one-time `ReminderWorker` (AlarmManager banned) | `UNUserNotificationCenter` with `UNTimeIntervalNotificationTrigger` + `userInfo` (`songId`, `takeId`, `reminderId`) | Local notifications fire offline without needing background execution. Cancel by identifier or target when marked read / deleted. |
| **Maintenance Workers** | Daily `PurgeWorker` (7d) + `OrphanCleanupWorker` (24h grace) | `BGProcessingTaskRequest` (registered in `Info.plist` `BGTaskSchedulerPermittedIdentifiers`) + opportunistic launch check | Preserve all 4 `OrphanCleanupWorker` safety rules: (1) unreferenced in DB, (2) mtime > 24h, (3) no `.pcm.tmp` or `events.log`, (4) no active capture session (`CaptureSessionFlag`). |
| **Storage & Backup** | `Context.filesDir` + `backup_rules.xml` excluding audio/MIDI | `FileManager.default.urls(for: .applicationSupportDirectory)` (`SongPad/takes/`, `notes/`, `tmp/`). Set `isExcludedFromBackup = true` on `takes/` and `tmp/` | Relative paths only in DB (`TakePaths`). Storage probe via `volumeAvailableCapacityForImportantUsageKey` (refuse < 100 MB, stop < 20 MB). |
| **Permissions** | `RECORD_AUDIO`, `POST_NOTIFICATIONS` | `AVAudioApplication.requestRecordPermission()` (`NSMicrophoneUsageDescription`), `UNUserNotificationCenter.requestAuthorization`, `PhotosPicker` (no photo permission needed) | Request mic permission on first Record tap; notifications on first save or reminder creation. |
| **Preferences** | Jetpack DataStore | `UserDefaults` (shared App Group suite if needed) | Keep exact `theme_variant` values (`SONGPAD_SYSTEM`, `MELODY_SYSTEM`, `SONGPAD_LIGHT`, `SONGPAD_DARK`, `MELODY_LIGHT`, `MELODY_DARK`). |

---

## 6. Binary File Formats (Android ↔ iOS Interoperability)

Preserve these exact formats so `.songpad` bundles and take directories remain 100% compatible across platforms:
1. **Raw PCM (`audio.pcm.tmp`, `audio.pcm`)**: Headerless 48 kHz, 16-bit signed little-endian, mono (96 bytes/ms).
2. **Waveform Peaks (`peaks.wave`)**: 4-byte ASCII magic `"SPKS"`, `uint16` big-endian `peaksPerSecond` (100), followed by `float32` big-endian peak values in `0.0...1.0`. Live UI amplitude = `max(peak, 1.8 * rms) / 32768.0` at 10 Hz.
3. **In-Flight MIDI Log (`events.log`)**: Fixed 12-byte big-endian records: `frameIndex: Int64` · `note: UInt8` · `velocity: UInt8` · `isNoteOn: UInt8 (0|1)` · `pad: UInt8 (0)`.
4. **Standard MIDI File (`performance.mid`)**: SMF Type 0, 1 track, **480 PPQ**, tempo meta `500,000 µs/quarter` (120 BPM), ticks = `frameIndex / 50`.
5. **Project Bundle (`.songpad` / `.zip`)**: Contains `song.json` (`SongBundleManifest`, `schemaVersion = 1`), `lyrics.txt`, `notes.txt`, `audio/`, and `midi/` folders.

---

## 7. Design System & Theming (`:core:ui`)

Two personalities (**SongPad** warm studio paper/wood, **MelodyStudio** violet/cyan synth) × Light/Dark = **4 themes**, controlled by independent **Style** and **Theme** (`System | Light | Dark`) settings:

| Token | SongPad Light | SongPad Dark | MelodyStudio Light | MelodyStudio Dark |
|---|---|---|---|---|
| `bg` | `#F5EAD8` | `#1B1815` | `#E9E0FA` | `#0D0718` |
| `surface` | `#EBDDC5` | `#38322B` | `#FDFAFF` | `#2A1D47` |
| `text` | `#201E1D` | `#F4EBDD` | `#1C1233` | `#F3EBFF` |
| `accent` | `#C67139` | `#E08A4C` | `#7B2FF7` | `#B46BFF` |
| `accent2` | `#7A8A5E` | `#2B3122` | `#00B3C8` | `#2EE6F5` |
| `record` | `#C67139` | `#E08A4C` | `#FF3355` | `#FF5A7A` |
| `divider` | `#201E1D` (16%) | `#F4EBDD` (16%) | `#4A2A8A` (20%) | `#C9A6FF` (22%) |

- **Shared status colors**: `success = #3E8E5A`, `warning = #D69A2B`, `destructive = #D64545`.
- **Fonts**: Register `caprasimo_regular.ttf` (Display/Headline) and `figtree_variable.ttf` (Title/Body/Label) in `Info.plist` (`UIAppFonts`) and scale with SwiftUI Dynamic Type (`Font.custom(_:size:relativeTo:)`).
- **Theme injection**: Expose `SemanticColors` via a SwiftUI `@Entry` environment value (never store closures in `@Environment`).

---

## 8. Phased iOS Porting Plan

1. **Phase 1 — Foundation & Persistence (`SongPadModel`, `SongPadData`, `SongPadUI`)**
   - Scaffold Xcode project + local SPM packages; add `GRDB.swift` and `ZIPFoundation`.
   - Port all domain models, UUIDv7, `SectionOrdering`, `NoteValidation`, `ReminderCodec`, `TakePaths`.
   - Implement GRDB schema v2 + FTS5 `search_index` + 12 triggers + all repositories + unit tests matching Android JVM tests.
   - Port `SongPadTheme` (4 palettes, `SemanticColors`, Caprasimo/Figtree fonts, shared components).
2. **Phase 2 — Audio, Piano & MIDI Core (`SongPadAudio`, `SongPadMIDI`)**
   - Wrap C++ `piano_engine.h/.cpp`, `ring_buffer.h`, `sampler_tap.h`, and `libmp3lame` in `CSongPadAudio`; bundle the 26 `.pcm` piano samples + `manifest.json`.
   - Implement `AVAudioEngine` capture pipeline (48 kHz mono PCM, `audio.pcm.tmp` + 1s `fsync`, `PeakReducer`, `AudioSession` interruption handling).
   - Implement `AVAudioSourceNode` piano playback + Voice+Piano tap + frame-clock sync.
   - Port `EventsLog` & `SmfWriter` with byte-exact tests; implement single app-wide `PlaybackController` (committed + raw `.pcm`/`.pcm.tmp`) and `ExtAudioFile` M4A/FLAC transcoder.
3. **Phase 3 — Capture & Cold-Start Recovery (`FeatureCapture`)**
   - Build `CaptureStore` (full 11-state MVI machine), `RecordScreen`, custom multi-touch `PianoKeyboard`, live waveform Canvas, review-before-save scrubber, and `AudioRecoveryManager` prompt.
4. **Phase 4 — Library, Song Detail & Search (`FeatureSong`, `FeatureSearch`)**
   - Build `LibraryScreen` (filters, sort sheet, unfiled takes/lyrics, multi-select, floating `SongPadBottomBar` / landscape `SongPadActionRail`).
   - Build `SongDetailScreen` (Home, Lyrics with autosave drafts & section ordering, Takes with `RibbonPlayer` & `PianoNotesInspector`, Notes with `@mention` links, image & voice attachments).
   - Build `SearchScreen` (global & in-song FTS5 search with 200ms debounce, category filters, highlighted snippets).
5. **Phase 5 — Reminders, Export/Import, Settings & Parity QA (`FeatureNudges`, `FeatureExport`, `SongPadApp`)**
   - Wire `UNUserNotificationCenter` reminders + `songpad://` deep links + `RemindersSheet`.
   - Build `ExportScreen` (`.songpad`/`.zip`, WAV/MP3/M4A/FLAC/MIDI/TXT) and 2-stage `UnifiedImportPreviewSheet` + `SongPadShareExtension` + UTType associations.
   - Build `SettingsScreen`, `BGProcessingTask` purge/orphan cleanup, and run end-to-end Android ↔ iOS `.songpad` round-trip verification.
