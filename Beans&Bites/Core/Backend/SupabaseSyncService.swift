//
//  SupabaseSyncService.swift
//  Beans&Bites
//
//  Coordinates cloud synchronization between Supabase PostgreSQL/Storage
//  and the on-device SwiftData + AppDataStore stores.
//

import Combine
import Foundation
import SwiftData

// MARK: - Cloud DTOs

struct CloudProfileRow: Codable {
    let id: UUID
    var username: String
    var fullName: String
    var email: String
    var phoneNumber: String?
    var isPhoneVerified: Bool?
    var dateOfBirth: String?
    var location: String?
    var gender: String?
    var level: Int
    var bio: String
    var favoriteBrewMethod: String
    var avatarURL: String?

    enum CodingKeys: String, CodingKey {
        case id
        case username
        case fullName = "full_name"
        case email
        case phoneNumber = "phone_number"
        case isPhoneVerified = "is_phone_verified"
        case dateOfBirth = "date_of_birth"
        case location
        case gender
        case level
        case bio
        case favoriteBrewMethod = "favorite_brew_method"
        case avatarURL = "avatar_url"
    }
}

struct CloudCoffeeBeanRow: Codable {
    let id: UUID
    let userID: UUID
    let name: String
    let roaster: String
    let origin: String
    let elevationMeters: Int
    let processRaw: String
    let roastLevelRaw: String
    let flavorNotes: [String]
    let roastDate: Date
    let remainingGrams: Double
    let isFavorite: Bool
    let addedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case name
        case roaster
        case origin
        case elevationMeters = "elevation_meters"
        case processRaw = "process_raw"
        case roastLevelRaw = "roast_level_raw"
        case flavorNotes = "flavor_notes"
        case roastDate = "roast_date"
        case remainingGrams = "remaining_grams"
        case isFavorite = "is_favorite"
        case addedAt = "added_at"
    }
}

struct CloudBrewSessionRow: Codable {
    let id: UUID
    let userID: UUID
    let ritualID: UUID?
    let ritualTitle: String
    let methodRaw: String
    let roastRaw: String
    let brewTempC: Double
    let durationSeconds: Int
    let brewedAt: Date
    let rating: Int
    let doseGrams: Double
    let waterML: Int
    let grindSizeRaw: String
    let acidity: Double
    let sweetness: Double
    let bitterness: Double
    let body: Double
    let flavorNotes: String
    let notes: String

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case ritualID = "ritual_id"
        case ritualTitle = "ritual_title"
        case methodRaw = "method_raw"
        case roastRaw = "roast_raw"
        case brewTempC = "brew_temp_c"
        case durationSeconds = "duration_seconds"
        case brewedAt = "brewed_at"
        case rating
        case doseGrams = "dose_grams"
        case waterML = "water_ml"
        case grindSizeRaw = "grind_size_raw"
        case acidity
        case sweetness
        case bitterness
        case body
        case flavorNotes = "flavor_notes"
        case notes
    }
}

struct CloudSavedRitualRow: Codable {
    let userID: UUID
    let ritualID: UUID

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case ritualID = "ritual_id"
    }
}

struct CloudCommunityPostRow: Codable {
    let id: UUID
    let userID: UUID
    let authorUsername: String
    let authorName: String
    let authorAvatar: String
    let authorLevel: Int
    let ritualID: UUID
    let ritualTitle: String
    let beanName: String
    let methodRaw: String
    let roastRaw: String
    let description: String
    let pairings: String
    let doseGrams: Double
    let waterML: Int
    let brewTemp: Int
    let brewTimeSeconds: Int
    let flavorNotes: [String]
    let hashtags: [String]
    let stepsJSON: [BrewStep]
    let imageName: String
    let imageURL: String?
    let likesCount: Int
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case authorUsername = "author_username"
        case authorName = "author_name"
        case authorAvatar = "author_avatar"
        case authorLevel = "author_level"
        case ritualID = "ritual_id"
        case ritualTitle = "ritual_title"
        case beanName = "bean_name"
        case methodRaw = "method_raw"
        case roastRaw = "roast_raw"
        case description
        case pairings
        case doseGrams = "dose_grams"
        case waterML = "water_ml"
        case brewTemp = "brew_temp"
        case brewTimeSeconds = "brew_time_seconds"
        case flavorNotes = "flavor_notes"
        case hashtags
        case stepsJSON = "steps_json"
        case imageName = "image_name"
        case imageURL = "image_url"
        case likesCount = "likes_count"
        case createdAt = "created_at"
    }
}

