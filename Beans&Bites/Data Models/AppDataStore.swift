//
//  AppDataStore.swift
//  Beans&Bites
//

import Foundation
import SwiftUI
import Combine

@MainActor
final class AppDataStore: ObservableObject {
    static let shared = AppDataStore()

    private let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    private let archiveURL: URL

    @Published var selectedTab: MainTab = .home
    @Published var activeBrewMethod: BrewMethod = .espresso
    @Published var feedFilter: FeedFilter = .trending

    @Published var featuredRitual: BrewRitual
    @Published var curatedRituals: [BrewRitual]
    @Published var discoverCategories: [DiscoverCategory]
    @Published var trendingRituals: [BrewRitual]
    @Published var editorialCards: [EditorialCard]
    @Published var pairingGuides: [CoffeePairingGuide]
    @Published var communityPosts: [CommunityPost]
    @Published var profile: ProfileData
    @Published var communityDraft: CommunityDraft = .empty

    // MARK: - INIT
    private init() {
        archiveURL = documentsDirectory
            .appendingPathComponent("app_state")
            .appendingPathExtension("json")

        if let savedState = Self.loadAppStateFromDisk(at: archiveURL) {
            self.selectedTab = savedState.selectedTab
            self.activeBrewMethod = savedState.activeBrewMethod
            self.feedFilter = savedState.feedFilter
            self.featuredRitual = savedState.featuredRitual
            self.curatedRituals = savedState.curatedRituals
            self.discoverCategories = savedState.discoverCategories
            self.trendingRituals = savedState.trendingRituals
            self.editorialCards = savedState.editorialCards
            self.pairingGuides = savedState.pairingGuides
            self.communityPosts = savedState.communityPosts.filter {
                $0.author.username != "@marcus_brews" && $0.author.username != "@eliza_daily"
            }
            self.profile = savedState.profile
            self.communityDraft = savedState.communityDraft
        } else {
            let seed = SeedData.make()
            self.featuredRitual = seed.featuredRitual
            self.curatedRituals = seed.curatedRituals
            self.discoverCategories = seed.discoverCategories
            self.trendingRituals = seed.trendingRituals
            self.editorialCards = seed.editorialCards
            self.pairingGuides = seed.pairingGuides
            self.communityPosts = seed.communityPosts
            self.profile = seed.profile
            let snapshot = AppStateSnapshot(
                selectedTab: selectedTab,
                activeBrewMethod: activeBrewMethod,
                feedFilter: feedFilter,
                featuredRitual: featuredRitual,
                curatedRituals: curatedRituals,
                discoverCategories: discoverCategories,
                trendingRituals: trendingRituals,
                editorialCards: editorialCards,
                pairingGuides: pairingGuides,
                communityPosts: communityPosts,
                profile: profile,
                communityDraft: communityDraft
            )
            Self.saveAppState(snapshot, at: archiveURL)
        }

        // Ensure bundled pairing JSON is always available in-app, even for older saved app_state files.
        let jsonGuides = Self.loadPairingGuidesFromCoffeeSample()
        if !jsonGuides.isEmpty {
            var merged: [UUID: CoffeePairingGuide] = pairingGuides.reduce(into: [:]) { acc, guide in
                acc[guide.id] = guide
            }
            jsonGuides.forEach { merged[$0.id] = $0 }

            let mergedList = merged.values.sorted { lhs, rhs in
                if lhs.bean.name == rhs.bean.name {
                    return lhs.method.rawValue < rhs.method.rawValue
                }
                return lhs.bean.name < rhs.bean.name
            }

            if mergedList.count != pairingGuides.count {
                pairingGuides = mergedList
                if let index = discoverCategories.firstIndex(where: { $0.title.lowercased() == "pairings" }) {
                    discoverCategories[index].subtitle = "\(pairingGuides.count) Guides"
                }
                saveAppState()
            }
        }

        // Auto-merge authentic recipes & specialized coffee pairings so they are always accessible
        let authenticRecipes = AuthenticRecipeCatalog.makeAllRecipes()
        var existingTitles = Set(curatedRituals.map(\.title) + trendingRituals.map(\.title) + [featuredRitual.title])
        var newCurated: [BrewRitual] = []
        for recipe in authenticRecipes {
            if !existingTitles.contains(recipe.title) {
                newCurated.append(recipe)
                existingTitles.insert(recipe.title)
            }
        }
        if !newCurated.isEmpty {
            // Prepend new authentic recipes to give them front-row prominence
            curatedRituals = newCurated + curatedRituals
            trendingRituals = Array(newCurated.prefix(6)) + trendingRituals
            saveAppState()
        }

        // Feature the Indian flagship recipe if featuredRitual is still an older generic recipe
        if featuredRitual.title.contains("V60") || featuredRitual.title.contains("Sunrise") {
            if let indianHero = authenticRecipes.first(where: { $0.title.contains("South Indian Filter") }) {
                featuredRitual = indianHero
                saveAppState()
            }
        }

        // Keep trending Indian market recipes prioritized at the front
        let indianHeroTitles = [
            "Traditional South Indian Filter Kaapi",
            "Desi Pheti Hui Coffee",
            "Coastal Tender Coconut Cold Brew",
            "Monsoon Malabar French Press",
            "Karupatti / Sukku Masala Kaapi",
            "Subko-Style Orange Tonic Espresso",
            "Vietnamese-Style Indian Iced Coffee",
            "Araku Valley Tribal Aeropress",
            "Shahi Kesar Elaichi Latte",
            "Bengaluru Filter Cold Coffee"
        ]
        var prioritizedTrending: [BrewRitual] = []
        for title in indianHeroTitles {
            if let match = (curatedRituals + trendingRituals + authenticRecipes).first(where: { $0.title == title }),
               !prioritizedTrending.contains(where: { $0.title == match.title }) {
                prioritizedTrending.append(match)
            }
        }
        if !prioritizedTrending.isEmpty {
            trendingRituals = prioritizedTrending
            saveAppState()
        }

        let authenticPairings = AuthenticRecipeCatalog.makeAllPairingGuides()
        var existingPairingKeys = Set(pairingGuides.map { "\($0.bean.name)|\($0.method.rawValue)" })
        var newPairings: [CoffeePairingGuide] = []
        for guide in authenticPairings {
            let key = "\(guide.bean.name)|\(guide.method.rawValue)"
            if !existingPairingKeys.contains(key) {
                newPairings.append(guide)
                existingPairingKeys.insert(key)
            }
        }
        if !newPairings.isEmpty {
            pairingGuides.append(contentsOf: newPairings)
            if let index = discoverCategories.firstIndex(where: { $0.title.lowercased() == "pairings" }) {
                discoverCategories[index].subtitle = "\(pairingGuides.count) Guides"
            }
            saveAppState()
        }

        syncCanonicalRecipeMedia(from: authenticRecipes)
        normalizeBrewHistoryIfNeeded()
    }

