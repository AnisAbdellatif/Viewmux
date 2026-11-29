# Graph Report - Viewmux  (2026-11-29)

## Corpus Check
- 220 files · ~115,917 words
- Verdict: corpus is large enough that graph structure adds value.
- Unclassified: 33 file(s) not represented in the graph (top: (none) 10, .xcconfig 6, .plist 3)

## Summary
- 2360 nodes · 3480 edges · 132 communities (120 shown, 12 thin omitted)
- Extraction: 97% EXTRACTED · 2% INFERRED · 0% AMBIGUOUS · INFERRED: 87 edges (avg confidence: 0.84)
- Token cost: 193,425 input · 0 output

## Community Hubs (Navigation)
- FvpPlayer Core
- BetterChat Core Script
- Kick Chat Domain Models
- QuickJS Chat Engine
- Playback Controller State
- Chat Panel Views
- Desktop Build Config
- Auth & Comments Repos
- Kick.js Feed Relay
- Kick Home View
- Linux Runner & Plugins
- Kick Chat Repository
- JS Host Prelude
- Comments Section UI
- Chat Row Widgets
- Chat State & User Cards
- Preferences Model
- yt-dlp Service
- Pubspec Dependencies
- macOS Runner
- Playback Stats Model
- Chat User Card & Policy
- Provider Composition Root
- Chat Look Settings
- Kick Session Tests
- Chat Inline Badges
- Google OAuth Service
- Kick Home & Prefs Tests
- Tabs Controller
- Kick Feed Bridge
- Chat Reducer Tests
- Playback Bar
- Kick Follow Model
- Resolved Video Model
- Managed Browser Service
- Media Track Model
- Stats Panel
- Player Stage Overlays
- Stage & Kick Channel View
- Kick Chat Controller
- Search Field & Quick Open
- Video Grid
- Watch View Layout
- Win32 Window Impl
- Feed Video Model
- Preference Keys
- Panel & Stats Controllers
- Kick Chat Design Notes
- Player Design Notes
- Managed Browser Controller
- Windows Flutter Window
- Link Parsing
- Navigation Controller
- Chat Engine Tests
- Kick Chat Widget Tests
- Tab Strip
- Kick Channel View
- Kick Session Warning
- YouTube API & Auth
- Kick Chat Reducer
- Kick API Client
- Kick Session Service
- Account & Fullscreen
- Chat Assets Tests
- Playback Settings UI
- App Shell
- Low-Latency HLS Proxy
- Session Warning Tests
- Kick Auth Controller
- Video Repository
- Tab Routes
- Tab View & Home
- Provider Picker
- Settings Layout
- Settings & Browser Panel
- Comments Controller
- Tab View Routing
- Windows Entry & Utils
- Followed Channels
- Auth Session Model
- Chat Status Pills
- Media Ref Model
- Video Comment Model
- Link & Status Tests
- Search Repository
- Speed Menu
- Window Service
- Chat Memory Test
- Agent Rules & Architecture
- BetterChat Settings Script
- Video Surface
- Search View
- Video Title Bar
- Kick Follows Repository
- App Entry Point
- App Tab Model
- Win32Window Class
- Chat Pin Banner
- HLS Proxy & Feed Tests
- Secure Storage
- Chat Host Policy
- fjs Test Loader
- Win32 Message Handling
- Buffer & Cache Policy
- Quality Menu
- Video Loader
- Exception Types
- Preferences Controller
- Legacy Data Migration
- Audio Menu
- Site Resolution Design
- Kick Account Model
- Windows Plugin Registrant
- Analyzer Options
- Comments & Sign-in Design
- Liveness & libmdk Notes
- Live Ticker Design
- Chat Message Types
- Chat Segment Types
- Win32 Point
- Win32 Size
- Chat Socket Types
- Engine Test Hook
- Linux Uninstall Script
- Comments OAuth Notes
- BetterChat Sync Script
- Parallel Tabs Note

## God Nodes (most connected - your core abstractions)
1. `createChatSession()` - 57 edges
2. `preferencesProvider` - 22 edges
3. `FvpPlayer` - 22 edges
4. `Win32Window` - 21 edges
5. `playbackProvider` - 19 edges
6. `appendMessage()` - 15 edges
7. `emit()` - 14 edges
8. `FeedRelay` - 13 edges
9. `fullscreenProvider` - 12 edges
10. `dependencies` - 12 edges

