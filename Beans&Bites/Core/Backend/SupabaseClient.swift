//
//  SupabaseClient.swift
//  Beans&Bites
//
//  Zero-dependency Swift URLSession client for Supabase Auth, PostgREST, and Storage.
//

import Foundation

enum SupabaseError: LocalizedError {
    case notConfigured
    case notAuthenticated
    case invalidURL
    case confirmationRequired(String)
    case serverError(String)
    case decodingError(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Cloud backend is not configured yet. Add your Supabase URL and Anon Key in SupabaseConfig.swift."
        case .notAuthenticated:
            return "Please sign in to sync with your cloud account."
        case .invalidURL:
            return "Invalid Supabase project URL."
        case .confirmationRequired(let message):
            return message
        case .serverError(let message):
            return message
        case .decodingError(let message):
            return "Failed to parse server response: \(message)"
        }
    }
}

private struct SupabaseAuthResponse: Decodable {
    struct UserObject: Decodable {
        let id: UUID
        let email: String?
    }

    let accessToken: String?
    let refreshToken: String?
    let expiresIn: Double?
    let user: UserObject?
    let id: UUID?
    let email: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
        case id
        case email
    }
}

private struct SupabaseAPIErrorPayload: Decodable {
    let message: String?
    let msg: String?
    let errorDescription: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case message
        case msg
        case errorDescription = "error_description"
        case error
    }

    var bestMessage: String {
        errorDescription ?? message ?? msg ?? error ?? "Unexpected server error."
    }
}

