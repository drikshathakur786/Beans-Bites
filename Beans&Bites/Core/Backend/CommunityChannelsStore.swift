//
//  CommunityChannelsStore.swift
//  Beans&Bites
//
//  Manages Community Channels & Real-Time Chat Messages across local cache
//  and Supabase PostgreSQL + Realtime WebSockets.
//

import Combine
import Foundation

enum CommunityRoomKind: String, Codable, Hashable {
    case official
    case community
}

struct RitualLink: Codable, Hashable {
    let ritualID: UUID
    let title: String
}

struct CommunityMessage: Identifiable, Codable, Hashable {
    let id: UUID
    let userID: UUID?
    let author: String
    let text: String
    let ritualLink: RitualLink?
    let isCurrentUser: Bool
    let isPinned: Bool
    let createdAt: Date

    init(
        id: UUID = UUID(),
        userID: UUID? = nil,
        author: String,
        text: String,
        ritualLink: RitualLink? = nil,
        isCurrentUser: Bool,
        isPinned: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.userID = userID
        self.author = author
        self.text = text
        self.ritualLink = ritualLink
        self.isCurrentUser = isCurrentUser
        self.isPinned = isPinned
        self.createdAt = createdAt
    }
}

struct CommunityRoom: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let description: String
    let icon: String
    let kind: CommunityRoomKind
    let activeNow: Int
    let totalMembers: Int
    let unreadCount: Int
    var messages: [CommunityMessage]
    let createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        description: String,
        icon: String,
        kind: CommunityRoomKind,
        activeNow: Int,
        totalMembers: Int,
        unreadCount: Int,
        messages: [CommunityMessage],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.icon = icon
        self.kind = kind
        self.activeNow = activeNow
        self.totalMembers = totalMembers
        self.unreadCount = unreadCount
        self.messages = messages
        self.createdAt = createdAt
    }
}

struct NewCommunityRoomRequest {
    let name: String
    let topic: CommunityRoomTopic
    let details: String
    let welcomeMessage: String
    let icon: String
    let isPrivate: Bool
}

enum CommunityRoomTopic: String, CaseIterable {
    case brewing = "Brewing Technique"
    case origin = "Bean Origins"
    case sensory = "Sensory & Cupping"
    case gear = "Equipment & Grinders"
    case pairing = "Food Pairings"
}

// MARK: - Cloud DTOs

private struct CloudChannelRow: Codable {
    let id: UUID
    let userID: UUID?
    let title: String
    let description: String
    let icon: String
    let kind: String
    let isPrivate: Bool?
    let activeNow: Int?
    let totalMembers: Int?
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case userID = "user_id"
        case title
        case description
        case icon
        case kind
        case isPrivate = "is_private"
        case activeNow = "active_now"
        case totalMembers = "total_members"
        case createdAt = "created_at"
    }
}

private struct CloudMessageRow: Codable {
    let id: UUID
    let roomID: UUID
    let userID: UUID?
    let authorUsername: String
    let text: String
    let ritualID: UUID?
    let ritualTitle: String?
    let isPinned: Bool?
    let createdAt: Date?

    enum CodingKeys: String, CodingKey {
        case id
        case roomID = "room_id"
        case userID = "user_id"
        case authorUsername = "author_username"
        case text
        case ritualID = "ritual_id"
        case ritualTitle = "ritual_title"
        case isPinned = "is_pinned"
        case createdAt = "created_at"
    }
}

private struct ChannelsCacheSnapshot: Codable {
    var rooms: [CommunityRoom]
    var joinedRoomIDs: [UUID]
    var roomMessages: [UUID: [CommunityMessage]]
}

// MARK: - Store

@MainActor
final class CommunityChannelsStore: ObservableObject {
    static let shared = CommunityChannelsStore()

    @Published var rooms: [CommunityRoom] = []
    @Published var joinedRoomIDs: Set<UUID> = []
    @Published var roomMessages: [UUID: [CommunityMessage]] = [:]
    @Published private(set) var isRealtimeConnected: Bool = false