## Surprising Connections (you probably didn't know these)
- `yt-dlp live_status is the only liveness source` --semantically_similar_to--> `MediaLink`  [INFERRED] [semantically similar]
  AGENTS.md → lib/domain/media_link.dart
- `PlayerStage (auto-hiding transport controls)` --references--> `WindowService`  [INFERRED]
  AGENTS.md → lib/data/services/window_service.dart
- `Seek pre-roll hold` --rationale_for--> `FvpPlayer`  [EXTRACTED]
  AGENTS.md → lib/playback/fvp_player.dart
- `Stats for nerds overlay (stats())` --calls--> `FvpPlayer`  [EXTRACTED]
  AGENTS.md → lib/playback/fvp_player.dart
- `Position ticker` --references--> `FvpPlayer`  [INFERRED]
  AGENTS.md → lib/playback/fvp_player.dart

## Import Cycles
- None detected.

## Hyperedges (group relationships)
- **Kick native chat pipeline** — agents_kickchatrepository, agents_chatengine, agents_kickfeedframes, agents_kicksdk, agents_reducechatops, agents_kickchatcontroller [EXTRACTED 1.00]
- **Live broadcast playback handling** — agents_youtube_live_policy, agents_kick_live_policy, agents_live_edge, agents_live_lag_jump, agents_no_live_prepare_position, agents_liveness_source [EXTRACTED 1.00]
- **Buffer and cache policy** — agents_cache_policy, agents_cache_window, agents_start_buffer, agents_seek_preroll_hold, agents_cached_ranges_track_shape [EXTRACTED 1.00]
- **Linux CMake build chain** — linux_cmakelists_project, linux_flutter_cmakelists_flutter_lib, linux_flutter_cmakelists_flutter_assemble, linux_runner_cmakelists_executable, linux_cmakelists_install_bundle [EXTRACTED 1.00]
- **Windows CMake build chain** — windows_cmakelists_project, windows_flutter_cmakelists_flutter_lib, windows_flutter_cmakelists_wrappers, windows_runner_cmakelists_executable, windows_cmakelists_install_in_place [EXTRACTED 1.00]
- **Kick chat native stack** — readme_kick, readme_betterchat, readme_kicksdk, readme_rustup_fjs [EXTRACTED 1.00]

## Communities (132 total, 12 thin omitted)

### Community 0 - "FvpPlayer Core"
Cohesion: 0.02
Nodes (79): _applyCachePolicy, _aspectRatio, _attach, _audio, _buffered, _bufferedRanges, _cacheRanges, _cacheWindow (+71 more)

### Community 1 - "BetterChat Core Script"
Cohesion: 0.07
Nodes (71): channelBadge(), channelBadgeKind(), collapseRepeatedEmotes(), createChatSession(), appendMessage(), appendRow(), batch(), cachedUserCard() (+63 more)

### Community 2 - "Kick Chat Domain Models"
Cohesion: 0.03
Nodes (66): background, badges, banned, bio, by, card, ChatConnection, ChatHistoryEntry (+58 more)

### Community 3 - "QuickJS Chat Engine"
Cohesion: 0.03
Nodes (56): betterChatScripts, callGlobal, _calls, callSession, ChatEngineLog, close, closeCode, closed (+48 more)

### Community 4 - "Playback Controller State"
Cohesion: 0.05
Nodes (44): fvpPlayerProvider, PlaybackPhase, aspectRatio, audio, audioTracks, buffered, build, cachedRanges (+36 more)

### Community 5 - "Chat Panel Views"
Cohesion: 0.06
Nodes (32): kickChatProvider, ChatUserTap, build, _chat, ChatMessageList, _ChatMessageListState, createState, dispose (+24 more)

### Community 6 - "Desktop Build Config"
Cohesion: 0.06
Nodes (32): APPLICATION_ID io.github.anisabdellatif.Viewmux, APPLY_STANDARD_SETTINGS (Linux, C++14, -Wall -Werror), BINARY_NAME viewmux (Linux), flutter/generated_plugins.cmake (Linux), Linux install bundle (lib/, data/, native_assets, AOT), Linux top-level CMake project, flutter_assemble target (tool_backend.sh), flutter INTERFACE lib (libflutter_linux_gtk.so + GTK/GLIB/GIO) (+24 more)