// MARK: - Sync Service

@MainActor
final class SupabaseSyncService: ObservableObject {
    static let shared = SupabaseSyncService()

    @Published private(set) var isSyncing = false
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var lastSyncError: String?

    private init() {}

    var isCloudActive: Bool {
        SupabaseConfig.isConfigured && KeychainStore.loadSession() != nil
    }

    // MARK: - Full Cloud Pull (Restores data after app delete / reinstall / sign-in)

    func syncDownAll() async {
        guard SupabaseConfig.isConfigured else { return }
        guard let session = try? await SupabaseClient.shared.validSession() else { return }

        isSyncing = true
        lastSyncError = nil
        defer { isSyncing = false }

        let userID = session.userID

        do {
            // 1. Profile
            let profiles: [CloudProfileRow] = try await SupabaseClient.shared.select(
                table: "profiles",
                query: "id=eq.\(userID.uuidString)&select=*"
            )
            if let remoteProfile = profiles.first {
                applyRemoteProfile(remoteProfile)
            }

            // 2. Coffee Beans (SwiftData)
            let remoteBeans: [CloudCoffeeBeanRow] = try await SupabaseClient.shared.select(
                table: "coffee_beans",
                query: "user_id=eq.\(userID.uuidString)&order=added_at.desc&select=*"
            )
            mergeRemoteBeans(remoteBeans)

            // 3. Brew Sessions (SwiftData + AppDataStore brewHistory)
            let remoteSessions: [CloudBrewSessionRow] = try await SupabaseClient.shared.select(
                table: "brew_sessions",
                query: "user_id=eq.\(userID.uuidString)&order=brewed_at.desc&select=*"
            )
            mergeRemoteBrewSessions(remoteSessions)

            // 4. Community Posts + Custom Recipe Images
            let remotePosts: [CloudCommunityPostRow] = try await SupabaseClient.shared.select(
                table: "community_posts",
                query: "order=created_at.desc&select=*"
            )
            await mergeRemoteCommunityPosts(remotePosts)

            // 5. Saved Rituals (Bookmarks)
            let remoteSaved: [CloudSavedRitualRow] = try await SupabaseClient.shared.select(
                table: "saved_rituals",
                query: "user_id=eq.\(userID.uuidString)&select=*"
            )
            AppDataStore.shared.applyCloudSavedRitualIDs(Set(remoteSaved.map(\.ritualID)))

            lastSyncedAt = Date()
        } catch {
            lastSyncError = error.localizedDescription
            print("SupabaseSyncService.syncDownAll error: \(error)")
        }
    }

    // MARK: - Push Helpers