    private let archiveURL: URL
    private var channelsPollTask: Task<Void, Never>?
    private var chatPollTask: Task<Void, Never>?
    private var realtimeTask: URLSessionWebSocketTask?
    private var heartbeatTask: Task<Void, Never>?
    private var activeChatRoomID: UUID?

    // Fixed deterministic UUIDs for the 3 default communities so friends share the exact same room IDs
    static let defaultRoomDailyID = UUID(uuidString: "11111111-1111-4111-8111-111111111101")!
    static let defaultRoomOriginID = UUID(uuidString: "11111111-1111-4111-8111-111111111102")!
    static let defaultRoomPairingID = UUID(uuidString: "11111111-1111-4111-8111-111111111103")!

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        archiveURL = docs.appendingPathComponent("community_channels_v2.json")

        if let cached = Self.loadFromDisk(at: archiveURL), !cached.rooms.isEmpty {
            rooms = cached.rooms
            joinedRoomIDs = Set(cached.joinedRoomIDs)
            roomMessages = cached.roomMessages
        } else {
            let seed = Self.makeSeedRooms()
            rooms = seed
            joinedRoomIDs = [Self.defaultRoomDailyID]
            for room in seed {
                roomMessages[room.id] = room.messages
            }
            saveToDisk()
        }
    }

    // MARK: - Create Community Room

    @discardableResult
    func createRoom(from request: NewCommunityRoomRequest, currentUser: AppUser) -> ModerationResult {
        let title = request.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            return ModerationResult(isAllowed: false, warningMessage: "Please enter a community title.")
        }

        let details = request.details.trimmingCharacters(in: .whitespacesAndNewlines)
        let welcomeRaw = request.welcomeMessage.trimmingCharacters(in: .whitespacesAndNewlines)

        let moderation = ContentModerationService.validate(title, details, welcomeRaw)
        guard moderation.isAllowed else {
            return moderation
        }

        let welcomeText = welcomeRaw.isEmpty
            ? "Welcome to \(title). Share your rituals and brewing notes."
            : welcomeRaw
        let visibility = request.isPrivate ? "private" : "public"
        let description = details.isEmpty ? "\(request.topic.rawValue) • \(visibility)" : details

        let roomID = UUID()
        let authorHandle = Self.formattedHandle(from: currentUser)
        let now = Date()

        let initialMessage = CommunityMessage(
            id: UUID(),
            userID: currentUser.id,
            author: authorHandle,
            text: welcomeText,
            ritualLink: nil,
            isCurrentUser: true,
            isPinned: true,
            createdAt: now
        )

        let newRoom = CommunityRoom(
            id: roomID,
            title: title,
            description: description,
            icon: request.icon,
            kind: .community,
            activeNow: 1,
            totalMembers: 1,
            unreadCount: 0,
            messages: [initialMessage],
            createdAt: now
        )

        // Update UI immediately
        roomMessages[roomID] = [initialMessage]
        joinedRoomIDs.insert(roomID)
        if let firstCommunityIdx = rooms.firstIndex(where: { $0.kind == .community }) {
            rooms.insert(newRoom, at: firstCommunityIdx)
        } else {
            rooms.append(newRoom)
        }
        saveToDisk()

        // Push to Supabase asynchronously
        if SupabaseSyncService.shared.isCloudActive, let session = KeychainStore.loadSession() {
            let channelRow = CloudChannelRow(
                id: roomID,
                userID: session.userID,
                title: title,
                description: description,
                icon: request.icon,
                kind: CommunityRoomKind.community.rawValue,
                isPrivate: request.isPrivate,
                activeNow: 1,
                totalMembers: 1,
                createdAt: now
            )
            let msgRow = CloudMessageRow(
                id: initialMessage.id,
                roomID: roomID,
                userID: session.userID,
                authorUsername: authorHandle,
                text: welcomeText,
                ritualID: nil,
                ritualTitle: nil,
                isPinned: true,
                createdAt: now
            )
            Task.detached(priority: .userInitiated) {
                try? await SupabaseClient.shared.upsert(table: "community_channels", payload: channelRow, onConflict: "id")
                try? await SupabaseClient.shared.upsert(table: "community_messages", payload: msgRow, onConflict: "id")
            }
        }

        return .allowed
    }

    // MARK: - Join / Leave

    func setJoined(_ joined: Bool, for roomID: UUID) {
        if joined {
            joinedRoomIDs.insert(roomID)
        } else {
            joinedRoomIDs.remove(roomID)
        }
        saveToDisk()
    }

    // MARK: - Send Message

    @discardableResult
    func sendMessage(in roomID: UUID, rawText: String, currentUser: AppUser) -> (result: ModerationResult, message: CommunityMessage?) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (ModerationResult(isAllowed: false, warningMessage: nil), nil)
        }

        let moderation = ContentModerationService.validate(trimmed)
        guard moderation.isAllowed else {
            return (moderation, nil)
        }

        let authorHandle = Self.formattedHandle(from: currentUser)
        let sessionUserID = KeychainStore.loadSession()?.userID ?? currentUser.id
        let now = Date()

        let msg = CommunityMessage(
            id: UUID(),
            userID: sessionUserID,
            author: authorHandle,
            text: trimmed,
            ritualLink: nil,
            isCurrentUser: true,
            isPinned: false,
            createdAt: now
        )

        var current = roomMessages[roomID] ?? []
        current.append(msg)
        roomMessages[roomID] = current
        joinedRoomIDs.insert(roomID)
        saveToDisk()

        if SupabaseSyncService.shared.isCloudActive, let session = KeychainStore.loadSession() {
            let row = CloudMessageRow(
                id: msg.id,
                roomID: roomID,
                userID: session.userID,
                authorUsername: authorHandle,
                text: trimmed,
                ritualID: nil,
                ritualTitle: nil,
                isPinned: false,
                createdAt: now
            )
            Task.detached(priority: .userInitiated) {
                try? await SupabaseClient.shared.upsert(table: "community_messages", payload: row, onConflict: "id")
            }
        }

        return (.allowed, msg)
    }

    // MARK: - Real-Time Sync Lifecycle

    func startChannelsLiveSync() {
        stopChannelsLiveSync()
        channelsPollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.refreshRoomsFromCloud()
                try? await Task.sleep(nanoseconds: 3_500_000_000)
            }
        }
    }

    func stopChannelsLiveSync() {
        channelsPollTask?.cancel()
        channelsPollTask = nil
    }

    func startChatLiveSync(roomID: UUID) {
        stopChatLiveSync()
        activeChatRoomID = roomID
        connectRealtimeSocket(for: roomID)

        chatPollTask = Task { [weak self] in
            while let self, !Task.isCancelled {
                await self.refreshMessagesFromCloud(roomID: roomID)
                try? await Task.sleep(nanoseconds: 1_800_000_000)
            }
        }
    }

    func stopChatLiveSync() {
        activeChatRoomID = nil
        chatPollTask?.cancel()
        chatPollTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        realtimeTask?.cancel(with: .normalClosure, reason: nil)
        realtimeTask = nil
        isRealtimeConnected = false
    }

    func refreshRoomsFromCloud() async {
        guard SupabaseSyncService.shared.isCloudActive else { return }
        guard let remote: [CloudChannelRow] = try? await SupabaseClient.shared.select(
            table: "community_channels",
            query: "order=created_at.desc&select=*"
        ), !remote.isEmpty else {
            return
        }

        let existingMap = Dictionary(uniqueKeysWithValues: rooms.map { ($0.id, $0) })
        var merged: [CommunityRoom] = []
        var seen = Set<UUID>()

        for row in remote {
            seen.insert(row.id)
            let kind = CommunityRoomKind(rawValue: row.kind) ?? .community
            let existing = existingMap[row.id]
            let msgs = roomMessages[row.id] ?? existing?.messages ?? []
            merged.append(
                CommunityRoom(
                    id: row.id,
                    title: row.title,
                    description: row.description,
                    icon: row.icon,
                    kind: kind,
                    activeNow: row.activeNow ?? existing?.activeNow ?? 1,
                    totalMembers: row.totalMembers ?? existing?.totalMembers ?? 1,
                    unreadCount: existing?.unreadCount ?? 0,
                    messages: msgs,
                    createdAt: row.createdAt ?? existing?.createdAt ?? Date()
                )
            )
        }

        // Preserve any local-only rooms created while offline
        for local in rooms where !seen.contains(local.id) {
            merged.append(local)
        }

        // Put official defaults cleanly followed by community rooms (newest first)
        let official = merged.filter { $0.kind == .official }.sorted { $0.title < $1.title }
        let custom = merged.filter { $0.kind == .community }.sorted { $0.createdAt > $1.createdAt }
        let ordered = official + custom
        if ordered != rooms {
            rooms = ordered
            saveToDisk()
        }
    }

    func refreshMessagesFromCloud(roomID: UUID) async {
        guard SupabaseSyncService.shared.isCloudActive else { return }
        guard let remote: [CloudMessageRow] = try? await SupabaseClient.shared.select(
            table: "community_messages",
            query: "room_id=eq.\(roomID.uuidString)&order=created_at.asc&select=*"
        ) else {
            return
        }

        let currentSessionID = KeychainStore.loadSession()?.userID
        let existing = roomMessages[roomID] ?? []
        let remoteIDs = Set(remote.map(\.id))

        var merged: [CommunityMessage] = remote.map { row in
            let link: RitualLink? = {
                if let rid = row.ritualID, let rTitle = row.ritualTitle {
                    return RitualLink(ritualID: rid, title: rTitle)
                }
                return nil
            }()
            let isMine = (row.userID != nil && row.userID == currentSessionID)
            return CommunityMessage(
                id: row.id,
                userID: row.userID,
                author: row.authorUsername,
                text: row.text,
                ritualLink: link,
                isCurrentUser: isMine,
                isPinned: row.isPinned ?? false,
                createdAt: row.createdAt ?? Date()
            )
        }

        // Keep seeded starter messages if remote room has no messages yet, or pending optimistic local sends
        if merged.isEmpty {
            merged = existing
        } else {
            for local in existing where !remoteIDs.contains(local.id) {
                // Keep seed starter messages & unsent optimistic messages cleanly
                if local.userID == nil || Date().timeIntervalSince(local.createdAt) < 8 {
                    merged.append(local)
                }
            }
            merged.sort { $0.createdAt < $1.createdAt }
        }

        if merged != roomMessages[roomID] {
            roomMessages[roomID] = merged
            saveToDisk()
        }
    }

    // MARK: - Supabase Realtime WebSocket Listener

    private func connectRealtimeSocket(for roomID: UUID) {
        guard SupabaseSyncService.shared.isCloudActive,
              let baseURL = SupabaseConfig.baseURL,
              let host = baseURL.host,
              let session = KeychainStore.loadSession() else {
            return
        }

        let wsURLString = "wss://\(host)/realtime/v1/websocket?apikey=\(SupabaseConfig.anonKey)&vsn=1.0.0"
        guard let wsURL = URL(string: wsURLString) else { return }

        let task = URLSession.shared.webSocketTask(with: wsURL)
        self.realtimeTask = task
        task.resume()
        isRealtimeConnected = true

        let topic = "realtime:public:community_messages:room_id=eq.\(roomID.uuidString)"
        let joinPayload: [String: Any] = [
            "topic": topic,
            "event": "phx_join",
            "payload": [
                "config": [
                    "postgres_changes": [
                        [
                            "event": "INSERT",
                            "schema": "public",
                            "table": "community_messages",
                            "filter": "room_id=eq.\(roomID.uuidString)"
                        ]
                    ]
                ],
                "access_token": session.accessToken
            ],
            "ref": "1"
        ]

        if let data = try? JSONSerialization.data(withJSONObject: joinPayload),
           let jsonString = String(data: data, encoding: .utf8) {
            task.send(.string(jsonString)) { _ in }
        }

        // Phoenix heartbeat every 25s
        heartbeatTask = Task { [weak self, weak task] in
            while let task, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                guard !Task.isCancelled else { break }
                let hb = #"{"topic":"phoenix","event":"heartbeat","payload":{},"ref":"hb"}"#
                task.send(.string(hb)) { _ in }
                if self == nil { break }
            }
        }

        listenOnSocket(task: task, roomID: roomID)
    }

    private func listenOnSocket(task: URLSessionWebSocketTask, roomID: UUID) {
        task.receive { [weak self] result in
            guard let self else { return }
            switch result {
            case .success:
                Task { @MainActor in
                    await self.refreshMessagesFromCloud(roomID: roomID)
                    if self.activeChatRoomID == roomID {
                        self.listenOnSocket(task: task, roomID: roomID)
                    }
                }
            case .failure:
                Task { @MainActor in
                    self.isRealtimeConnected = false
                }
            }
        }
    }

    // MARK: - Helpers & Persistence

    private static func formattedHandle(from user: AppUser) -> String {
        let trimmed = user.username.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed.hasPrefix("@") ? trimmed : "@\(trimmed)"
        }
        let fallback = user.displayName.lowercased().replacingOccurrences(of: " ", with: "_")
        return "@\(fallback.isEmpty ? "brewer" : fallback)"
    }

    private static func makeSeedRooms() -> [CommunityRoom] {
        let featured = AppDataStore.shared.featuredRitual
        return [
            CommunityRoom(
                id: defaultRoomDailyID,
                title: "Daily Extraction Chat",
                description: "Your everyday morning coffee check-in and brew tweaks.",
                icon: "cup.and.saucer.fill",
                kind: .official,
                activeNow: 14,
                totalMembers: 320,
                unreadCount: 2,
                messages: [
                    CommunityMessage(author: "@lina_roaster", text: "Morning brew done. Any V60 tweaks for cleaner sweetness?", ritualLink: nil, isCurrentUser: false, createdAt: Date().addingTimeInterval(-3600)),
                    CommunityMessage(author: "@marcus_brews", text: "Try a slightly finer grind and 93°C water on this ritual.", ritualLink: RitualLink(ritualID: featured.id, title: featured.title), isCurrentUser: false, createdAt: Date().addingTimeInterval(-1800))
                ]
            ),
            CommunityRoom(
                id: defaultRoomOriginID,
                title: "Origin & Terroir",
                description: "Geishas, Indian estates, and farm discussions.",
                icon: "globe.americas.fill",
                kind: .official,
                activeNow: 9,
                totalMembers: 180,
                unreadCount: 0,
                messages: [
                    CommunityMessage(author: "@eliza_origin", text: "Chikmagalur & Ethiopian washed lots are expressing vibrant jasmine this season.", ritualLink: nil, isCurrentUser: false, createdAt: Date().addingTimeInterval(-5400))
                ]
            ),
            CommunityRoom(
                id: defaultRoomPairingID,
                title: "Artisanal Food Pairings",
                description: "Coffee harmonies with pastries, dark chocolate, and Indian snacks.",
                icon: "fork.knife",
                kind: .community,
                activeNow: 11,
                totalMembers: 142,
                unreadCount: 0,
                messages: [
                    CommunityMessage(author: "@elena_pairings", text: "Filter Kaapi with hot medu vada or a warm butter croissant is unbeatable.", ritualLink: RitualLink(ritualID: featured.id, title: featured.title), isCurrentUser: false, createdAt: Date().addingTimeInterval(-7200))
                ]
            )
        ]
    }

    private func saveToDisk() {
        let snapshot = ChannelsCacheSnapshot(
            rooms: rooms,
            joinedRoomIDs: Array(joinedRoomIDs),
            roomMessages: roomMessages
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(snapshot) {
            try? data.write(to: archiveURL, options: .atomic)
        }
    }

    private static func loadFromDisk(at url: URL) -> ChannelsCacheSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ChannelsCacheSnapshot.self, from: data)
    }
}