### Community 7 - "Auth & Comments Repos"
Cohesion: 0.06
Nodes (29): _api, authorize, AuthRepository, _generation, isConfigured, _oauth, profile, _refreshTokenKey (+21 more)

### Community 8 - "Kick.js Feed Relay"
Cohesion: 0.15
Nodes (10): buildPin(), FeedRelay, integer(), KickApi, KickApiError, normalizeEvent(), normalizeMessage(), parseBadges() (+2 more)

### Community 9 - "Kick Home View"
Cohesion: 0.06
Nodes (31): auth, _buildSuggestedChannels, channels, _controller, createState, description, dispose, _fallbackPreview (+23 more)

### Community 10 - "Linux Runner & Plugins"
Cohesion: 0.07
Nodes (14): fl_register_plugins(), main(), first_frame_cb(), my_application_activate(), my_application_class_init(), my_application_dispose(), my_application_init(), my_application_local_command_line() (+6 more)

### Community 11 - "Kick Chat Repository"
Cohesion: 0.06
Nodes (29): _assets, _Bundle, cachedUserCard, commit, config, _configOverrides, _connectFeed, defaults (+21 more)

### Community 12 - "JS Host Prelude"
Cohesion: 0.06
Nodes (31): bridge, call, clearTimeout, CORE_GLOBAL, describe, encode, events, fetch (+23 more)

### Community 13 - "Comments Section UI"
Cohesion: 0.08
Nodes (22): isSignedInProvider, commentsProvider, build, CommentsPanel, _CommentsPanelState, createState, initState, tabId (+14 more)

### Community 14 - "Chat Row Widgets"
Cohesion: 0.08
Nodes (27): ChatReply, ChatBadgeIcon, ChatEmote, ChatImage, _Mention, _Tappable, accent, build (+19 more)

### Community 15 - "Chat State & User Cards"
Cohesion: 0.07
Nodes (29): ChatChannel, KickUserCard, UserCardError, card, channel, channelInfo, copyWith, count (+21 more)

### Community 16 - "Preferences Model"
Cohesion: 0.07
Nodes (26): audioLanguage, audioLanguageLabel, cacheWindow, cacheWindowLabel, cookieFile, cookieFileSource, cookieSource, copyWith (+18 more)

### Community 17 - "yt-dlp Service"
Cohesion: 0.07
Nodes (26): _audioTracks, _cachedExecutable, _cardThumbnail, _cardThumbnailWidth, _codec, _configuredExecutable, cookieArguments, _deadline (+18 more)

### Community 18 - "Pubspec Dependencies"
Cohesion: 0.07
Nodes (27): dependencies, crypto, cupertino_icons, fjs, flutter, flutter_riverpod, flutter_secure_storage, flutter_svg (+19 more)

### Community 19 - "macOS Runner"
Cohesion: 0.09
Nodes (14): Cocoa, flutter_secure_storage_darwin, FlutterMacOS, Foundation, fvp, RegisterGeneratedPlugins(), AppDelegate, MainFlutterWindow (+6 more)

### Community 20 - "Playback Stats Model"
Cohesion: 0.07
Nodes (25): audio, audioChannels, audioSampleRate, buffered, CachedRange, cachedRanges, cachedTotal, cacheWindow (+17 more)

### Community 21 - "Chat User Card & Policy"
Cohesion: 0.08
Nodes (21): ChatHostPolicy, OpenUserCard, ChatLook, anchor, _avatar, build, card, ChatUserCardLayer (+13 more)

### Community 22 - "Provider Composition Root"
Cohesion: 0.08
Nodes (13): channelRepositoryProvider, client, cookieArgumentsProvider, googleOAuthProvider, kickApiClientProvider, kickApiProvider, lowLatencyHlsProxyProvider, player (+5 more)

### Community 23 - "Chat Look Settings"
Cohesion: 0.08
Nodes (22): ChatViewSettings, amber, background, badgeSize, base, card, ChatColors, count (+14 more)

### Community 24 - "Kick Session Tests"
Cohesion: 0.09
Nodes (18): KickSessionService, body, capturedAccept, capturedCookie, capturedUserAgent, client, close, FakeHttpClientRequest (+10 more)

