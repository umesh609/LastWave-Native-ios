import Foundation
import Observation
import SwiftData
import SwiftUI


public enum AppTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home
    case search
    case library
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .library: return "Library"
        case .settings: return "Settings"
        }
    }

    public var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "square.stack.fill"
        case .settings: return "gearshape.fill"
        }
    }
}


public struct ArtistNavigationRequest: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let browseId: String?
    public let artworkUrl: String?

    public init(id: String? = nil, name: String, browseId: String? = nil, artworkUrl: String? = nil) {
        let trimmedBrowseId = browseId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBrowseId = (trimmedBrowseId?.isEmpty == false) ? trimmedBrowseId : nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackName = trimmedName.isEmpty ? "Artist" : trimmedName
        if let id, !id.isEmpty {
            self.id = id
        } else if let resolvedBrowseId {
            self.id = resolvedBrowseId
        } else {
            self.id = "artist:\(fallbackName.lowercased())"
        }
        self.name = fallbackName
        self.browseId = resolvedBrowseId
        self.artworkUrl = artworkUrl
    }
}


@MainActor
@Observable
public final class LastWaveAppModel {
    public let playback: PlaybackController
    public let cache: OfflineCacheStore?
    public let addonService: AddonRegistry
    public let lyricsService: LRCLIBService
    public let innerTube: InnerTubeService
    public let spotify: SpotifyAuthService
    public let ytMusic: YouTubeMusicSyncService
    public let appleMusic: AppleMusicImporter
    public let lastFM: LastFMScrobbler
    public let discord: DiscordPresenceService
    public let jam: JamSessionService
    public let downloadManager: DownloadManager

    private static let recentSearchesKey = "search.recent.v1"

    private var modelContainer: ModelContainer?
    private var toastTask: Task<Void, Never>?
    private var toastToken = 0
    private var searchGeneration = 0
    @ObservationIgnored private var sessionSaveTask: Task<Void, Never>?
    @ObservationIgnored private var sessionSaveGeneration = 0


    public var selectedTab: AppTab = .home
    public var isNowPlayingPresented = false
    public var toast: String?
    public var isBootstrapped = false
    public var artworkMeshColors: [Color] = []


    public var quickPicks: [BrowseSection] = []
    public var moodRadios: [BrowseSection] = []
    public var isHomeLoading = false
    public var homeError: String?
    public var hasLoadedHome = false


    public var searchQuery = ""
    public var searchResults: [PlayableTrack] = []
    public var artistResults: [ArtistSummary] = []
    public var presentedArtistRequest: ArtistNavigationRequest?
    public var isSearching = false
    public var searchError: String?
    public var hasSearched = false
    public var recentSearches: [String] = []


    public var favorites: [PlayableTrack] = []
    public var downloads: [PlayableTrack] = []
    public var history: [PlayableTrack] = []
    public var syncedPlaylists: [SyncedPlaylist] = []
    public var isLoadingLibrary = false
    public var libraryError: String?


    public var spotifyClientId = ""
    public var spotifyTokenInput = ""
    public var ytCookieInput = ""
    public var ytAuthUserInput = "0"
    public var lastFmApiKey = ""
    public var lastFmApiSecret = ""
    public var lastFmUsernameInput = ""
    public var lastFmPasswordInput = ""
    public var discordTokenInput = ""


    public var jamDisplayName = "Listener"
    public var jamJoinCode = ""
    public var jamError: String?
    public var isJamBusy = false


    public var addonURLInput = ""
    public var addonError: String?
    public var addonNotice: String?
    public var isAddonBusy = false


    public init(cache: OfflineCacheStore? = nil, container: ModelContainer? = nil, playback: PlaybackController? = nil) {
        self.cache = cache
        self.modelContainer = container
        self.addonService = .shared
        self.lyricsService = .shared
        self.innerTube = .shared
        self.spotify = .shared
        self.ytMusic = .shared
        self.appleMusic = AppleMusicImporter()
        self.lastFM = .shared
        self.discord = .shared
        self.jam = .shared
        self.downloadManager = .shared
        if let playback {
            self.playback = playback
        } else {
            self.playback = PlaybackController(cacheStore: cache)
        }
        self.playback.onSessionChanged = { [weak self] in
            self?.persistSessionSnapshot()
        }
        hydrateFormDefaults()
    }

    public static func makeDefault() -> LastWaveAppModel {
        var container: ModelContainer?
        var cache: OfflineCacheStore?
        do {
            let made = try OfflineCacheStore.makeContainer()
            container = made
            cache = OfflineCacheStore(modelContainer: made)
        } catch {
            container = nil
            cache = nil
        }
        return LastWaveAppModel(cache: cache, container: container)
    }

