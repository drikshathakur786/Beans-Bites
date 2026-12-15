//
//  AuthModels.swift
//  Beans&Bites
//

import Foundation
import Combine
import SwiftUI

// MARK: - Data Models
struct SignInInput: Codable, Hashable {
    var email: String
    var password: String

    var isValid: Bool {
        let identifier = email.trimmingCharacters(in: .whitespacesAndNewlines)
        return identifier.count >= 3 && password.count >= 8
    }
}

struct SignUpInput: Codable, Hashable {
    var fullName: String
    var email: String
    var password: String

    var isValid: Bool {
        !fullName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && email.contains("@")
            && password.count >= 8
    }
}

struct PasswordResetInput: Codable, Hashable {
    var email: String

    var isValid: Bool {
        email.contains("@")
    }
}

enum AuthStatus: String, Codable {
    case signedOut
    case signedIn
}

struct AuthSession: Codable {
    var status: AuthStatus
    var userID: UUID?
    var lastSignedInAt: Date?
}

// MARK: - Data Model Manager
@MainActor
final class AuthDataModel: ObservableObject {

    static let shared = AuthDataModel()

    private let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    private let archiveURL: URL

    @Published private(set) var session: AuthSession
    @Published private(set) var isAuthenticating: Bool = false
    @Published var pendingRecoveryToken: String?
    @Published var recoveryBannerMessage: String?

    private init() {
        archiveURL = documentsDirectory
            .appendingPathComponent("auth_session")
            .appendingPathExtension("json")

        if let savedSession = Self.loadFromDisk(at: archiveURL) {
            session = savedSession
            if savedSession.status == .signedIn, let userID = savedSession.userID {
                UserDataModel.shared.restoreLoggedInUser(id: userID)
                if let user = UserDataModel.shared.getCurrentUser() {
                    AppDataStore.shared.syncWithUser(user)
                }
                if SupabaseConfig.isConfigured, KeychainStore.loadSession() != nil {
                    Task {
                        await SupabaseSyncService.shared.syncDownAll()
                    }
                }
            }
        } else {
            session = AuthSession(status: .signedOut, userID: nil, lastSignedInAt: nil)
            Self.saveToDisk(session, at: archiveURL)
        }
    }

    // MARK: - Auth Actions
    @discardableResult
    func signIn(input: SignInInput, using userDataModel: UserDataModel? = nil) -> Bool {
        guard input.isValid else { return false }
        let manager = userDataModel ?? UserDataModel.shared
        let success = manager.login(email: input.email, password: input.password)
        if success, let user = manager.getCurrentUser() {
            // If signing in as a different user than the current profile, clear previous user's data
            if AppDataStore.shared.profile.user.id != user.id {
                AppDataStore.shared.resetForNewUser()
                CoffeeModelContainer.clearAllEntities()
                UserDefaults.standard.removeObject(forKey: "brew_templates_v1")
                AppCoordinatorViewModel.shared.resetForNewUser()
                AppDomainDataModel.shared.reset()
            }
            session = AuthSession(status: .signedIn, userID: user.id, lastSignedInAt: Date())
            saveToDisk()
            AppDataStore.shared.syncWithUser(user)
        }
        return success
    }

    @discardableResult
    func signUp(
        input: SignUpInput,
        phoneNumber: String,
        username: String? = nil,
        favoriteBrewMethod: BrewMethod? = nil,
        level: Int = 1,
        bio: String? = nil,
        profilePic: String? = nil,
        role: UserRole = .brewer,
        location: String = "Unknown",
        gender: Gender = .others
    ) -> String? {
        guard input.isValid else { return nil }

        let cleanedUsername = (username ?? input.fullName)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "@", with: "")
            .replacingOccurrences(of: " ", with: "_")

        let user = User(
            id: UUID(),
            role: role,
            username: cleanedUsername,
            fullName: input.fullName,
            email: input.email,
            password: input.password,
            phoneNumber: phoneNumber,
            dateOfBirth: Date(),
            location: location,
            gender: gender,
            level: level,
            bio: bio,
            favoriteBrewMethod: favoriteBrewMethod,
            profilePic: profilePic
        )