### Community 25 - "Chat Inline Badges"
Cohesion: 0.08
Nodes (21): ChatBadge, badge, badgeSpans, build, child, fallback, height, look (+13 more)

### Community 26 - "Google OAuth Service"
Cohesion: 0.08
Nodes (23): _authEndpoint, _awaitCode, clientId, clientSecret, _closingPage, _config, _definedId, _definedSecret (+15 more)

### Community 27 - "Kick Home & Prefs Tests"
Cohesion: 0.11
Nodes (8): KickChannelStatus, main, build, buildApp, cache, main, full, main

### Community 28 - "Tabs Controller"
Cohesion: 0.09
Nodes (18): active, activeId, _append, build, close, hashCode, _nextId, open (+10 more)

### Community 29 - "Kick Feed Bridge"
Cohesion: 0.08
Nodes (22): channel, chat, chatFeed, chatroom, close, _closed, connectKicksdkFeed, _emit (+14 more)

### Community 30 - "Chat Reducer Tests"
Cohesion: 0.09
Nodes (21): ChatEmotePart, ChatMentionPart, ChatPart, ChatTextPart, apply, _dir, _expectSameRows, Json (+13 more)

### Community 31 - "Playback Bar"
Cohesion: 0.09
Nodes (19): _CachedRangesTrackShape, createState, duration, _format, _fraction, _HoverTime, _hoverX, label (+11 more)

### Community 32 - "Kick Follow Model"
Cohesion: 0.09
Nodes (22): avatarUrl, category, decodeList, encodeList, fromChannelJson, fromJson, hashCode, isLive (+14 more)

### Community 33 - "Resolved Video Model"
Cohesion: 0.09
Nodes (20): audioFor, audioTracks, avatarUrl, bio, channelId, defaultTrack, duration, hasAlternateAudio (+12 more)

### Community 34 - "Managed Browser Service"
Cohesion: 0.09
Nodes (19): canInstall, cookiesArgument, _download, _downloadHost, hasProfile, install, _installDirectory, isInstalled (+11 more)

### Community 35 - "Media Track Model"
Cohesion: 0.09
Nodes (20): bitrateKbps, bitrateLabel, codec, codecLabel, _deliveryMatters, _deliveryMattersKbps, detailLabel, formatId (+12 more)

### Community 36 - "Stats Panel"
Cohesion: 0.09
Nodes (18): PlaybackStats, _audioFormat, _bitrate, build, _cache, _cached, _clock, _codecs (+10 more)

### Community 37 - "Player Stage Overlays"
Cohesion: 0.10
Nodes (14): child, _ControlsScrim, createState, dispose, _fade, _idle, _idleTimeout, _leave (+6 more)

### Community 38 - "Stage & Kick Channel View"
Cohesion: 0.16
Nodes (19): controlsPinnedProvider, fullscreenProvider, playbackProvider, statsVisibleProvider, build, KickChannelView, _KickChannelViewState, build (+11 more)

### Community 39 - "Kick Chat Controller"
Cohesion: 0.10
Nodes (16): kickChatRepositoryProvider, BetterChatSession, build, _call, _cardRequest, _close, closeUserCard, _generation (+8 more)

### Community 40 - "Search Field & Quick Open"
Cohesion: 0.10
Nodes (18): _QuickOpenCard, _QuickOpenCardState, build, busy, _canSubmit, _controller, createState, dispose (+10 more)

### Community 41 - "Video Grid"
Cohesion: 0.10
Nodes (19): build, _captionHeight, child, color, detail, icon, lineHeight, ListMessage (+11 more)

### Community 42 - "Watch View Layout"
Cohesion: 0.12
Nodes (13): commentsPanelProvider, build, CommentsToggle, build, createState, dispose, _maxPanelFraction, _panelWidth (+5 more)

### Community 43 - "Win32 Window Impl"
Cohesion: 0.16
Nodes (6): EnableNonClientDpiScaling, Scale(), Win32Window::Win32Window(), WindowClassRegistrar, class_registered_, instance_

### Community 44 - "Feed Video Model"
Cohesion: 0.11
Nodes (16): channelId, channelTitle, duration, enrichedWith, FeedVideo, fromJson, id, isLive (+8 more)

