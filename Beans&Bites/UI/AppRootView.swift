//
//  AppRootView.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

struct AppRootView: View {
    @ObservedObject private var auth = AuthDataModel.shared

    private var requestedSnapshotScreen: String? {
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-SNAPSHOT_SCREEN"), idx + 1 < args.count {
            return args[idx + 1]
        }
        return UserDefaults.standard.string(forKey: "SNAPSHOT_SCREEN")
    }

    var body: some View {
        Group {
            if let screen = requestedSnapshotScreen {
                snapshotView(for: screen)
            } else if auth.session.status == .signedIn {
                MainTabView()
            } else {
                AuthFlowView()
            }
        }
        .onOpenURL { url in
            _ = auth.handleIncomingURL(url)
        }
        .sheet(
            isPresented: Binding(
                get: { auth.pendingRecoveryToken != nil },
                set: { isPresented in
                    if !isPresented {
                        auth.pendingRecoveryToken = nil
                    }
                }
            )
        ) {
            CompletePasswordResetSheet()
        }
    }

    @ViewBuilder
    private func snapshotView(for screen: String) -> some View {
        let store = AppDataStore.shared
        let ritual = store.curatedRituals.first ?? store.featuredRitual

        switch screen {
        case "fig5_1":
            AuthFlowView()
        case "fig5_2":
            OnboardingFlowView(onFinish: {})
        case "fig5_3":
            HomeScreenView()
        case "fig5_4":
            BaristaChatSheetView(onSelectRitual: { _ in })
        case "fig5_5":
            BrewScreenView()
        case "fig5_6":
            BrewFlowView(ritual: ritual)
        case "fig5_6_taste":
            BrewFlowView(ritual: ritual, initialStage: .tasteLog)
        case "fig5_7":
            BrewDetailView(ritualID: ritual.id)
        case "fig5_8":
            CoffeeBagScannerView()
        case "fig5_9":
            BeanCellarScreenView()
        case "fig5_10":
            DiscoverScreenView()
        case "fig5_11":
            CommunityScreenView()
        case "fig5_12":
            NewRitualPostView()
        case "fig5_13":
            ProfileScreenView()
        case "fig5_14":
            InsightsScreenView()
        case "fig5_15":
            SCAFlavorWheelHostSnapshotView()
        case "fig5_16":
            CreateRecipeFlowView()
        default:
            MainTabView()
        }
    }
}

private struct SCAFlavorWheelHostSnapshotView: View {
    @State private var notes: [String] = ["Blueberry", "Dark Chocolate", "Caramel"]

    var body: some View {
        NavigationStack {
            ZStack {
                CoffeeTheme.bgPrimary.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("SCA Flavour Wheel")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                        Text("Standardized sensory tasting categories and sub-notes from the Specialty Coffee Association.")
                            .font(.subheadline)
                            .foregroundStyle(CoffeeTheme.textSecondary)

                        SCAFlavorWheelPickerView(selectedNotes: $notes)
                            .padding(16)
                            .coffeeCard(cornerRadius: 24)
                    }
                    .padding(16)
                }
            }
            .navigationTitle("Flavour Wheel")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct MainTabView: View {
    @ObservedObject private var store = AppDataStore.shared
    @State private var selectedTab: MainTab = .home

    private let allowedTabs: Set<MainTab> = [.home, .brew, .community, .profile]

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeScreenView()
                .tag(MainTab.home)
                .tabItem {
                    Label("Today", systemImage: "sun.max.fill")
                }

            BrewScreenView()
                .tag(MainTab.brew)
                .tabItem {
                    Label("Brew", systemImage: "cup.and.saucer.fill")
                }

            CommunityScreenView()
                .tag(MainTab.community)
                .tabItem {
                    Label("Community", systemImage: "bubble.left.and.bubble.right.fill")
                }

            ProfileScreenView()
                .tag(MainTab.profile)
                .tabItem {
                    Label("Profile", systemImage: "person.crop.circle.fill")
                }
        }
        .tint(CoffeeTheme.accentPrimary)
        .onAppear {
            let initial = allowedTabs.contains(store.selectedTab) ? store.selectedTab : .home
            selectedTab = initial
            if store.selectedTab != initial {
                store.setSelectedTab(initial)
            }
        }
        .onChange(of: selectedTab) { _, newValue in
            if store.selectedTab != newValue {
                store.setSelectedTab(newValue)
            }
        }
        .onChange(of: store.selectedTab) { _, newValue in
            let safeValue = allowedTabs.contains(newValue) ? newValue : .home
            if selectedTab != safeValue {
                selectedTab = safeValue
            }
        }
    }
}

#Preview {
    AppRootView()
}

private struct CompletePasswordResetSheet: View {
    @ObservedObject private var auth = AuthDataModel.shared
    @Environment(\.dismiss) private var dismiss

    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var statusText: String?
    @State private var didSucceed = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Create New Password")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(CoffeeTheme.textPrimary)

                Text("Enter a new password for your Beans & Bites account.")
                    .font(.subheadline)
                    .foregroundStyle(CoffeeTheme.textSecondary)

                SecureField("New password (min 6 chars)", text: $newPassword)
                    .padding(14)
                    .background(CoffeeTheme.cardAlt)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                SecureField("Confirm new password", text: $confirmPassword)
                    .padding(14)
                    .background(CoffeeTheme.cardAlt)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                if let statusText {
                    Text(statusText)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(didSucceed ? CoffeeTheme.accentSuccess : Color.red)
                }

                Button {
                    guard newPassword == confirmPassword else {
                        statusText = "Passwords do not match."
                        return
                    }
                    Task {
                        let res = await auth.completeRecoveryWithToken(newPassword: newPassword)
                        didSucceed = res.success
                        statusText = res.message
                        if res.success {
                            try? await Task.sleep(nanoseconds: 1_200_000_000)
                            dismiss()
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if auth.isAuthenticating {
                            ProgressView().tint(.white)
                        }
                        Text(auth.isAuthenticating ? "Updating..." : "Update Password")
                    }
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .disabled(auth.isAuthenticating)

                Spacer()
            }
            .padding(24)
            .background(CoffeeTheme.bgPrimary.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationCornerRadius(28)
    }
}