    func upsertCurrentProfile(from store: AppDataStore, user: User?) {
        guard isCloudActive, let session = KeychainStore.loadSession() else { return }
        let row = CloudProfileRow(
            id: session.userID,
            username: store.profile.user.username.replacingOccurrences(of: "@", with: ""),
            fullName: store.profile.user.displayName,
            email: user?.email ?? session.email,
            phoneNumber: user?.phoneNumber,
            isPhoneVerified: user?.isPhoneVerified,
            dateOfBirth: user.map { ISO8601DateFormatter().string(from: $0.dateOfBirth) },
            location: user?.location,
            gender: user?.gender.rawValue,
            level: store.profile.user.level,
            bio: store.profile.subtitle,
            favoriteBrewMethod: store.activeBrewMethod.rawValue,
            avatarURL: nil
        )
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.upsert(table: "profiles", payload: row, onConflict: "id")
        }
    }

    func pushBean(_ bean: CoffeeBeanEntity) {
        guard isCloudActive, let session = KeychainStore.loadSession() else { return }
        let row = CloudCoffeeBeanRow(
            id: bean.id,
            userID: session.userID,
            name: bean.name,
            roaster: bean.roaster,
            origin: bean.origin,
            elevationMeters: bean.elevationMeters,
            processRaw: bean.processRaw,
            roastLevelRaw: bean.roastLevelRaw,
            flavorNotes: bean.flavorNotes,
            roastDate: bean.roastDate,
            remainingGrams: bean.remainingGrams,
            isFavorite: bean.isFavorite,
            addedAt: bean.addedAt
        )
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.upsert(table: "coffee_beans", payload: row, onConflict: "id")
        }
    }

    func deleteBean(id: UUID) {
        guard isCloudActive else { return }
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.delete(table: "coffee_beans", query: "id=eq.\(id.uuidString)")
        }
    }

    func pushBrewSession(_ entity: BrewSessionEntity) {
        guard isCloudActive, let session = KeychainStore.loadSession() else { return }
        let row = CloudBrewSessionRow(
            id: entity.id,
            userID: session.userID,
            ritualID: entity.ritualID,
            ritualTitle: entity.ritualTitle,
            methodRaw: entity.methodRaw,
            roastRaw: entity.roastRaw,
            brewTempC: Double(entity.brewTemperatureCelsius),
            durationSeconds: entity.durationSeconds,
            brewedAt: entity.brewedAt,
            rating: entity.rating,
            doseGrams: entity.doseGrams,
            waterML: entity.waterML,
            grindSizeRaw: entity.grindSizeRaw,
            acidity: entity.acidity,
            sweetness: entity.sweetness,
            bitterness: entity.bitterness,
            body: entity.body,
            flavorNotes: entity.flavorNotes,
            notes: entity.notes
        )
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.upsert(table: "brew_sessions", payload: row, onConflict: "id")
        }
    }

    func syncSavedRitual(ritualID: UUID, isSaved: Bool) {
        guard isCloudActive, let session = KeychainStore.loadSession() else { return }
        let row = CloudSavedRitualRow(userID: session.userID, ritualID: ritualID)
        Task.detached(priority: .utility) {
            if isSaved {
                try? await SupabaseClient.shared.upsert(
                    table: "saved_rituals",
                    payload: row,
                    onConflict: "user_id,ritual_id"
                )
            } else {
                try? await SupabaseClient.shared.delete(
                    table: "saved_rituals",
                    query: "user_id=eq.\(session.userID.uuidString)&ritual_id=eq.\(ritualID.uuidString)"
                )
            }
        }
    }

    func pushCommunityPost(_ post: CommunityPost) {
        guard isCloudActive, let session = KeychainStore.loadSession() else { return }
        let localImageName = post.ritual.imageName
        let imageURLForDocs = Self.documentsURL(for: localImageName)

        Task.detached(priority: .utility) {
            var remoteURLString: String?
            if localImageName.hasPrefix("recipe_image_"),
               let fileURL = imageURLForDocs,
               let imageData = try? Data(contentsOf: fileURL) {
                let objectPath = "\(session.userID.uuidString)/\(localImageName)"
                if let uploadedURL = try? await SupabaseClient.shared.uploadJPEG(imageData, objectPath: objectPath) {
                    remoteURLString = uploadedURL.absoluteString
                }
            }

            let row = CloudCommunityPostRow(
                id: post.id,
                userID: session.userID,
                authorUsername: post.author.username,
                authorName: post.author.displayName,
                authorAvatar: post.author.avatarName,
                authorLevel: post.author.level,
                ritualID: post.ritual.id,
                ritualTitle: post.ritual.title,
                beanName: post.ritual.bean.name,
                methodRaw: post.ritual.method.rawValue,
                roastRaw: post.ritual.roast.rawValue,
                description: post.caption,
                pairings: post.ritual.pairing?.name ?? "",
                doseGrams: post.ritual.metrics.doseGrams,
                waterML: post.ritual.metrics.waterMilliliters,
                brewTemp: post.ritual.metrics.temperatureCelsius,
                brewTimeSeconds: post.ritual.metrics.targetTimeSeconds,
                flavorNotes: post.ritual.bean.notes.map(\.rawValue),
                hashtags: post.hashtags,
                stepsJSON: post.ritual.steps,
                imageName: post.ritual.imageName,
                imageURL: remoteURLString,
                likesCount: post.likesCount,
                createdAt: post.createdAt
            )
            try? await SupabaseClient.shared.upsert(table: "community_posts", payload: row, onConflict: "id")
        }
    }

    func updatePostLikes(postID: UUID, likesCount: Int) {
        guard isCloudActive else { return }
        struct LikesPatch: Codable {
            let likesCount: Int
            enum CodingKeys: String, CodingKey { case likesCount = "likes_count" }
        }
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.patch(
                table: "community_posts",
                query: "id=eq.\(postID.uuidString)",
                payload: LikesPatch(likesCount: likesCount)
            )
        }
    }

    func deleteCommunityPost(id: UUID) {
        guard isCloudActive else { return }
        Task.detached(priority: .utility) {
            try? await SupabaseClient.shared.delete(table: "community_posts", query: "id=eq.\(id.uuidString)")
        }
    }

    // MARK: - Merge Helpers

    private func applyRemoteProfile(_ remote: CloudProfileRow) {
        let preferredMethod = BrewMethod(rawValue: remote.favoriteBrewMethod) ?? .pourOver
        let parsedDOB = remote.dateOfBirth.flatMap { ISO8601DateFormatter().date(from: $0) } ?? Date()
        let parsedGender = remote.gender.flatMap { Gender(rawValue: $0) } ?? .others
        let syncedUser = User(
            id: remote.id,
            role: .brewer,
            username: remote.username.isEmpty ? "barista" : remote.username,
            fullName: remote.fullName.isEmpty ? "Specialty Brewer" : remote.fullName,
            email: remote.email,
            password: "",
            phoneNumber: remote.phoneNumber ?? "",
            isPhoneVerified: remote.isPhoneVerified ?? true,
            dateOfBirth: parsedDOB,
            location: remote.location ?? "",
            gender: parsedGender,
            level: remote.level,
            bio: remote.bio,
            favoriteBrewMethod: preferredMethod,
            profilePic: "avatar_alex"
        )
        UserDataModel.shared.upsertCloudUser(syncedUser)
        AppDataStore.shared.syncWithUser(syncedUser)
    }

    private func mergeRemoteBeans(_ remoteBeans: [CloudCoffeeBeanRow]) {
        guard !remoteBeans.isEmpty else { return }
        let context = CoffeeModelContainer.shared.mainContext
        let existing = (try? context.fetch(FetchDescriptor<CoffeeBeanEntity>())) ?? []
        let existingIDs = Set(existing.map(\.id))

        var insertedAny = false
        for row in remoteBeans where !existingIDs.contains(row.id) {
            let entity = CoffeeBeanEntity(
                id: row.id,
                name: row.name,
                roaster: row.roaster,
                origin: row.origin,
                elevationMeters: row.elevationMeters,
                processRaw: row.processRaw,
                roastLevel: RoastLevel(rawValue: row.roastLevelRaw) ?? .medium,
                flavorNotes: row.flavorNotes,
                roastDate: row.roastDate,
                remainingGrams: row.remainingGrams,
                isFavorite: row.isFavorite,
                addedAt: row.addedAt
            )
            context.insert(entity)
            insertedAny = true
        }
        if insertedAny {
            try? context.save()
        }
    }

    private func mergeRemoteBrewSessions(_ remoteSessions: [CloudBrewSessionRow]) {
        guard !remoteSessions.isEmpty else { return }
        let context = CoffeeModelContainer.shared.mainContext
        let existing = (try? context.fetch(FetchDescriptor<BrewSessionEntity>())) ?? []
        let existingIDs = Set(existing.map(\.id))

        var insertedAny = false
        for row in remoteSessions where !existingIDs.contains(row.id) {
            let method = BrewMethod(rawValue: row.methodRaw) ?? .pourOver
            let roast = RoastLevel(rawValue: row.roastRaw) ?? .medium
            let grind = GrindSize(rawValue: row.grindSizeRaw) ?? .medium

            let entity = BrewSessionEntity(
                id: row.id,
                ritualID: row.ritualID,
                ritualTitle: row.ritualTitle,
                method: method,
                roast: roast,
                brewTemperatureCelsius: Int(row.brewTempC),
                durationSeconds: row.durationSeconds,
                brewedAt: row.brewedAt,
                rating: row.rating,
                doseGrams: row.doseGrams,
                waterML: row.waterML,
                grindSize: grind,
                acidity: row.acidity,
                sweetness: row.sweetness,
                bitterness: row.bitterness,
                body: row.body,
                flavorNotes: row.flavorNotes,
                notes: row.notes
            )
            context.insert(entity)
            insertedAny = true
        }
        if insertedAny {
            try? context.save()
        }

        let cloudLogs: [BrewLog] = remoteSessions.map { row in
            let method = BrewMethod(rawValue: row.methodRaw) ?? .pourOver
            let roast = RoastLevel(rawValue: row.roastRaw) ?? .medium
            return BrewLog(
                id: row.id,
                ritualID: row.ritualID,
                ritualTitle: row.ritualTitle,
                method: method,
                roast: roast,
                brewTemperatureCelsius: Int(row.brewTempC),
                durationSeconds: row.durationSeconds,
                brewedAt: row.brewedAt,
                rating: row.rating,
                thumbnailName: Self.fallbackImageName(for: method)
            )
        }
        AppDataStore.shared.mergeCloudBrewHistory(cloudLogs)
    }

    private func mergeRemoteCommunityPosts(_ remotePosts: [CloudCommunityPostRow]) async {
        guard !remotePosts.isEmpty else { return }

        var hydratedPosts: [CommunityPost] = []
        for row in remotePosts {
            var resolvedImageName = row.imageName
            if let urlString = row.imageURL,
               let remoteURL = URL(string: urlString),
               resolvedImageName.hasPrefix("recipe_image_") {
                if let localURL = Self.documentsURL(for: resolvedImageName),
                   !FileManager.default.fileExists(atPath: localURL.path),
                   let data = try? await SupabaseClient.shared.downloadData(from: remoteURL) {
                    try? data.write(to: localURL, options: .atomic)
                }
            }

            let method = BrewMethod(rawValue: row.methodRaw) ?? .pourOver
            let roast = RoastLevel(rawValue: row.roastRaw) ?? .medium
            let notes = row.flavorNotes.compactMap { FlavorNote(rawValue: $0) }

            let bean = CoffeeBean(
                name: row.beanName,
                origin: "Community Origin",
                variety: "Blend",
                process: "Washed",
                altitudeMeters: 1600,
                recommendedRoast: roast,
                notes: notes.isEmpty ? [.caramel] : notes
            )

            let ratioDenom = max(1, Int(round(Double(row.waterML) / max(1.0, row.doseGrams))))
            let metrics = BrewMetrics(
                doseGrams: row.doseGrams,
                waterMilliliters: row.waterML,
                ratioText: "1:\(ratioDenom)",
                targetTimeSeconds: row.brewTimeSeconds,
                temperatureCelsius: row.brewTemp,
                milkTemperatureCelsius: nil,
                grindSize: .medium
            )

            let pairing = row.pairings.isEmpty
                ? nil
                : PairingItem(name: row.pairings, category: "Sweet Bite", accentFlavor: .cocoa)

            let ritual = BrewRitual(
                id: row.ritualID,
                title: row.ritualTitle,
                subtitle: row.description,
                method: method,
                level: .intermediate,
                bean: bean,
                roast: roast,
                pairing: pairing,
                metrics: metrics,
                steps: row.stepsJSON,
                tags: [.morningRitual],
                imageName: resolvedImageName.isEmpty ? Self.fallbackImageName(for: method) : resolvedImageName,
                isSaved: false,
                isFeatured: false
            )

            let author = AppUser(
                id: row.userID,
                username: row.authorUsername.hasPrefix("@") ? row.authorUsername : "@\(row.authorUsername)",
                displayName: row.authorName,
                avatarName: row.authorAvatar,
                level: row.authorLevel,
                isFollowing: false
            )

            let post = CommunityPost(
                id: row.id,
                author: author,
                ritual: ritual,
                caption: row.description,
                hashtags: row.hashtags,
                createdAt: row.createdAt,
                likesCount: row.likesCount,
                commentsCount: 0,
                isLikedByCurrentUser: false
            )
            hydratedPosts.append(post)
        }

        AppDataStore.shared.mergeCloudCommunityPosts(hydratedPosts)
    }

    private static func documentsURL(for filename: String) -> URL? {
        guard !filename.isEmpty,
              let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return docs.appendingPathComponent(filename)
    }

    private static func fallbackImageName(for method: BrewMethod) -> String {
        switch method {
        case .espresso: return "ritual_espresso_sunrise"
        case .pourOver, .v60: return "ritual_pour_bloom"
        case .aeropress: return "ritual_aeropress_clean"
        case .coldBrew: return "ritual_coldbrew_velvet"
        case .frenchPress: return "ritual_frenchpress_deep"
        case .latte, .flatWhite: return "ritual_latte_velvet"
        }
    }
}