### Community 45 - "Preference Keys"
Cohesion: 0.11
Nodes (18): all, audioLanguage, cacheSeconds, cookieFile, cookieSource, defaultVolume, isKickFollowed, kickFollows (+10 more)

### Community 46 - "Panel & Stats Controllers"
Cohesion: 0.12
Nodes (14): build, close, CommentsPanelVisibility, tabId, toggle, build, ControlsPin, pin (+6 more)

### Community 47 - "Kick Chat Design Notes"
Cohesion: 0.14
Nodes (15): BetterChat (vendored scripts), ChatEngine, ChatImage, BetterChat FeedRelay relay protocol, fjs (QuickJS via flutter_rust_bridge), App icons (Windows .ico, Linux icon theme), KickChatController / kickChatProvider, KickChatRepository (+7 more)

### Community 48 - "Player Design Notes"
Cohesion: 0.11
Nodes (7): _CachedRangesTrackShape, CachedRange record, fvp, PlaybackController, PlaybackState, FvpPlayer, Stats for nerds panel

### Community 49 - "Managed Browser Controller"
Cohesion: 0.13
Nodes (16): managedBrowserServiceProvider, BrowserSetupState, build, busy, canInstall, error, install, installed (+8 more)

### Community 50 - "Windows Flutter Window"
Cohesion: 0.12
Nodes (4): FlutterWindow, flutter_controller_, FlutterWindow::FlutterWindow(), project_

### Community 51 - "Link Parsing"
Cohesion: 0.11
Nodes (13): channelOf, _hosts, KickLink, parse, _reserved, _slug, _bareId, _hosts (+5 more)

### Community 52 - "Navigation Controller"
Cohesion: 0.12
Nodes (16): _arrive, back, build, canGoBack, canGoForward, current, forward, go (+8 more)

### Community 53 - "Chat Engine Tests"
Cohesion: 0.12
Nodes (15): KickFeedConnector, closes, collect, connect, connectFeed, core, deadline, engine (+7 more)

### Community 54 - "Kick Chat Widget Tests"
Cohesion: 0.12
Nodes (9): KickChatController, KickChatState, _app, apply, build, _FakeChat, _initial, main (+1 more)

### Community 55 - "Tab Strip"
Cohesion: 0.12
Nodes (15): _addButtonWidth, _ChipButton, icon, id, label, leading, _maxTabWidth, _minTabWidth (+7 more)

### Community 56 - "Kick Channel View"
Cohesion: 0.12
Nodes (12): channel, _chatOpen, createState, _expanded, _findChannel, _green, _line, _page (+4 more)

### Community 57 - "Kick Session Warning"
Cohesion: 0.15
Nodes (14): kickAuthProvider, build, _connectWithToken, createState, dispose, _errorMessage, _importFromBrowser, KickSessionWarningDialog (+6 more)

### Community 58 - "YouTube API & Auth"
Cohesion: 0.15
Nodes (12): authRepositoryProvider, _base, _connectTimeout, isAuthFailure, message, _responseTimeout, toString, YoutubeApiException (+4 more)

### Community 59 - "Kick Chat Reducer"
Cohesion: 0.12
Nodes (12): copyWith, heldBack, holdChat, _indexOf, _Json, list, mutableRows, next (+4 more)

### Community 60 - "Kick API Client"
Cohesion: 0.12
Nodes (14): _attributePattern, _attributes, channelStatus, _client, _get, _getJson, _getText, message (+6 more)

### Community 61 - "Kick Session Service"
Cohesion: 0.12
Nodes (13): clearSession, _client, extractSessionToken, fetchFollowedChannels, getStoredSession, managedBrowser, message, openKickSignIn (+5 more)

### Community 62 - "Account & Fullscreen"
Cohesion: 0.16
Nodes (9): windowServiceProvider, authConfiguredProvider, authProvider, build, exit, FullscreenController, toggle, AccountSection (+1 more)

### Community 63 - "Chat Assets Tests"
Cohesion: 0.13
Nodes (9): KickFeedTarget, connect, _DiskAssets, _FakeFeed, _fixtures, load, main, target (+1 more)

### Community 64 - "Playback Settings UI"
Cohesion: 0.14
Nodes (8): build, _controller, CookieFileField, _CookieFileFieldState, createState, dispose, build, PlaybackPreferencesSection