    // MARK: - Session Reset

    /// Resets all user-specific data to a clean slate for a new account.
    /// Catalog content (curated rituals, discover categories, editorial cards, pairing guides,
    /// trending rituals, featured ritual) is kept — only personal data is wiped.
    func resetForNewUser() {
        let oldUserID = profile.user.id

        let freshUser = AppUser(
            username: "@new_user",
            displayName: "Coffee Enthusiast",
            avatarName: "avatar_alex",
            level: 1,
            isFollowing: false
        )

        profile = ProfileData(
            user: freshUser,
            subtitle: "Beginner Brewer • LVL 1",
            stats: UserStats(ritualsCount: 0, savesCount: 0, winsCount: 0),
            achievements: [],
            brewHistory: [],
            savedRituals: []
        )

        communityDraft = .empty
        selectedTab = .home
        activeBrewMethod = .espresso
        feedFilter = .trending

        // Un-save all rituals in the catalog lists
        for index in curatedRituals.indices {
            curatedRituals[index].isSaved = false
        }
        for index in trendingRituals.indices {
            trendingRituals[index].isSaved = false
        }
        featuredRitual.isSaved = false

        // Remove any user-authored community posts (posts whose author matches the old profile)
        // Keep posts from other community members (seed / sample data)
        communityPosts = communityPosts.filter { $0.author.id != oldUserID }

        // Reset like status on any community posts that were liked by the previous user
        for index in communityPosts.indices {
            if communityPosts[index].isLikedByCurrentUser {
                communityPosts[index].isLikedByCurrentUser = false
                communityPosts[index].likesCount = max(0, communityPosts[index].likesCount - 1)
            }
        }

        saveAppState()
    }

    /// Synchronizes the active profile with an authenticated User (used on sign-in or session restore).
    func syncWithUser(_ user: User) {
        profile.user.id = user.id
        profile.user.username = user.username.hasPrefix("@") ? user.username : "@\(user.username)"
        profile.user.displayName = user.fullName
        profile.user.level = user.level
        if let avatar = user.profilePic, !avatar.isEmpty {
            profile.user.avatarName = avatar
        }
        if let bio = user.bio, !bio.isEmpty {
            profile.subtitle = bio
        }
        if let method = user.favoriteBrewMethod {
            activeBrewMethod = method
        }
        saveAppState()
        SupabaseSyncService.shared.upsertCurrentProfile(from: self, user: UserDataModel.shared.getCurrentUser())
    }