actor SupabaseClient {
    static let shared = SupabaseClient()

    private let urlSession: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.urlSession = URLSession(configuration: config)

        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            let withFraction = ISO8601DateFormatter()
            withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFraction.date(from: string) {
                return date
            }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            if let date = standard.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ISO8601 date: \(string)")
        }
        self.decoder = dec
    }

    // MARK: - Auth

    func signUp(email: String, password: String, fullName: String, username: String) async throws -> CloudSessionTokens {
        let body: [String: Any] = [
            "email": email,
            "password": password,
            "data": [
                "full_name": fullName,
                "username": username
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let responseData = try await performRawRequest(
            path: "/auth/v1/signup",
            method: "POST",
            body: data,
            bearerToken: nil
        )

        let decoded = try decoder.decode(SupabaseAuthResponse.self, from: responseData)
        guard let accessToken = decoded.accessToken,
              let refreshToken = decoded.refreshToken,
              let userID = decoded.user?.id ?? decoded.id else {
            throw SupabaseError.confirmationRequired(
                "Account created! Check your email inbox to confirm, or disable Confirm Email in Supabase Auth settings, then Sign In."
            )
        }

        let tokens = CloudSessionTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            userID: userID,
            email: decoded.user?.email ?? decoded.email ?? email,
            expiresAt: Date().addingTimeInterval(decoded.expiresIn ?? 3600)
        )
        KeychainStore.saveSession(tokens)
        return tokens
    }

    func signIn(email: String, password: String) async throws -> CloudSessionTokens {
        let body: [String: String] = [
            "email": email,
            "password": password
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let responseData = try await performRawRequest(
            path: "/auth/v1/token?grant_type=password",
            method: "POST",
            body: data,
            bearerToken: nil
        )

        let decoded = try decoder.decode(SupabaseAuthResponse.self, from: responseData)
        guard let accessToken = decoded.accessToken,
              let refreshToken = decoded.refreshToken,
              let userID = decoded.user?.id ?? decoded.id else {
            throw SupabaseError.serverError("Invalid authentication payload from Supabase.")
        }

        let tokens = CloudSessionTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            userID: userID,
            email: decoded.user?.email ?? email,
            expiresAt: Date().addingTimeInterval(decoded.expiresIn ?? 3600)
        )
        KeychainStore.saveSession(tokens)
        return tokens
    }

    func sendPasswordReset(email: String) async throws {
        let body = ["email": email]
        let data = try JSONSerialization.data(withJSONObject: body)
        _ = try await performRawRequest(
            path: "/auth/v1/recover?redirect_to=beansbites%3A%2F%2Freset-password",
            method: "POST",
            body: data,
            bearerToken: nil
        )
    }

    func verifyRecoveryOTP(email: String, token: String) async throws -> String {
        let body: [String: String] = [
            "email": email,
            "token": token,
            "type": "recovery"
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        let responseData = try await performRawRequest(
            path: "/auth/v1/verify",
            method: "POST",
            body: data,
            bearerToken: nil
        )
        let decoded = try decoder.decode(SupabaseAuthResponse.self, from: responseData)
        guard let accessToken = decoded.accessToken else {
            throw SupabaseError.serverError("Invalid or expired recovery code.")
        }
        return accessToken
    }

    func updateUserPassword(newPassword: String, accessToken: String) async throws {
        let body = ["password": newPassword]
        let data = try JSONSerialization.data(withJSONObject: body)
        _ = try await performRawRequest(
            path: "/auth/v1/user",
            method: "PUT",
            body: data,
            bearerToken: accessToken
        )
    }

    func validSession() async throws -> CloudSessionTokens {
        guard var current = KeychainStore.loadSession() else {
            throw SupabaseError.notAuthenticated
        }
        if !current.isExpiredOrExpiringSoon {
            return current
        }

        let body = ["refresh_token": current.refreshToken]
        let data = try JSONSerialization.data(withJSONObject: body)
        let responseData = try await performRawRequest(
            path: "/auth/v1/token?grant_type=refresh_token",
            method: "POST",
            body: data,
            bearerToken: nil
        )
        let decoded = try decoder.decode(SupabaseAuthResponse.self, from: responseData)
        guard let accessToken = decoded.accessToken,
              let refreshToken = decoded.refreshToken else {
            throw SupabaseError.notAuthenticated
        }

        current = CloudSessionTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            userID: decoded.user?.id ?? current.userID,
            email: decoded.user?.email ?? current.email,
            expiresAt: Date().addingTimeInterval(decoded.expiresIn ?? 3600)
        )
        KeychainStore.saveSession(current)
        return current
    }

    // MARK: - PostgREST Table Operations

    func select<T: Decodable>(
        table: String,
        query: String
    ) async throws -> [T] {
        let session = try await validSession()
        let path = "/rest/v1/\(table)?\(query)"
        let data = try await performRawRequest(
            path: path,
            method: "GET",
            body: nil,
            bearerToken: session.accessToken
        )
        do {
            return try decoder.decode([T].self, from: data)
        } catch {
            throw SupabaseError.decodingError(error.localizedDescription)
        }
    }

    func upsert<T: Encodable>(
        table: String,
        payload: T,
        onConflict: String? = nil
    ) async throws {
        let session = try await validSession()
        let body = try encoder.encode(payload)
        var path = "/rest/v1/\(table)"
        if let onConflict, !onConflict.isEmpty {
            path += "?on_conflict=\(onConflict)"
        }
        _ = try await performRawRequest(
            path: path,
            method: "POST",
            body: body,
            bearerToken: session.accessToken,
            extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
        )
    }

    func patch<T: Encodable>(
        table: String,
        query: String,
        payload: T
    ) async throws {
        let session = try await validSession()
        let body = try encoder.encode(payload)
        _ = try await performRawRequest(
            path: "/rest/v1/\(table)?\(query)",
            method: "PATCH",
            body: body,
            bearerToken: session.accessToken,
            extraHeaders: ["Prefer": "return=minimal"]
        )
    }

    func delete(table: String, query: String) async throws {
        let session = try await validSession()
        _ = try await performRawRequest(
            path: "/rest/v1/\(table)?\(query)",
            method: "DELETE",
            body: nil,
            bearerToken: session.accessToken
        )
    }

    // MARK: - Supabase Storage (coffee-media bucket)

    func uploadJPEG(_ data: Data, objectPath: String) async throws -> URL {
        let session = try await validSession()
        guard let baseURL = SupabaseConfig.baseURL else {
            throw SupabaseError.notConfigured
        }
        let cleanPath = objectPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let uploadPath = "/storage/v1/object/coffee-media/\(cleanPath)"
        _ = try await performRawRequest(
            path: uploadPath,
            method: "POST",
            body: data,
            bearerToken: session.accessToken,
            contentType: "image/jpeg",
            extraHeaders: ["x-upsert": "true"]
        )

        guard let publicURL = URL(string: "\(baseURL.absoluteString)/storage/v1/object/public/coffee-media/\(cleanPath)") else {
            throw SupabaseError.invalidURL
        }
        return publicURL
    }

    func downloadData(from url: URL) async throws -> Data {
        let (data, response) = try await urlSession.data(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw SupabaseError.serverError("Could not download media file.")
        }
        return data
    }

    // MARK: - Internal Transport

    private func performRawRequest(
        path: String,
        method: String,
        body: Data?,
        bearerToken: String?,
        contentType: String = "application/json",
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        guard let baseURL = SupabaseConfig.baseURL else {
            throw SupabaseError.notConfigured
        }
        guard let url = URL(string: "\(baseURL.absoluteString)\(path)") else {
            throw SupabaseError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.setValue(SupabaseConfig.anonKey, forHTTPHeaderField: "apikey")
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if let bearerToken, !bearerToken.isEmpty {
            request.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        } else if SupabaseConfig.anonKey.hasPrefix("eyJ") {
            request.setValue("Bearer \(SupabaseConfig.anonKey)", forHTTPHeaderField: "Authorization")
        }

        for (header, value) in extraHeaders {
            request.setValue(value, forHTTPHeaderField: header)
        }

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseError.serverError("No response from server.")
        }

        guard (200...299).contains(http.statusCode) else {
            if let apiError = try? decoder.decode(SupabaseAPIErrorPayload.self, from: data) {
                throw SupabaseError.serverError(apiError.bestMessage)
            }
            let rawText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw SupabaseError.serverError(rawText)
        }

        return data
    }
}