### Community 65 - "App Shell"
Cohesion: 0.17
Nodes (7): KickFollowButton, tabsProvider, AppShell, build, _AddTabButton, _TabChip, TabStrip

### Community 66 - "Low-Latency HLS Proxy"
Cohesion: 0.13
Nodes (13): _client, close, _fetch, LowLatencyHlsProxy, _random, rewritePrefetch, _serve, _server (+5 more)

### Community 67 - "Session Warning Tests"
Cohesion: 0.13
Nodes (12): buildApp, cache, clearSession, extractSessionToken, fakeService, fetchFollowedChannels, getStoredSession, main (+4 more)

### Community 68 - "Kick Auth Controller"
Cohesion: 0.20
Nodes (11): kickSessionServiceProvider, KickAccount, build, connectWithBrowser, connectWithToken, KickAuthController, signOut, syncFollows (+3 more)

### Community 69 - "Video Repository"
Cohesion: 0.14
Nodes (10): _cache, _cacheLifetime, _isStale, _kick, _lowLatency, _maxEntries, _prune, resolve (+2 more)

### Community 70 - "Tab Routes"
Cohesion: 0.19
Nodes (12): hashCode, HomeRoute, media, operator, ProviderHomeRoute, query, SearchRoute, site (+4 more)

### Community 71 - "Tab View & Home"
Cohesion: 0.21
Nodes (12): build, HomeView, _openChannel, canResolveProvider, videoLoaderProvider, navigationProvider, build, _PlayerTab (+4 more)

### Community 72 - "Provider Picker"
Cohesion: 0.14
Nodes (12): backgroundColor, badge, borderColor, build, focusColor, hoverColor, onTap, _ProviderCard (+4 more)

### Community 73 - "Settings Layout"
Cohesion: 0.14
Nodes (12): build, child, children, hint, label, monospace, SettingsField, SettingsRow (+4 more)

### Community 74 - "Settings & Browser Panel"
Cohesion: 0.18
Nodes (6): ytDlpServiceProvider, managedBrowserProvider, build, ManagedBrowserPanel, build, SettingsView

### Community 75 - "Comments Controller"
Cohesion: 0.17
Nodes (9): commentsRepositoryProvider, CommentPage, build, canRetry, CommentsController, load, _loadingMore, loadMore (+1 more)

### Community 76 - "Tab View Routing"
Cohesion: 0.15
Nodes (4): _Banner, icon, message, tabId

### Community 77 - "Windows Entry & Utils"
Cohesion: 0.19
Nodes (4): wWinMain(), CreateAndAttachConsole(), GetCommandLineArguments(), Utf8FromUtf16()

### Community 78 - "Followed Channels"
Cohesion: 0.22
Nodes (13): preferencesProvider, build, FollowedChannelsController, followedChannelsProvider, kickFollowsRepositoryProvider, refresh, videoRepositoryProvider, ResolvedVideo (+5 more)

### Community 79 - "Auth Session Model"
Cohesion: 0.15
Nodes (12): accessToken, AccountProfile, AuthSession, channelId, expiresAt, hashCode, isExpired, operator (+4 more)

### Community 80 - "Chat Status Pills"
Cohesion: 0.15
Nodes (12): ChatStatus, border, build, ChatHoldPill, ChatStatusPill, child, label, onPressed (+4 more)

### Community 81 - "Media Ref Model"
Cohesion: 0.15
Nodes (11): hashCode, id, kick, label, MediaRef, MediaSite, operator, pageUrl (+3 more)

### Community 82 - "Video Comment Model"
Cohesion: 0.15
Nodes (12): author, authorAvatarUrl, comments, hasMore, id, likeCount, likeLabel, nextPageToken (+4 more)

### Community 83 - "Link & Status Tests"
Cohesion: 0.18
Nodes (3): main, main, main

### Community 84 - "Search Repository"
Cohesion: 0.17
Nodes (9): SearchRepository / searchProvider, _cache, _maxResults, search, SearchRepository, _ytDlp, YtDlpService, yt-dlp (pinned, checked in under tool/) (+1 more)

### Community 85 - "Speed Menu"
Cohesion: 0.17
Nodes (8): build, current, label, onOpenChanged, onSelected, rates, SpeedMenu, FakeHttpClientResponse