    // MARK: - Basic Updates
    func setSelectedTab(_ tab: MainTab) {
        selectedTab = tab
        saveAppState()
    }

    func setActiveBrewMethod(_ method: BrewMethod) {
        activeBrewMethod = method
        saveAppState()
    }

    func setFeedFilter(_ filter: FeedFilter) {
        feedFilter = filter
        saveAppState()
    }

    func updateCommunityDraft(_ draft: CommunityDraft) {
        communityDraft = draft
        saveAppState()
    }

    func updateProfileBasics(
        displayName: String,
        username: String,
        avatarName: String?
    ) {
        let cleanedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedUsername = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "@", with: "")
            .replacingOccurrences(of: " ", with: "_")

        guard !cleanedName.isEmpty, !cleanedUsername.isEmpty else { return }

        profile.user.displayName = cleanedName
        profile.user.username = "@\(cleanedUsername)"
        if let avatarName {
            profile.user.avatarName = avatarName
        }

        for index in communityPosts.indices where communityPosts[index].author.id == profile.user.id {
            communityPosts[index].author.displayName = profile.user.displayName
            communityPosts[index].author.username = profile.user.username
            communityPosts[index].author.avatarName = profile.user.avatarName
        }

        saveAppState()
        SupabaseSyncService.shared.upsertCurrentProfile(from: self, user: UserDataModel.shared.getCurrentUser())
    }

    func applySignupPersonalization(
        userID: UUID? = nil,
        username: String,
        displayName: String,
        avatarName: String?,
        preferredMethod: BrewMethod?,
        intent: String,
        flavors: [FlavorNote]
    ) {
        if let userID {
            profile.user.id = userID
        }

        let cleanedUsername = username
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "@", with: "")

        profile.user.username = "@\(cleanedUsername)"
        profile.user.displayName = displayName
        if let avatarName {
            profile.user.avatarName = avatarName
        }
        profile.subtitle = intent

        if let preferredMethod {
            activeBrewMethod = preferredMethod
            let match = uniqueRituals(curatedRituals + trendingRituals + [featuredRitual]).first {
                ($0.method == preferredMethod || (preferredMethod == .pourOver && $0.method == .v60))
                    && (flavors.isEmpty || !$0.bean.notes.filter { flavors.contains($0) }.isEmpty)
            }
            if let match {
                featuredRitual = match
            }
        }

        saveAppState()
    }

    // MARK: - Read Helpers
    func rituals(for method: BrewMethod) -> [BrewRitual] {
        curatedRituals.filter { $0.method == method } + trendingRituals.filter { $0.method == method }
    }

    func searchDiscover(query: String) -> [DiscoverSearchResult] {
        let term = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return [] }

        var results: [DiscoverSearchResult] = []

        results.append(contentsOf: trendingRituals
            .filter { $0.title.lowercased().contains(term) || $0.subtitle.lowercased().contains(term) }
            .map { .ritual($0) })

        results.append(contentsOf: pairingGuides
            .filter { $0.bean.name.lowercased().contains(term) || $0.whyItWorks.lowercased().contains(term) }
            .map { .pairing($0) })

        results.append(contentsOf: discoverCategories
            .filter { $0.title.lowercased().contains(term) || $0.keyword.lowercased().contains(term) }
            .map { .category($0) })

        return results
    }

    func toggleSave(ritualID: UUID) {
        updateRitual(in: &curatedRituals, ritualID: ritualID)
        updateRitual(in: &trendingRituals, ritualID: ritualID)

        if featuredRitual.id == ritualID {
            featuredRitual.isSaved.toggle()
        }

        for index in communityPosts.indices where communityPosts[index].ritual.id == ritualID {
            communityPosts[index].ritual.isSaved.toggle()
        }

        var allRituals = curatedRituals + trendingRituals + [featuredRitual] + communityPosts.map(\.ritual)
        allRituals = uniqueRituals(allRituals)
        profile.savedRituals = allRituals.filter(\.isSaved)
        profile.stats.savesCount = profile.savedRituals.count
        let isNowSaved = profile.savedRituals.contains { $0.id == ritualID }
        saveAppState()
        SupabaseSyncService.shared.syncSavedRitual(ritualID: ritualID, isSaved: isNowSaved)
    }

    func toggleLike(postID: UUID) {
        guard let index = communityPosts.firstIndex(where: { $0.id == postID }) else { return }
        communityPosts[index].toggleLike()
        let updatedLikes = communityPosts[index].likesCount
        saveAppState()
        SupabaseSyncService.shared.updatePostLikes(postID: postID, likesCount: updatedLikes)
    }

    @discardableResult
    func submitDraftPost(
        author: AppUser,
        customMetrics: BrewMetrics? = nil,
        customRoast: RoastLevel? = nil,
        customLevel: DifficultyLevel? = nil,
        customNotes: [FlavorNote]? = nil,
        customSteps: [BrewStep]? = nil
    ) -> CommunityPost? {
        guard communityDraft.canPreview else { return nil }
        guard let method = communityDraft.method else { return nil }

        let roast = customRoast ?? .medium
        let notes = (customNotes?.isEmpty == false) ? customNotes! : [.caramel]

        let bean = CoffeeBean(
            name: communityDraft.coffeeOriginOrBlend,
            origin: "Custom",
            variety: "Blend",
            process: "Washed",
            altitudeMeters: 1500,
            recommendedRoast: roast,
            notes: notes
        )

        let metrics = customMetrics ?? BrewMetrics(
            doseGrams: 18,
            waterMilliliters: 280,
            ratioText: "1:15",
            targetTimeSeconds: 180,
            temperatureCelsius: communityDraft.temperatureCelsius ?? 94,
            milkTemperatureCelsius: nil,
            grindSize: .mediumFine
        )

        let steps = (customSteps?.isEmpty == false) ? customSteps! : defaultSteps(for: method)

        let draftRitual = BrewRitual(
            title: "\(bean.name) Ritual",
            subtitle: communityDraft.caption,
            method: method,
            level: customLevel ?? .beginner,
            bean: bean,
            roast: roast,
            pairing: communityDraft.pairingName.isEmpty ? nil : PairingItem(name: communityDraft.pairingName, category: "Sweet Bite", accentFlavor: .cocoa),
            metrics: metrics,
            steps: steps,
            tags: communityDraft.includeMonthlyContest ? [.competition] : [.morningRitual],
            imageName: communityDraft.selectedImageName ?? "ritual_placeholder",
            isSaved: false,
            isFeatured: false
        )

        let newPost = CommunityPost(
            author: author,
            ritual: draftRitual,
            caption: communityDraft.caption,
            hashtags: hashTags(from: communityDraft.caption),
            createdAt: Date(),
            likesCount: 0,
            commentsCount: 0
        )

        communityPosts.insert(newPost, at: 0)
        communityDraft = .empty
        saveAppState()
        SupabaseSyncService.shared.pushCommunityPost(newPost)
        return newPost
    }

    /// Deletes a community post by ID.
    /// Also removes any user-picked recipe image saved in the Documents directory.
    func deletePost(id: UUID) {
        guard let post = communityPosts.first(where: { $0.id == id }) else { return }

        // Clean up a user-picked photo saved to Documents (UUID-named JPEGs).
        let imageName = post.ritual.imageName
        if imageName.hasPrefix("recipe_image_") {
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let url = docs.appendingPathComponent(imageName)
                try? FileManager.default.removeItem(at: url)
            }
        }

        communityPosts.removeAll { $0.id == id }
        saveAppState()
        SupabaseSyncService.shared.deleteCommunityPost(id: id)
    }

    func logBrew(for ritualID: UUID, rating: Int) {
        let allRituals = curatedRituals + trendingRituals + [featuredRitual] + communityPosts.map(\.ritual)
        guard let ritual = allRituals.first(where: { $0.id == ritualID }) else {
            return
        }

        let now = Date()
        let matchIndex = profile.brewHistory.firstIndex {
            if let existingRitualID = $0.ritualID {
                return existingRitualID == ritualID
            }
            return $0.ritualTitle == ritual.title && $0.method == ritual.method
        }

        if let index = matchIndex {
            var existing = profile.brewHistory.remove(at: index)
            existing.ritualID = ritualID
            existing.ritualTitle = ritual.title
            existing.method = ritual.method
            existing.roast = ritual.roast
            existing.brewTemperatureCelsius = ritual.metrics.temperatureCelsius
            existing.durationSeconds = ritual.metrics.targetTimeSeconds
            existing.brewedAt = now
            existing.rating = rating
            existing.thumbnailName = ritual.imageName
            profile.brewHistory.insert(existing, at: 0)
        } else {
            let log = BrewLog(
                ritualID: ritualID,
                ritualTitle: ritual.title,
                method: ritual.method,
                roast: ritual.roast,
                brewTemperatureCelsius: ritual.metrics.temperatureCelsius,
                durationSeconds: ritual.metrics.targetTimeSeconds,
                brewedAt: now,
                rating: rating,
                thumbnailName: ritual.imageName
            )
            profile.brewHistory.insert(log, at: 0)
        }

        normalizeBrewHistory()
        saveAppState()
    }

    // MARK: - Cloud Sync Merge Helpers
    func applyCloudSavedRitualIDs(_ ids: Set<UUID>) {
        for index in curatedRituals.indices {
            curatedRituals[index].isSaved = ids.contains(curatedRituals[index].id)
        }
        for index in trendingRituals.indices {
            trendingRituals[index].isSaved = ids.contains(trendingRituals[index].id)
        }
        featuredRitual.isSaved = ids.contains(featuredRitual.id)
        for index in communityPosts.indices {
            communityPosts[index].ritual.isSaved = ids.contains(communityPosts[index].ritual.id)
        }

        let allRituals = uniqueRituals(curatedRituals + trendingRituals + [featuredRitual] + communityPosts.map(\.ritual))
        profile.savedRituals = allRituals.filter(\.isSaved)
        profile.stats.savesCount = profile.savedRituals.count
        saveAppState()
    }

    func mergeCloudBrewHistory(_ logs: [BrewLog]) {
        guard !logs.isEmpty else { return }
        let existingKeys = Set(profile.brewHistory.map { $0.ritualID?.uuidString ?? "\($0.ritualTitle)|\($0.method.rawValue)" })
        let newLogs = logs.filter { log in
            let key = log.ritualID?.uuidString ?? "\(log.ritualTitle)|\(log.method.rawValue)"
            return !existingKeys.contains(key)
        }
        guard !newLogs.isEmpty else { return }
        profile.brewHistory = (profile.brewHistory + newLogs).sorted { $0.brewedAt > $1.brewedAt }
        normalizeBrewHistory()
        saveAppState()
    }

    func mergeCloudCommunityPosts(_ remotePosts: [CommunityPost]) {
        guard !remotePosts.isEmpty else { return }
        let existingIDs = Set(communityPosts.map(\.id))
        var merged = communityPosts
        for post in remotePosts where !existingIDs.contains(post.id) {
            merged.append(post)
        }
        communityPosts = merged.sorted { $0.createdAt > $1.createdAt }
        saveAppState()
    }

    private func normalizeBrewHistoryIfNeeded() {
        let before = profile.brewHistory.count
        normalizeBrewHistory()
        if profile.brewHistory.count != before || profile.stats.ritualsCount != profile.brewHistory.count {
            saveAppState()
        }
    }

    private func normalizeBrewHistory() {
        var seen = Set<String>()
        profile.brewHistory = profile.brewHistory.filter { log in
            let key = log.ritualID?.uuidString ?? "\(log.ritualTitle)|\(log.method.rawValue)"
            return seen.insert(key).inserted
        }
        profile.stats.ritualsCount = profile.brewHistory.count
    }

    // MARK: - Persistence
    private func loadAppStateFromDisk() -> AppStateSnapshot? {
        Self.loadAppStateFromDisk(at: archiveURL)
    }

    private func saveAppState() {
        let snapshot = AppStateSnapshot(
            selectedTab: selectedTab,
            activeBrewMethod: activeBrewMethod,
            feedFilter: feedFilter,
            featuredRitual: featuredRitual,
            curatedRituals: curatedRituals,
            discoverCategories: discoverCategories,
            trendingRituals: trendingRituals,
            editorialCards: editorialCards,
            pairingGuides: pairingGuides,
            communityPosts: communityPosts,
            profile: profile,
            communityDraft: communityDraft
        )
        Self.saveAppState(snapshot, at: archiveURL)
    }

    private static func loadAppStateFromDisk(at url: URL) -> AppStateSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        do {
            return try decoder.decode(AppStateSnapshot.self, from: data)
        } catch {
            print("Failed to decode app_state.json:", error)
            return nil
        }
    }

    private static func saveAppState(_ snapshot: AppStateSnapshot, at url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601

        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func loadPairingGuidesFromCoffeeSample() -> [CoffeePairingGuide] {
        struct CoffeeSampleSnapshot: Codable {
            let beans: [CoffeeBean]
            let pairingGuides: [CoffeePairingGuide]
        }

        guard let url = Bundle.main.url(forResource: "CoffeeSampleData", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(CoffeeSampleSnapshot.self, from: data) else {
            return []
        }
        return decoded.pairingGuides
    }

    // MARK: - Internal Helpers
    private func updateRitual(in rituals: inout [BrewRitual], ritualID: UUID) {
        guard let index = rituals.firstIndex(where: { $0.id == ritualID }) else { return }
        rituals[index].isSaved.toggle()
    }

    private func syncCanonicalRecipeMedia(from authenticRecipes: [BrewRitual]) {
        let imageByTitle = authenticRecipes.reduce(into: [String: String]()) { acc, ritual in
            acc[ritual.title.lowercased()] = ritual.imageName
        }
        var didMutate = false

        func applyMedia(to ritual: inout BrewRitual) {
            if let canonical = imageByTitle[ritual.title.lowercased()], ritual.imageName != canonical {
                ritual.imageName = canonical
                didMutate = true
            }
        }

        applyMedia(to: &featuredRitual)

        for i in curatedRituals.indices { applyMedia(to: &curatedRituals[i]) }
        for i in trendingRituals.indices { applyMedia(to: &trendingRituals[i]) }
        for i in communityPosts.indices { applyMedia(to: &communityPosts[i].ritual) }
        for i in profile.savedRituals.indices { applyMedia(to: &profile.savedRituals[i]) }
        for i in profile.brewHistory.indices {
            if let canonical = imageByTitle[profile.brewHistory[i].ritualTitle.lowercased()],
               profile.brewHistory[i].thumbnailName != canonical {
                profile.brewHistory[i].thumbnailName = canonical
                didMutate = true
            }
        }

        let dedupedCurated = uniqueRituals(curatedRituals)
        if dedupedCurated.count != curatedRituals.count {
            curatedRituals = dedupedCurated
            didMutate = true
        }
        let dedupedTrending = uniqueRituals(trendingRituals)
        if dedupedTrending.count != trendingRituals.count {
            trendingRituals = dedupedTrending
            didMutate = true
        }

        if didMutate {
            saveAppState()
        }
    }

    private func uniqueRituals(_ rituals: [BrewRitual]) -> [BrewRitual] {
        var seenIDs: Set<UUID> = []
        var seenTitles: Set<String> = []
        return rituals.filter { ritual in
            let idInserted = seenIDs.insert(ritual.id).inserted
            let titleKey = ritual.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let titleInserted = seenTitles.insert(titleKey).inserted
            return idInserted && titleInserted
        }
    }

    private func hashTags(from caption: String) -> [String] {
        caption
            .split(separator: " ")
            .map(String.init)
            .filter { $0.hasPrefix("#") }
    }

    private func defaultSteps(for method: BrewMethod) -> [BrewStep] {
        switch method {
        case .pourOver, .v60:
            return [
                BrewStep(order: 1, title: "Bloom", details: "Pour a small amount and let grounds bloom.", startSecond: 0, endSecond: 35),
                BrewStep(order: 2, title: "Main Pour", details: "Continue slow circular pours to target yield.", startSecond: 35, endSecond: 125),
                BrewStep(order: 3, title: "Drawdown", details: "Allow extraction to finish naturally.", startSecond: 125, endSecond: 180)
            ]
        case .espresso:
            return [
                BrewStep(order: 1, title: "Prep Puck", details: "Dose, distribute, and tamp evenly.", startSecond: 0, endSecond: 12),
                BrewStep(order: 2, title: "Extract", details: "Pull shot to target output.", startSecond: 12, endSecond: 40)
            ]
        case .coldBrew:
            return [
                BrewStep(order: 1, title: "Combine", details: "Mix grounds with filtered water.", startSecond: 0, endSecond: 30),
                BrewStep(order: 2, title: "Steep", details: "Steep for extended extraction.", startSecond: 30, endSecond: 43200),
                BrewStep(order: 3, title: "Filter", details: "Filter to a smooth concentrate.", startSecond: 43200, endSecond: 43320)
            ]
        default:
            return [
                BrewStep(order: 1, title: "Prepare", details: "Set dose, grind and water temperature.", startSecond: 0, endSecond: 30),
                BrewStep(order: 2, title: "Brew", details: "Follow method flow with consistent timing.", startSecond: 30, endSecond: 140),
                BrewStep(order: 3, title: "Finish", details: "Complete extraction and serve.", startSecond: 140, endSecond: 180)
            ]
        }
    }
}

private struct AppStateSnapshot: Codable {
    var selectedTab: MainTab
    var activeBrewMethod: BrewMethod
    var feedFilter: FeedFilter
    var featuredRitual: BrewRitual
    var curatedRituals: [BrewRitual]
    var discoverCategories: [DiscoverCategory]
    var trendingRituals: [BrewRitual]
    var editorialCards: [EditorialCard]
    var pairingGuides: [CoffeePairingGuide]
    var communityPosts: [CommunityPost]
    var profile: ProfileData
    var communityDraft: CommunityDraft
}

private struct SeedData {
    var featuredRitual: BrewRitual
    var curatedRituals: [BrewRitual]
    var discoverCategories: [DiscoverCategory]
    var trendingRituals: [BrewRitual]
    var editorialCards: [EditorialCard]
    var pairingGuides: [CoffeePairingGuide]
    var communityPosts: [CommunityPost]
    var profile: ProfileData

    static func make() -> SeedData {
        let yirgacheffe = CoffeeBean(
            name: "Ethiopian Yirgacheffe",
            origin: "Ethiopia",
            variety: "Heirloom",
            process: "Washed",
            altitudeMeters: 2100,
            recommendedRoast: .light,
            notes: [.citrus, .floral, .berry]
        )

        let geisha = CoffeeBean(
            name: "Panama Geisha",
            origin: "Panama",
            variety: "Geisha",
            process: "Natural",
            altitudeMeters: 1850,
            recommendedRoast: .light,
            notes: [.floral, .stoneFruit, .citrus]
        )

        let croissant = PairingItem(name: "Butter Croissant", category: "Pastry", accentFlavor: .caramel)
        let chocolateCake = PairingItem(name: "Velvet Cocoa Slice", category: "Dessert", accentFlavor: .chocolate)

        let v60 = BrewRitual(
            title: "V60 Pour Over",
            subtitle: "Ethiopian Yirgacheffe • Light Roast",
            method: .v60,
            level: .master,
            bean: yirgacheffe,
            roast: .light,
            pairing: croissant,
            metrics: BrewMetrics(
                doseGrams: 24,
                waterMilliliters: 384,
                ratioText: "1:16",
                targetTimeSeconds: 195,
                temperatureCelsius: 94,
                milkTemperatureCelsius: nil,
                grindSize: .medium
            ),
            steps: [
                BrewStep(order: 1, title: "The Bloom", details: "Pour 50g of water and wait for degassing.", startSecond: 0, endSecond: 45, isActive: true),
                BrewStep(order: 2, title: "First Pour", details: "Continue circular pour to 150g total.", startSecond: 45, endSecond: 90),
                BrewStep(order: 3, title: "Final Drawdown", details: "Pour to 300g and let it settle.", startSecond: 90, endSecond: 195)
            ],
            tags: [.featured, .masterclass],
            imageName: "ritual_v60",
            isSaved: true,
            isFeatured: true
        )

        let kyoto = BrewRitual(
            title: "Kyoto Midnight",
            subtitle: "12-hour immersion steep",
            method: .coldBrew,
            level: .intermediate,
            bean: geisha,
            roast: .medium,
            pairing: croissant,
            metrics: BrewMetrics(
                doseGrams: 80,
                waterMilliliters: 1000,
                ratioText: "1:12",
                targetTimeSeconds: 43200,
                temperatureCelsius: 20,
                milkTemperatureCelsius: nil,
                grindSize: .coarse
            ),
            steps: [
                BrewStep(order: 1, title: "Combine", details: "Mix grounds and room-temp water.", startSecond: 0, endSecond: 120),
                BrewStep(order: 2, title: "Steep", details: "Refrigerate for 12 hours.", startSecond: 120, endSecond: 43200)
            ],
            tags: [.seasonal],
            imageName: "ritual_kyoto"
        )

        let user = AppUser(
            username: "@alex_sterling",
            displayName: "Alex Sterling",
            avatarName: "avatar_alex",
            level: 24,
            isFollowing: true
        )

        let profile = ProfileData(
            user: user,
            subtitle: "Master Brewer • LVL 24",
            stats: UserStats(ritualsCount: 128, savesCount: 42, winsCount: 12),
            achievements: [
                AchievementBadge(title: "Origin Guru", subtitle: "Unlocked", iconName: "badge_origin", isUnlocked: true),
                AchievementBadge(title: "Bloom King", subtitle: "Unlocked", iconName: "badge_bloom", isUnlocked: true),
                AchievementBadge(title: "Punctual", subtitle: "Unlocked", iconName: "badge_timer", isUnlocked: true)
            ],
            brewHistory: [
                BrewLog(
                    ritualTitle: "Ethiopian Yirgacheffe",
                    method: .v60,
                    roast: .light,
                    brewTemperatureCelsius: 94,
                    durationSeconds: 150,
                    brewedAt: Date(),
                    rating: 5,
                    thumbnailName: "ritual_v60"
                ),
                BrewLog(
                    ritualTitle: "Midnight Kyoto Brew",
                    method: .coldBrew,
                    roast: .medium,
                    brewTemperatureCelsius: 20,
                    durationSeconds: 43200,
                    brewedAt: Date().addingTimeInterval(-24 * 60 * 60),
                    rating: 5,
                    thumbnailName: "ritual_kyoto"
                )
            ],
            savedRituals: [v60]
        )

        let guides = [
            CoffeePairingGuide(
                bean: yirgacheffe,
                method: .pourOver,
                pairings: [croissant, chocolateCake],
                whyItWorks: "Bright citrus notes contrast buttery pastry and lift cocoa sweetness."
            ),
            CoffeePairingGuide(
                bean: geisha,
                method: .espresso,
                pairings: [chocolateCake],
                whyItWorks: "Floral aroma and syrup body complement rich desserts without muting nuance."
            )
        ]

        let authentic = AuthenticRecipeCatalog.makeAllRecipes()
        let indianHero = authentic.first(where: { $0.title.contains("South Indian Filter") }) ?? authentic[0]
        let authenticPairings = AuthenticRecipeCatalog.makeAllPairingGuides()
        let allGuides = authenticPairings + guides

        let ravi = AppUser(username: "@ritual_ravi", displayName: "Ravi Menon", avatarName: "avatar_ravi", level: 16, isFollowing: true)
        let mia = AppUser(username: "@mia_origin", displayName: "Mia Chen", avatarName: "avatar_mia", level: 12, isFollowing: true)
        let sofia = AppUser(username: "@sofia_roasts", displayName: "Sofia Romero", avatarName: "avatar_sofia", level: 21, isFollowing: false)

        let seededPosts: [CommunityPost] = [
            CommunityPost(
                author: ravi,
                ritual: indianHero,
                caption: "Morning brass-filter decoction dialed in at 96°C. The chicory warmth with hot frothy milk is unbeatable.",
                hashtags: ["#FilterKaapi", "#MorningRitual"],
                createdAt: Date().addingTimeInterval(-3600 * 2),
                likesCount: 48,
                commentsCount: 6,
                isLikedByCurrentUser: false
            ),
            CommunityPost(
                author: mia,
                ritual: v60,
                caption: "Slow circular pours at 1:16 brought out bright jasmine and bergamot clarity in today's Yirgacheffe.",
                hashtags: ["#V60", "#PourOver"],
                createdAt: Date().addingTimeInterval(-3600 * 7),
                likesCount: 34,
                commentsCount: 4,
                isLikedByCurrentUser: true
            ),
            CommunityPost(
                author: sofia,
                ritual: kyoto,
                caption: "12-hour slow immersion overnight — syrupy body and clean caramel sweetness over ice.",
                hashtags: ["#ColdBrew", "#SlowSteep"],
                createdAt: Date().addingTimeInterval(-3600 * 20),
                likesCount: 29,
                commentsCount: 3,
                isLikedByCurrentUser: false
            )
        ]

        return SeedData(
            featuredRitual: indianHero,
            curatedRituals: authentic,
            discoverCategories: [
                DiscoverCategory(title: "Pairings", subtitle: "\(allGuides.count) Guides", iconName: "wineglass", keyword: "desserts"),
                DiscoverCategory(title: "Beans", subtitle: "Global Atlas", iconName: "globe", keyword: "origin"),
                DiscoverCategory(title: "Roasts", subtitle: "Flavor Profiles", iconName: "flame", keyword: "roast"),
                DiscoverCategory(title: "Grind Guide", subtitle: "Precision", iconName: "dial", keyword: "grind")
            ],
            trendingRituals: Array(authentic.prefix(8)),
            editorialCards: [
                EditorialCard(categoryLabel: "Editorial", quote: "The secret to a perfect bloom lies in the first 30 seconds of patience."),
                EditorialCard(categoryLabel: "Masterclass", quote: "The visual clarity of glass enhances the sensory perception of your pour.", author: "Elena Rostova")
            ],
            pairingGuides: allGuides,
            communityPosts: seededPosts,
            profile: profile
        )
    }
}