        return UserDataModel.shared.startSignup(user: user)
    }

    func completeOTPVerification(_ otp: String) -> Bool {
        let success = UserDataModel.shared.verifyOTP(otp)
        if success {
            session = AuthSession(
                status: .signedIn,
                userID: UserDataModel.shared.getCurrentUser()?.id,
                lastSignedInAt: Date()
            )
            saveToDisk()
        }
        return success
    }

    func signOut(using userDataModel: UserDataModel? = nil) {
        let manager = userDataModel ?? UserDataModel.shared

        // 1. Clear all user-specific app data
        AppDataStore.shared.resetForNewUser()

        // 2. Clear SwiftData entities (brew sessions, coffee beans)
        CoffeeModelContainer.clearAllEntities()

        // 3. Clear brew templates stored in UserDefaults
        UserDefaults.standard.removeObject(forKey: "brew_templates_v1")

        // 4. Reset onboarding so the next user sees it
        AppCoordinatorViewModel.shared.resetForNewUser()

        // 5. Reset navigation state
        AppDomainDataModel.shared.reset()

        // 6. Clear Keychain tokens and mark user as logged out
        KeychainStore.clearSession()
        manager.logout()
        session = AuthSession(status: .signedOut, userID: nil, lastSignedInAt: nil)
        saveToDisk()
    }

    func signInAsync(input: SignInInput, allowDemoFallback: Bool = false) async -> (success: Bool, message: String?) {
        guard input.isValid else {
            return (false, "Enter your email and password.")
        }

        if allowDemoFallback || !SupabaseConfig.isConfigured {
            let ok = signIn(input: input)
            return (ok, ok ? nil : "Incorrect credentials. Please try again.")
        }

        isAuthenticating = true
        defer { isAuthenticating = false }

        do {
            let tokens = try await SupabaseClient.shared.signIn(
                email: input.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                password: input.password
            )

            if AppDataStore.shared.profile.user.id != tokens.userID {
                AppDataStore.shared.resetForNewUser()
                CoffeeModelContainer.clearAllEntities()
                UserDefaults.standard.removeObject(forKey: "brew_templates_v1")
                AppCoordinatorViewModel.shared.resetForNewUser()
                AppDomainDataModel.shared.reset()
            }

            let fallbackUser = User(
                id: tokens.userID,
                role: .brewer,
                username: tokens.email.components(separatedBy: "@").first ?? "barista",
                fullName: tokens.email.components(separatedBy: "@").first?.capitalized ?? "Specialty Brewer",
                email: tokens.email,
                password: "",
                phoneNumber: "",
                isPhoneVerified: true,
                dateOfBirth: Date(),
                location: "",
                gender: .others,
                level: 1,
                bio: "Specialty coffee enthusiast",
                favoriteBrewMethod: .pourOver,
                profilePic: "avatar_alex"
            )
            UserDataModel.shared.upsertCloudUser(fallbackUser)
            AppDataStore.shared.syncWithUser(fallbackUser)

            session = AuthSession(status: .signedIn, userID: tokens.userID, lastSignedInAt: Date())
            saveToDisk()

            await SupabaseSyncService.shared.syncDownAll()
            return (true, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func signUpCloud(
        email: String,
        password: String,
        username: String,
        fullName: String,
        favoriteMethod: BrewMethod,
        bio: String,
        flavors: [FlavorNote]
    ) async -> (success: Bool, message: String?) {
        guard SupabaseConfig.isConfigured else {
            return (false, SupabaseError.notConfigured.localizedDescription)
        }

        isAuthenticating = true
        defer { isAuthenticating = false }

        do {
            let tokens = try await SupabaseClient.shared.signUp(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                password: password,
                fullName: fullName,
                username: username
            )

            AppDataStore.shared.resetForNewUser()
            CoffeeModelContainer.clearAllEntities()
            UserDefaults.standard.removeObject(forKey: "brew_templates_v1")
            AppCoordinatorViewModel.shared.resetForNewUser()
            AppDomainDataModel.shared.reset()

            let cloudUser = User(
                id: tokens.userID,
                role: .brewer,
                username: username,
                fullName: fullName,
                email: tokens.email,
                password: "",
                phoneNumber: "",
                isPhoneVerified: true,
                dateOfBirth: Date(),
                location: "",
                gender: .others,
                level: 1,
                bio: bio,
                favoriteBrewMethod: favoriteMethod,
                profilePic: "avatar_alex"
            )
            UserDataModel.shared.upsertCloudUser(cloudUser)
            AppDataStore.shared.applySignupPersonalization(
                userID: tokens.userID,
                username: username,
                displayName: fullName,
                avatarName: "avatar_alex",
                preferredMethod: favoriteMethod,
                intent: bio,
                flavors: flavors
            )

            session = AuthSession(status: .signedIn, userID: tokens.userID, lastSignedInAt: Date())
            saveToDisk()

            await SupabaseSyncService.shared.syncDownAll()
            return (true, nil)
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func requestPasswordResetAsync(email: String) async -> (success: Bool, message: String) {
        let input = PasswordResetInput(email: email)
        guard input.isValid else {
            return (false, "Enter a valid email")
        }
        guard SupabaseConfig.isConfigured else {
            return (true, "If an account matches \(email), a reset link has been sent.")
        }

        isAuthenticating = true
        defer { isAuthenticating = false }

        do {
            try await SupabaseClient.shared.sendPasswordReset(
                email: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            )
            return (true, "Reset email sent! Open the link in your email on this device, or enter the 6-digit code below.")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    @discardableResult
    func handleIncomingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "beansbites" else { return false }

        var params: [String: String] = [:]
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems?.forEach { item in
                if let value = item.value {
                    params[item.name] = value
                }
            }
            if let fragment = components.fragment, !fragment.isEmpty {
                var fragComp = URLComponents()
                fragComp.percentEncodedQuery = fragment
                fragComp.queryItems?.forEach { item in
                    if let value = item.value {
                        params[item.name] = value
                    }
                }
            }
        }

        if let errorDesc = params["error_description"] ?? params["error"] {
            recoveryBannerMessage = errorDesc.replacingOccurrences(of: "+", with: " ")
            return false
        }

        if let accessToken = params["access_token"], !accessToken.isEmpty {
            pendingRecoveryToken = accessToken
            recoveryBannerMessage = nil
            return true
        }

        return false
    }

    func completeRecoveryWithToken(newPassword: String) async -> (success: Bool, message: String) {
        let trimmed = newPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 6 else {
            return (false, "Password must be at least 6 characters.")
        }
        guard let token = pendingRecoveryToken else {
            return (false, "Reset session expired. Request a new link.")
        }

        isAuthenticating = true
        defer { isAuthenticating = false }

        do {
            try await SupabaseClient.shared.updateUserPassword(newPassword: trimmed, accessToken: token)
            pendingRecoveryToken = nil
            recoveryBannerMessage = nil
            return (true, "Password updated! You can now sign in with your new password.")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func completeRecoveryWithOTP(email: String, code: String, newPassword: String) async -> (success: Bool, message: String) {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPassword = newPassword.trimmingCharacters(in: .whitespacesAndNewlines)

        guard PasswordResetInput(email: cleanEmail).isValid else {
            return (false, "Enter a valid email address.")
        }
        guard !cleanCode.isEmpty else {
            return (false, "Enter the recovery code from your email.")
        }
        guard cleanPassword.count >= 6 else {
            return (false, "New password must be at least 6 characters.")
        }

        isAuthenticating = true
        defer { isAuthenticating = false }

        do {
            let token = try await SupabaseClient.shared.verifyRecoveryOTP(email: cleanEmail, token: cleanCode)
            try await SupabaseClient.shared.updateUserPassword(newPassword: cleanPassword, accessToken: token)
            return (true, "Password updated! Tap Back to Sign In and use your new password.")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    func requestPasswordReset(input: PasswordResetInput) -> Bool {
        input.isValid
    }

    // MARK: - Persistence
    private func loadFromDisk() -> AuthSession? {
        Self.loadFromDisk(at: archiveURL)
    }

    private func saveToDisk() {
        Self.saveToDisk(session, at: archiveURL)
    }

    private static func loadFromDisk(at url: URL) -> AuthSession? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(AuthSession.self, from: data)
    }

    private static func saveToDisk(_ session: AuthSession, at url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(session) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