### Community 86 - "Window Service"
Cohesion: 0.17
Nodes (9): dispose, _fullscreen, initialize, _initialized, isSupported, onWindowEnterFullScreen, onWindowLeaveFullScreen, setFullscreen (+1 more)

### Community 87 - "Chat Memory Test"
Cohesion: 0.17
Nodes (10): i, line, main, message, out, parse, rssKiB, stringify (+2 more)

### Community 88 - "Agent Rules & Architecture"
Cohesion: 0.18
Nodes (6): PlayerStage (auto-hiding transport controls), AGENTS.md (source of truth), CLAUDE.md agent guide, flutter analyze, WindowService, Fullscreen and player-scoped shortcuts

### Community 89 - "BetterChat Settings Script"
Cohesion: 0.24
Nodes (5): clampInt(), defaultsProblems(), oneOf(), sanitize(), useDefaults()

### Community 90 - "Video Surface"
Cohesion: 0.18
Nodes (8): aspectRatio, busy, icon, message, _Placeholder, tabId, tone, VideoSurface

### Community 91 - "Search View"
Cohesion: 0.22
Nodes (5): searchProvider, build, onOpenVideo, query, SearchView

### Community 92 - "Video Title Bar"
Cohesion: 0.20
Nodes (9): channelAvatarProvider, _Avatar, avatarUrl, build, channelHeader, channelId, channelName, radius (+1 more)

### Community 93 - "Kick Follows Repository"
Cohesion: 0.18
Nodes (8): cached, check, _concurrency, _fetch, _fetchStatus, KickFollowsRepository, KickStatusFetcher, _maxAge

### Community 95 - "App Entry Point"
Cohesion: 0.18
Nodes (6): build, initialize, main, preferences, ViewmuxApp, windowService

### Community 96 - "App Tab Model"
Cohesion: 0.18
Nodes (9): AppTab, hashCode, id, isPlayer, kind, operator, player, settings (+1 more)

### Community 97 - "Win32Window Class"
Cohesion: 0.24
Nodes (4): Win32Window, child_content_, quit_on_close_, window_handle_

### Community 98 - "Chat Pin Banner"
Cohesion: 0.20
Nodes (7): ChatPin, build, ChatPinBanner, collapsed, look, onCollapsed, pin

### Community 99 - "HLS Proxy & Feed Tests"
Cohesion: 0.20
Nodes (4): main, base, _ivsPlaylist, main

### Community 100 - "Secure Storage"
Cohesion: 0.20
Nodes (7): clear, contains, delete, read, SecureStorageService, _storage, write

### Community 101 - "Chat Host Policy"
Cohesion: 0.20
Nodes (8): allowingLoopback, _allowLoopback, _check, checkHttp, checkSocket, _isLoopback, message, toString

### Community 102 - "fjs Test Loader"
Cohesion: 0.20
Nodes (6): candidates, explicit, fjsUnavailable, _found, _libraryPath, loadFjs

### Community 104 - "Buffer & Cache Policy"
Cohesion: 0.28
Nodes (5): Preferences.cacheWindow, LegacyDataMigration, ManagedBrowserService (LibreWolf), Preferences.startBuffer, Preferences

### Community 105 - "Quality Menu"
Cohesion: 0.22
Nodes (7): VideoTrack, build, current, onOpenChanged, onSelected, QualityMenu, tracks

### Community 106 - "Video Loader"
Cohesion: 0.22
Nodes (5): build, cancel, _released, _request, tabId

### Community 107 - "Exception Types"
Cohesion: 0.22
Nodes (8): ChatProtocolMismatch, ChatEngineException, ChatHostDenied, AuthException, KickException, KickAuthException, BrowserSetupException, YtDlpException

### Community 108 - "Preferences Controller"
Cohesion: 0.22
Nodes (9): build, PreferencesController, setAudioLanguage, setKickFollows, setMaxHeight, sharedPreferencesProvider, toggleKickFollow, _writeOrRemove (+1 more)

### Community 109 - "Legacy Data Migration"
Cohesion: 0.22
Nodes (7): _adoptBrowserHome, _adoptWindowsPreferences, _legacyBrowserSentinel, _legacyCompany, LegacyDataMigration, _legacyName, run