    private func hydrateFormDefaults() {
        let defaults = AppGroupSync.shared.defaults
        spotifyClientId = defaults.string(forKey: "spotify.client_id") ?? ""
        lastFmApiKey = defaults.string(forKey: "lastfm.api_key") ?? ""
        lastFmApiSecret = defaults.string(forKey: "lastfm.api_secret") ?? ""
        if let savedName = defaults.string(forKey: "jam.display_name"), !savedName.isEmpty {
            jamDisplayName = savedName
        }
        recentSearches = defaults.stringArray(forKey: Self.recentSearchesKey) ?? []
    }


    public func bootstrap() async {
        guard !isBootstrapped else { return }
        isBootstrapped = true
        await restoreSession()
        await reloadAddons()
        registerJamHandlers()
        await PlaybackIntentBridge.shared.flushPendingCommandIfNeeded()
        if playback.hapticsEngine.state.config.enabled {
            playback.hapticsEngine.setHighRefreshEnabled(true)
        }
    }

    public func handleSceneBecameActive() async {
        await PlaybackIntentBridge.shared.flushPendingCommandIfNeeded()
    }

    private func restoreSession() async {
        await restoreAccounts()
        guard let cache else { return }
        guard playback.state.currentTrack == nil else { return }
        guard let snapshot = try? await cache.loadSession(), !snapshot.queue.isEmpty else { return }
        let index = max(0, min(snapshot.currentIndex, snapshot.queue.count - 1))
        var order = Array(snapshot.queue.indices)
        if snapshot.shuffleEnabled {
            order.removeAll { $0 == index }
            order.shuffle()
            order.insert(index, at: 0)
        }
        playback.state.queue = QueueState(
            items: snapshot.queue,
            currentIndex: index,
            shuffleOrder: order,
            shuffleEnabled: snapshot.shuffleEnabled,
            repeatMode: snapshot.repeatMode,
            sourceLabel: snapshot.sourceLabel,
            isEndlessRadio: false
        )
        let track = snapshot.queue[index]
        playback.state.currentTrack = track
        playback.state.positionMs = snapshot.positionMs
        playback.state.durationMs = track.durationMs ?? 0
        playback.state.isFavorite = (try? await cache.isFavorite(trackId: track.id)) ?? false
        let controller = playback
        Task { @MainActor in
            await controller.prepareCanvasForCurrentTrackIfNeeded()
        }
    }

    private func restoreAccounts() async {
        if playback.authState.youtubeAccount == nil {
            playback.authState.youtubeAccount = await ytMusic.restoreSavedAccount()
        }
        if playback.authState.lastFmUsername == nil,
           await KeychainStore.shared.string(forKey: CredentialKeys.lastFmSessionKey) != nil,
           let savedUser = await KeychainStore.shared.string(forKey: CredentialKeys.lastFmUsername),
           !savedUser.isEmpty {
            playback.authState.lastFmUsername = savedUser
        }
        if playback.authState.spotifyAccount == nil, await spotify.hasSavedSession() {
            playback.authState.spotifyAccount = AuthAccount(
                provider: .spotify,
                userId: "spotify",
                displayName: "Spotify"
            )
            let spotifyService = spotify
            Task { @MainActor [weak self] in
                guard let refreshed = await spotifyService.restoreSavedAccount() else { return }
                guard let self, self.playback.authState.spotifyAccount != nil else { return }
                self.playback.authState.spotifyAccount = refreshed
            }
        }
    }

    public func persistSessionSnapshot() {
        guard let cache else { return }
        sessionSaveGeneration += 1
        let generation = sessionSaveGeneration
        let previous = sessionSaveTask
        let queue = playback.state.queue

        if queue.items.isEmpty {
            sessionSaveTask = Task { [weak self] in
                _ = await previous?.value
                guard let self, generation == self.sessionSaveGeneration else { return }
                try? await cache.clearSession()
            }
            return
        }

        let snapshot = PersistedSessionSnapshot(
            queue: queue.items,
            currentIndex: max(0, queue.currentIndex),
            positionMs: playback.state.positionMs,
            shuffleEnabled: queue.shuffleEnabled,
            repeatMode: queue.repeatMode,
            sourceLabel: queue.sourceLabel
        )
        sessionSaveTask = Task { [weak self] in
            _ = await previous?.value
            guard let self, generation == self.sessionSaveGeneration else { return }
            try? await cache.saveSession(snapshot)
        }
    }


    public func showToast(_ message: String) {
        toastToken += 1
        let token = toastToken
        toast = message
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.6))
            guard !Task.isCancelled, let self, self.toastToken == token else { return }
            withAnimation(.easeOut(duration: 0.25)) { self.toast = nil }
        }
    }

    public func dismissToast() {
        toastTask?.cancel()
        toast = nil
    }


    public func play(track: PlayableTrack, in list: [PlayableTrack]? = nil, source: String = "LastWave") async {
        let tracks = (list?.isEmpty == false) ? (list ?? [track]) : [track]
        let index = tracks.firstIndex(where: { $0.id == track.id }) ?? 0
        await playback.play(tracks: tracks, startIndex: index, sourceLabel: source)
        await afterTrackStart()
    }

    public func play(tracks: [PlayableTrack], startIndex: Int, source: String = "LastWave", startAtMs: Int64 = 0) async {
        guard !tracks.isEmpty else { return }
        let safeIndex = max(0, min(startIndex, tracks.count - 1))
        await playback.play(tracks: tracks, startIndex: safeIndex, sourceLabel: source, startAtMs: max(0, startAtMs))
        await afterTrackStart()
    }

    public func playSection(_ section: BrowseSection, startIndex: Int = 0) async {
        guard !section.items.isEmpty else { return }
        let safeIndex = max(0, min(startIndex, section.items.count - 1))
        await playback.play(tracks: section.items, startIndex: safeIndex, sourceLabel: section.title)
        await afterTrackStart()
    }

    public func playPlaylist(_ playlist: SyncedPlaylist, startIndex: Int = 0) async {
        guard !playlist.tracks.isEmpty else { return }
        let safeIndex = max(0, min(startIndex, playlist.tracks.count - 1))
        await playback.play(tracks: playlist.tracks, startIndex: safeIndex, sourceLabel: playlist.title)
        await afterTrackStart()
    }

    public func playFavorites(startIndex: Int = 0) async {
        guard !favorites.isEmpty else { return }
        let safeIndex = max(0, min(startIndex, favorites.count - 1))
        await playback.play(tracks: favorites, startIndex: safeIndex, sourceLabel: "Favorites")
        await afterTrackStart()
    }

    private func afterTrackStart() async {
        if let error = playback.state.errorMessage, !error.isEmpty {
            showToast(error)
        }
        persistSessionSnapshot()
    }

    public func syncHapticsWithPlayback(isPlaying: Bool) {
        if isPlaying {
            playback.hapticsEngine.start()
        } else {
            playback.hapticsEngine.stop()
        }
    }

    public func toggleMusicHaptics() async {
        await PlaybackIntentBridge.shared.dispatch(.toggleMusicHaptics)
    }

    public func toggleFavorite(for track: PlayableTrack) async {
        guard let cache else {
            if playback.state.currentTrack?.id == track.id {
                await playback.toggleFavoriteCurrent()
            }
            return
        }
        let current = (try? await cache.isFavorite(trackId: track.id)) ?? false
        try? await cache.upsertTrack(track, isFavorite: !current)
        if playback.state.currentTrack?.id == track.id {
            playback.state.isFavorite = !current
        }
        showToast(current ? "Removed from Favorites" : "Added to Favorites")
        await refreshLibrary()
    }

    public func isFavorite(trackId: String) -> Bool {
        favorites.contains(where: { $0.id == trackId })
    }


    public func loadHome(force: Bool = false) async {
        if isHomeLoading { return }
        if hasLoadedHome && !force && (!quickPicks.isEmpty || !moodRadios.isEmpty) { return }
        isHomeLoading = true
        homeError = nil

        async let picksTask = innerTube.fetchQuickPicks()
        async let moodsTask = innerTube.fetchMoodRadios()

        var failure: Error?
        do {
            quickPicks = try await picksTask
        } catch {
            if !Self.isCancellation(error) { failure = error }
        }
        do {
            moodRadios = try await moodsTask
        } catch {
            if !Self.isCancellation(error), failure == nil { failure = error }
        }

        if quickPicks.isEmpty && moodRadios.isEmpty {
            if let failure {
                homeError = Self.friendlyNetworkMessage(for: failure)
            } else {
                homeError = "YouTube Music didn’t return any picks right now. Try refreshing or search for a song."
            }
        } else {
            hasLoadedHome = true
            homeError = nil
        }
        isHomeLoading = false
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if case LastWaveError.cancelled = error { return true }
        if (error as? URLError)?.code == .cancelled { return true }
        return false
    }

    private static func friendlyNetworkMessage(for error: Error) -> String {
        if case LastWaveError.httpError(let code, _) = error {
            return "YouTube Music returned an error (HTTP \(code)). Try again in a moment."
        }
        if case LastWaveError.unauthorized = error {
            return "Your saved YouTube Music sign-in expired. Refreshing or signing in again may help."
        }
        if case LastWaveError.networkFailure(let detail) = error {
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Check your internet connection and try again." : trimmed
        }
        return error.localizedDescription
    }


    public func submitSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            clearSearchState()
            return
        }
        searchQuery = query
        await runSearch(query)
    }

    public func search(suggestion: String) async {
        let query = suggestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchQuery = query
        await runSearch(query)
    }

    public func searchQueryChanged(_ newValue: String) {
        searchQuery = newValue
        if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clearSearchState(resetQuery: false)
        }
    }

    private var pendingArtistAfterDismiss: ArtistNavigationRequest?

    public func openArtist(name: String, browseId: String? = nil, artworkUrl: String? = nil) {
        let trimmedBrowseId = browseId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty || (trimmedBrowseId?.isEmpty == false) else { return }
        let request = ArtistNavigationRequest(
            name: trimmedName,
            browseId: trimmedBrowseId,
            artworkUrl: artworkUrl
        )
        if isNowPlayingPresented {
            pendingArtistAfterDismiss = request
            isNowPlayingPresented = false
        } else {
            presentedArtistRequest = request
        }
    }

    public func flushPendingArtistRequest() {
        guard let pending = pendingArtistAfterDismiss else { return }
        pendingArtistAfterDismiss = nil
        presentedArtistRequest = pending
    }

    public func openArtist(for track: PlayableTrack) {
        openArtist(
            name: track.artist,
            browseId: track.artistBrowseId,
            artworkUrl: track.artworkUrl
        )
    }

    public func clearSearchState(resetQuery: Bool = true) {
        searchGeneration += 1
        isSearching = false
        searchResults = []
        artistResults = []
        searchError = nil
        hasSearched = false
        if resetQuery { searchQuery = "" }
    }

    private func runSearch(_ query: String) async {
        searchGeneration += 1
        let generation = searchGeneration
        isSearching = true
        searchError = nil
        hasSearched = true
        recordRecentSearch(query)
        async let tracksTask = innerTube.search(query: query)
        async let artistsTask: [ArtistSummary] = (try? await innerTube.searchArtists(query: query)) ?? []
        do {
            let results = try await tracksTask
            let artists = await artistsTask
            guard generation == searchGeneration else { return }
            searchResults = results
            artistResults = artists
            searchError = nil
            isSearching = false
        } catch {
            _ = await artistsTask
            guard generation == searchGeneration else { return }
            if Task.isCancelled || Self.isCancellation(error) {
                isSearching = false
                return
            }
            searchResults = []
            artistResults = []
            searchError = Self.friendlyNetworkMessage(for: error)
            isSearching = false
        }
    }


    public func recordRecentSearch(_ raw: String) {
        let query = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        recentSearches.removeAll { $0.caseInsensitiveCompare(query) == .orderedSame }
        recentSearches.insert(query, at: 0)
        if recentSearches.count > 8 {
            recentSearches = Array(recentSearches.prefix(8))
        }
        AppGroupSync.shared.defaults.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    public func removeRecentSearch(_ query: String) {
        recentSearches.removeAll { $0 == query }
        AppGroupSync.shared.defaults.set(recentSearches, forKey: Self.recentSearchesKey)
    }

    public func clearRecentSearches() {
        recentSearches = []
        AppGroupSync.shared.defaults.removeObject(forKey: Self.recentSearchesKey)
    }


    public func refreshLibrary() async {
        isLoadingLibrary = true
        libraryError = nil
        if let cache {
            let favs = (try? await cache.fetchFavorites()) ?? []
            let dls = (try? await cache.fetchDownloads()) ?? []
            let hist = (try? await cache.fetchHistory(limit: 80)) ?? []
            let savedPlaylists = (try? await cache.fetchPlaylists()) ?? []
            favorites = favs
            downloads = dls
            history = hist
            mergeSyncedPlaylists(savedPlaylists)
        }
        isLoadingLibrary = false
    }

    private func mergeSyncedPlaylists(_ incoming: [SyncedPlaylist]) {
        for playlist in incoming {
            if let idx = syncedPlaylists.firstIndex(where: { $0.id == playlist.id }) {
                syncedPlaylists[idx] = playlist
            } else {
                syncedPlaylists.append(playlist)
            }
        }
    }

    public func removeSyncedPlaylist(id: String) async {
        guard let index = syncedPlaylists.firstIndex(where: { $0.id == id }) else { return }
        let removed = syncedPlaylists.remove(at: index)
        if let cache {
            try? await cache.deletePlaylist(id: id)
        }
        showToast("Removed “\(removed.title)”")
    }

    public func importPlaylistFiles(from urls: [URL]) async {
        guard !urls.isEmpty else { return }
        var importedCount = 0
        var firstError: String?
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let playlist = try PlaylistFileImporter.importPlaylist(from: url)
                guard !playlist.tracks.isEmpty else {
                    if firstError == nil {
                        firstError = "No tracks found in \(url.lastPathComponent)."
                    }
                    continue
                }
                if let cache {
                    try? await cache.savePlaylist(playlist)
                }
                mergeSyncedPlaylists([playlist])
                importedCount += 1
            } catch {
                if firstError == nil { firstError = error.localizedDescription }
            }
        }
        if importedCount > 0 {
            showToast(importedCount == 1 ? "Playlist imported" : "Imported \(importedCount) playlists")
        } else if let firstError {
            showToast("Import failed: \(firstError)")
        }
    }


    public func exportBackupData() -> Data? {
        try? BackupService.exportJSON(
            audioEffects: playback.audioEngine.effects,
            musicHaptics: playback.hapticsEngine.state.config,
            deviceLayout: DevicePreferencesStore.shared.profile,
            addons: playback.addonsState.addons,
            favorites: favorites,
            playlists: syncedPlaylists
        )
    }

    public func restoreBackup(from data: Data) async -> String? {
        do {
            let payload = try BackupService.decodeBackup(from: data)
            playback.audioEngine.effects = payload.audioEffects
            playback.hapticsEngine.updateConfig(payload.musicHaptics)
            DevicePreferencesStore.shared.applyRestoredProfile(payload.deviceLayout)
            if !payload.addons.isEmpty {
                await addonService.importAddons(payload.addons)
                await reloadAddons()
            }
            if let cache {
                for track in payload.favorites {
                    try? await cache.upsertTrack(track, isFavorite: true)
                }
                for playlist in payload.playlists {
                    try? await cache.savePlaylist(playlist)
                }
            }
            mergeSyncedPlaylists(payload.playlists)
            await refreshLibrary()
            showToast("Backup restored · \(payload.favorites.count) favorites · \(payload.playlists.count) playlists")
            return nil
        } catch {
            return error.localizedDescription
        }
    }


    public func clearHistory() async {
        if let cache {
            try? await cache.clearHistory()
        }
        history = []
        showToast("Listening history cleared")
    }

    public func removeFromHistory(_ track: PlayableTrack) async {
        if let cache {
            try? await cache.removeHistoryEntry(trackId: track.id)
        }
        history.removeAll { $0.id == track.id }
    }

    public func downloadTrack(_ track: PlayableTrack) {
        guard let cache else {
            showToast("Offline storage is unavailable")
            return
        }
        let trackId = track.id
        if downloads.contains(where: { $0.id == trackId }) {
            showToast("“\(track.title)” is already downloaded")
            return
        }
        if let status = downloadManager.statusByTrackId[trackId] {
            switch status {
            case .queued, .downloading, .tagging:
                showToast("Already downloading “\(track.title)”")
                return
            case .completed:
                showToast("“\(track.title)” is already downloaded")
                return
            case .failed:
                break
            }
        }
        downloadManager.enqueue(track: track, preferredQuality: playback.preferredQuality, cacheStore: cache)
        showToast("Downloading “\(track.title)”…")
        Task { @MainActor [weak self] in
            guard let self else { return }
            for _ in 0..<900 {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
                guard let status = self.downloadManager.statusByTrackId[trackId] else { return }
                switch status {
                case .queued, .downloading, .tagging:
                    continue
                case .completed:
                    await self.refreshLibrary()
                    self.showToast("Downloaded “\(track.title)”")
                    return
                case .failed(let message):
                    self.showToast("Download failed: \(message)")
                    return
                }
            }
        }
    }

    public func removeDownload(_ track: PlayableTrack) async {
        if let cache {
            try? await cache.removeLocalDownload(trackId: track.id)
        }
        downloadManager.clearStatus(trackId: track.id)
        await refreshLibrary()
        showToast("Removed download “\(track.title)”")
    }

    public func downloadStorageBytes() async -> Int64 {
        guard let cache else { return 0 }
        return await cache.downloadStorageBytes()
    }

    public func clearArtworkCache() {
        ArtworkImageCache.shared.clear()
        showToast("Artwork cache cleared")
    }


    public func connectSpotifyWithWebLogin() async {
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let account = try await spotify.signInWithWebLogin()
            playback.authState.spotifyAccount = account
            showToast("Connected Spotify as \(account.displayName)")
            await syncSpotifyContent()
        } catch LastWaveError.cancelled {
            playback.authState.lastSyncError = nil
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func connectSpotifyWithPKCE() async {
        let id = spotifyClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        if !id.isEmpty { await spotify.setClientId(id) }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let account = try await spotify.signInWithPKCE()
            playback.authState.spotifyAccount = account
            showToast("Connected Spotify as \(account.displayName)")
            await syncSpotifyContent()
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func importSpotifyToken() async {
        let raw = spotifyTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else {
            playback.authState.lastSyncError = "Paste a Spotify Bearer token or sp_dc cookie first."
            return
        }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let account = try await spotify.importBearerOrSpDcCookie(raw)
            playback.authState.spotifyAccount = account
            spotifyTokenInput = ""
            showToast("Spotify session imported")
            await syncSpotifyContent()
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func syncSpotifyContent() async {
        guard playback.authState.spotifyAccount != nil else { return }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        var liked: [PlayableTrack]?
        var playlists: [SyncedPlaylist]?
        var firstError: Error?
        do {
            liked = try await spotify.fetchLikedSongs()
        } catch {
            firstError = firstError ?? error
        }
        do {
            playlists = try await spotify.fetchPlaylists()
        } catch {
            firstError = firstError ?? error
        }
        guard liked != nil || playlists != nil else {
            playback.authState.lastSyncError = firstError?.localizedDescription ?? "Spotify library sync failed."
            playback.authState.isSyncing = false
            return
        }

        if let cache {
            if let liked, !liked.isEmpty {
                try? await cache.upsertTracks(liked, isFavorite: true)
            }
            if let playlists {
                for playlist in playlists {
                    try? await cache.savePlaylist(playlist)
                }
            }
        }
        if let liked, !liked.isEmpty {
            let likedPlaylist = SyncedPlaylist(
                id: "spotify:liked",
                provider: .spotify,
                title: "Spotify Liked Songs",
                description: "Synced from your Spotify library",
                artworkUrl: liked.first?.artworkUrl.flatMap(URL.init(string:)),
                trackCount: liked.count,
                tracks: liked
            )
            mergeSyncedPlaylists([likedPlaylist])
            if let cache { try? await cache.savePlaylist(likedPlaylist) }
        }
        if let playlists {
            mergeSyncedPlaylists(playlists)
        }
        await refreshLibrary()
        let likedCount = liked?.count ?? 0
        let playlistCount = playlists?.count ?? 0
        let playlistTrackTotal = playlists?.reduce(0) { $0 + $1.tracks.count } ?? 0
        if let firstError {
            playback.authState.lastSyncError = firstError.localizedDescription
            showToast("Partial sync: \(likedCount) liked, \(playlistTrackTotal) in \(playlistCount) playlists")
        } else {
            showToast("Synced \(likedCount) liked, \(playlistTrackTotal) in \(playlistCount) playlists")
        }
        playback.authState.isSyncing = false
    }

    public func disconnectSpotify() async {
        await spotify.signOut()
        playback.authState.spotifyAccount = nil
        let removedIds = syncedPlaylists
            .filter { $0.provider == .spotify && !$0.id.hasPrefix("file:") }
            .map(\.id)
        syncedPlaylists.removeAll { removedIds.contains($0.id) }
        if let cache, !removedIds.isEmpty {
            try? await cache.deletePlaylists(ids: removedIds)
        }
        showToast("Spotify disconnected")
    }


    public func connectYouTubeMusicWithWebLogin() async {
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let authUser = ytAuthUserInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let account = try await ytMusic.signInWithWebView(authUser: authUser.isEmpty ? "0" : authUser)
            playback.authState.youtubeAccount = account
            ytCookieInput = ""
            showToast("Connected YouTube Music as \(account.displayName)")
            await syncYouTubeMusic()
        } catch LastWaveError.cancelled {
            playback.authState.isSyncing = false
            return
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func connectYouTubeMusic() async {
        let cookie = ytCookieInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cookie.isEmpty else {
            playback.authState.lastSyncError = "Paste your YouTube Music cookie header first."
            return
        }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        var storedAccount: AuthAccount?
        do {
            let authUser = ytAuthUserInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let account = try await ytMusic.storeSessionCookie(cookie, authUser: authUser.isEmpty ? "0" : authUser)
            storedAccount = account
            let result = try await ytMusic.syncLibraryAndHistory()
            playback.authState.youtubeAccount = account
            ytCookieInput = ""
            await applyYouTubeSyncResult(result)
            showToast("YouTube Music connected & synced")
        } catch let error as LastWaveError {
            if case .unauthorized = error {
                await ytMusic.signOut()
                playback.authState.youtubeAccount = nil
            } else if let storedAccount {
                playback.authState.youtubeAccount = storedAccount
                ytCookieInput = ""
            }
            playback.authState.lastSyncError = error.localizedDescription
        } catch {
            if let storedAccount {
                playback.authState.youtubeAccount = storedAccount
                ytCookieInput = ""
            }
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func syncYouTubeMusic() async {
        guard playback.authState.youtubeAccount != nil else { return }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let result = try await ytMusic.syncLibraryAndHistory()
            await applyYouTubeSyncResult(result)
            let plTracks = result.playlists.reduce(0) { $0 + $1.tracks.count }
            showToast("Synced \(result.liked.count) liked, \(plTracks) in \(result.playlists.count) playlists")
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    private func applyYouTubeSyncResult(
        _ result: (liked: [PlayableTrack], playlists: [SyncedPlaylist], history: [PlayableTrack])
    ) async {
        if let cache {
            if !result.liked.isEmpty {
                try? await cache.upsertTracks(result.liked, isFavorite: true)
            }
            for playlist in result.playlists {
                try? await cache.savePlaylist(playlist)
            }
        }
        mergeSyncedPlaylists(result.playlists)
        await refreshLibrary()
    }

    public func disconnectYouTubeMusic() async {
        await ytMusic.signOut()
        playback.authState.youtubeAccount = nil
        playback.authState.lastSyncError = nil
        ytCookieInput = ""
        let removedIds = syncedPlaylists.filter { $0.provider == .youtubeMusic }.map(\.id)
        syncedPlaylists.removeAll { $0.provider == .youtubeMusic }
        if let cache, !removedIds.isEmpty {
            try? await cache.deletePlaylists(ids: removedIds)
        }
        showToast("YouTube Music disconnected")
    }


    public func importAppleMusic() async {
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let granted = await appleMusic.requestAuthorization()
            guard granted else {
                throw LastWaveError.unauthorized("Apple Music access was not granted.")
            }
            let playlists = try await appleMusic.fetchUserPlaylists()
            if let cache {
                for playlist in playlists {
                    try? await cache.savePlaylist(playlist)
                }
            }
            mergeSyncedPlaylists(playlists)
            showToast("Imported \(playlists.count) Apple Music playlist(s)")
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }


    public func connectLastFM() async {
        let key = lastFmApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = lastFmApiSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty || !secret.isEmpty {
            await lastFM.configure(apiKey: key, apiSecret: secret)
        }
        let user = lastFmUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty, !lastFmPasswordInput.isEmpty else {
            playback.authState.lastSyncError = "Enter your Last.fm username and password."
            return
        }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            let resolved = try await lastFM.authenticate(username: user, password: lastFmPasswordInput)
            playback.authState.lastFmUsername = resolved
            lastFmPasswordInput = ""
            showToast("Scrobbling as \(resolved)")
        } catch {
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func disconnectLastFM() async {
        playback.authState.lastFmUsername = nil
        await KeychainStore.shared.removeValue(forKey: CredentialKeys.lastFmSessionKey)
        await KeychainStore.shared.removeValue(forKey: CredentialKeys.lastFmUsername)
        showToast("Last.fm disconnected")
    }


    public func connectDiscord() async {
        let token = discordTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            playback.authState.lastSyncError = "Paste your Discord bot token first."
            return
        }
        playback.authState.isSyncing = true
        playback.authState.lastSyncError = nil
        do {
            try await discord.connect(token: token)
            playback.authState.discordEnabled = true
            playback.authState.isDiscordConnected = true
            discordTokenInput = ""
            await discord.updatePresence(
                track: playback.state.currentTrack,
                isPlaying: playback.state.isPlaying,
                positionMs: playback.state.positionMs
            )
            showToast("Discord Rich Presence connected")
        } catch {
            playback.authState.isDiscordConnected = false
            playback.authState.lastSyncError = error.localizedDescription
        }
        playback.authState.isSyncing = false
    }

    public func disconnectDiscord() async {
        await discord.disconnect()
        playback.authState.discordEnabled = false
        playback.authState.isDiscordConnected = false
        showToast("Discord disconnected")
    }


    private func registerJamHandlers() {
        let jam = self.jam
        Task {
            await jam.setHandlers(
                onParticipants: { [weak self] participants in
                    Task { @MainActor [weak self] in
                        self?.playback.authState.jamParticipants = participants
                    }
                },
                onRemotePlayback: { [weak self] track, positionMs, isPlaying in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        if let track, track.title != self.playback.state.currentTrack?.title {
                            self.playback.state.queue.items = [track]
                            self.playback.state.queue.currentIndex = 0
                            self.playback.state.currentTrack = track
                        }
                        self.playback.state.positionMs = positionMs
                        self.playback.state.isPlaying = isPlaying
                    }
                }
            )
        }
    }

    public func createJamRoom() async {
        let name = jamDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            jamError = "Enter a display name first."
            return
        }
        jamError = nil
        isJamBusy = true
        do {
            let code = try await jam.createRoom(displayName: name)
            AppGroupSync.shared.defaults.set(name, forKey: "jam.display_name")
            let resolved = await jam.currentRoomCode() ?? code
            playback.authState.jamRoomCode = resolved
            playback.authState.jamParticipants = await jam.currentParticipants()
            playback.state.isJamActive = true
            showToast("Jam room \(resolved) created")
        } catch {
            jamError = error.localizedDescription
        }
        isJamBusy = false
    }

    public func joinJamRoom() async {
        let name = jamDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let code = jamJoinCode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            jamError = "Enter a display name first."
            return
        }
        guard !code.isEmpty else {
            jamError = "Enter a Jam room code or invite link."
            return
        }
        jamError = nil
        isJamBusy = true
        do {
            try await jam.joinRoom(code: code, displayName: name)
            AppGroupSync.shared.defaults.set(name, forKey: "jam.display_name")
            let resolved = await jam.currentRoomCode() ?? code.uppercased()
            playback.authState.jamRoomCode = resolved
            playback.authState.jamParticipants = await jam.currentParticipants()
            playback.state.isJamActive = true
            jamJoinCode = ""
            showToast("Joined Jam room \(resolved)")
        } catch {
            jamError = error.localizedDescription
        }
        isJamBusy = false
    }

    public func leaveJamRoom() async {
        await jam.leaveRoom()
        playback.authState.jamRoomCode = nil
        playback.authState.jamParticipants = []
        playback.state.isJamActive = false
        jamError = nil
        showToast("Left Listen Together")
    }


    public func translateLyrics(to languageCode: String?) async {
        guard let current = playback.lyricsState.current else {
            playback.lyricsState.translationLanguage = languageCode
            return
        }
        playback.lyricsState.translationLanguage = languageCode
        guard let languageCode, !languageCode.isEmpty else {
            let stripped = current.lines.map {
                LyricLine(
                    startMs: $0.startMs,
                    endMs: $0.endMs,
                    text: $0.text,
                    romanizedText: $0.romanizedText,
                    translatedText: nil,
                    syllables: $0.syllables
                )
            }
            if playback.lyricsState.current?.trackKey == current.trackKey {
                playback.lyricsState.current = LyricsResult(
                    trackKey: current.trackKey,
                    providerName: current.providerName,
                    syncType: current.syncType,
                    lines: stripped,
                    rawLrc: current.rawLrc,
                    languageCode: nil
                )
            }
            return
        }
        playback.lyricsState.isLoading = true
        let translated = await lyricsService.translate(current.lines, to: languageCode)
        if playback.lyricsState.current?.trackKey == current.trackKey {
            playback.lyricsState.current = LyricsResult(
                trackKey: current.trackKey,
                providerName: current.providerName,
                syncType: current.syncType,
                lines: translated,
                rawLrc: current.rawLrc,
                languageCode: languageCode
            )
        }
        playback.lyricsState.isLoading = false
    }


    public func reloadAddons() async {
        let list = await addonService.listAddons()
        playback.addonsState.addons = list
        for addon in list {
            let health = await addonService.checkHealth(id: addon.id)
            playback.addonsState.healthById[addon.id] = health
        }
    }

    public func installAddon() async {
        let raw = addonURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            addonError = "Enter a valid http(s) addon base URL."
            return
        }
        isAddonBusy = true
        addonError = nil
        addonNotice = nil
        do {
            let addon = try await addonService.installAddon(from: url)
            addonURLInput = ""
            addonNotice = "Installed \(addon.name) v\(addon.version)"
            let list = await addonService.listAddons()
            playback.addonsState.addons = list
            let health = await addonService.checkHealth(id: addon.id)
            playback.addonsState.healthById[addon.id] = health
            showToast("Addon installed")
        } catch {
            addonError = error.localizedDescription
        }
        isAddonBusy = false
    }

    public func toggleAddon(_ addon: InstalledAddon, enabled: Bool) async {
        await addonService.setAddonEnabled(id: addon.id, enabled: enabled)
        if let idx = playback.addonsState.addons.firstIndex(where: { $0.id == addon.id }) {
            playback.addonsState.addons[idx].isEnabled = enabled
        }
    }

    public func removeAddon(id: String) async {
        await addonService.removeAddon(id: id)
        playback.addonsState.addons.removeAll { $0.id == id }
        playback.addonsState.healthById[id] = nil
    }

    public func checkAddonHealth(id: String) async {
        let health = await addonService.checkHealth(id: id)
        playback.addonsState.healthById[id] = health
    }


    public func updateEffects(_ mutate: (inout AudioEffectsSettings) -> Void) {
        var effects = playback.audioEngine.effects
        mutate(&effects)
        playback.audioEngine.effects = effects
    }

    public func setPreferredQuality(_ tier: AudioQualityTier) {
        playback.preferredQuality = tier
    }

    public func clearCanvasCache() async {
        await playback.clearCanvasCacheAndReload()
        showToast("Canvas cache cleared")
    }

    public func toggleCanvas() {
        playback.toggleCanvas()
    }

    public func setCanvasEnabled(_ enabled: Bool) {
        playback.setCanvasEnabled(enabled)
    }

    public func refreshArtworkColors(for track: PlayableTrack?, fallback: [Color]) async {
        guard let track, let raw = track.artworkUrl, let url = URL(string: raw) else {
            artworkMeshColors = fallback
            return
        }
        guard let image = await ArtworkImageCache.shared.load(url), !Task.isCancelled else {
            if !Task.isCancelled { artworkMeshColors = fallback }
            return
        }
        artworkMeshColors = ArtworkColorExtractor.meshColors(from: image, fallback: fallback)
    }
}