### Community 110 - "Audio Menu"
Cohesion: 0.22
Nodes (8): AudioTrack, AudioMenu, build, current, onOpenChanged, onSelected, _short, tracks

### Community 111 - "Site Resolution Design"
Cohesion: 0.29
Nodes (8): Adding a site (Twitch), ChatHostPolicy, host_prelude.dart host bridge, LowLatencyHlsProxy, MediaRef / MediaSite, VideoRepository, KickApiClient, MediaLink

### Community 112 - "Kick Account Model"
Cohesion: 0.25
Nodes (6): avatarUrl, connectedAt, hashCode, operator, sessionToken, username

### Community 114 - "Analyzer Options"
Cohesion: 0.29
Nodes (6): analyzer, exclude, include, linter, rules, prefer_initializing_formals

### Community 115 - "Comments & Sign-in Design"
Cohesion: 0.33
Nodes (6): ChannelRepository, CommentsController, Google sign-in / OAuth, SecureStorageService, WatchView / CommentsPanel layout, YoutubeApiClient

### Community 116 - "Liveness & libmdk Notes"
Cohesion: 0.40
Nodes (3): libmdk (mdk.Player), mdk.setLogHandler / MDK_LOG, yt-dlp

### Community 117 - "Live Ticker Design"
Cohesion: 0.40
Nodes (3): Live edge / liveLag, Stats for nerds overlay (stats()), Position ticker

### Community 118 - "Chat Message Types"
Cohesion: 0.50
Nodes (4): ChatCard, ChatLine, ChatMessage, ChatRow

### Community 119 - "Chat Segment Types"
Cohesion: 0.50
Nodes (4): ChatCountSeg, ChatSeg, ChatTextSeg, ChatUserSeg

### Community 120 - "Win32 Point"
Cohesion: 0.50
Nodes (3): Point, x, y

### Community 121 - "Win32 Size"
Cohesion: 0.50
Nodes (3): Size, height, width

### Community 123 - "Chat Socket Types"
Cohesion: 0.67
Nodes (3): _FeedSocket, _IoSocket, _Socket

## Ambiguous Edges - Review These
- `reduceChatOps / KickChatState` → `ChatImage`  [AMBIGUOUS]
  AGENTS.md · relation: references

## Knowledge Gaps
- **1301 isolated node(s):** `PreferenceKeys`, `maxHeight`, `defaultVolume`, `audioLanguage`, `cookieSource` (+1296 more)
  These have ≤1 connection - possible missing edges or undocumented components. (Counts symbols only; 1543 node(s) total have ≤1 connection when file, concept and rationale nodes are included.)
- **12 thin communities (<3 nodes) omitted from report** — run `graphify query` to explore isolated nodes.

## Suggested Questions
_Questions this graph is uniquely positioned to answer:_

- **Why does `FvpPlayer` connect `Player Design Notes` to `FvpPlayer Core`, `Desktop Build Config`, `Buffer & Cache Policy`, `Site Resolution Design`, `Liveness & libmdk Notes`, `Live Ticker Design`, `Agent Rules & Architecture`?**
  _High betweenness centrality (0.074) - this node is a cross-community bridge._
- **Are the 22 inferred relationships involving `createChatSession()` (e.g. with `core.js` and `cachedUserCard()`) actually correct?**
  _`createChatSession()` has 22 INFERRED edges - model-reasoned connections that need verification._
- **What connects `PreferenceKeys`, `maxHeight`, `defaultVolume` to the rest of the system?**
  _1301 weakly-connected nodes found - possible documentation gaps or missing edges._
- **Should `FvpPlayer Core` be split into smaller, more focused modules?**
  _Cohesion score 0.022727272727272728 - nodes in this community are weakly interconnected._
- **Why does `fvp (libmdk)` connect `Desktop Build Config` to `Player Design Notes`?**
  _High betweenness centrality (0.032) - this node is a cross-community bridge._
- **Should `BetterChat Core Script` be split into smaller, more focused modules?**
  _Cohesion score 0.0684931506849315 - nodes in this community are weakly interconnected._

### Low-confidence Hints
_AMBIGUOUS edges — the extractor was unsure. Verify before acting on these._

- **What is the exact relationship between `reduceChatOps / KickChatState` and `ChatImage`?**
  _Edge tagged AMBIGUOUS (relation: references) - confidence is low._