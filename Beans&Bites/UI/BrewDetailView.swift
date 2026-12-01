//
//  BrewDetailView.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

struct BrewDetailView: View {
    @ObservedObject private var store = AppDataStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showBrewFlow = false

    let ritualID: UUID

    private let bgTop = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(Color(hex: "1A110A"))
            : UIColor(Color(hex: "F3E9DD"))
    })
    private let bgBottom = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(Color(hex: "130D08"))
            : UIColor(Color(hex: "EDE0D3"))
    })
    private let surfaceLevel1 = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(Color(hex: "231811"))
            : UIColor(Color(hex: "E9D8C8"))
    })
    private let surfaceLevel3 = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(Color(hex: "1F1510"))
            : UIColor(Color(hex: "F4E6D9"))
    })
    private let warmBorder = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(white: 1, alpha: 0.12)
            : UIColor(Color(hex: "D8C1AE"))
    })
    private let deepMocha = Color(uiColor: UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(Color(hex: "D19046"))
            : UIColor(Color(hex: "7A4E2B"))
    })

    private var ritual: BrewRitual? {
        let official = store.curatedRituals + store.trendingRituals + [store.featuredRitual]
        let community = store.communityPosts.map(\.ritual)
        return (official + community).first { $0.id == ritualID }
    }

    var body: some View {
        Group {
            if let ritual {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 18) {
                        topBar(ritual)
                        heroBanner(ritual)
                        specsCard(ritual)
                        instructionsSection(ritual)
                        flavorPairingCard(ritual)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .safeAreaInset(edge: .bottom) {
                    startBrewStickyBar(ritual)
                }
                .sheet(isPresented: $showBrewFlow) {
                    BrewFlowView(ritual: ritual)
                }
                .background(
                    LinearGradient(
                        colors: [bgTop, bgBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()
                )
            } else {
                ContentUnavailableView("Recipe not found", systemImage: "exclamationmark.triangle")
            }
        }
        .navigationBarHidden(true)
        .toolbar(.hidden, for: .tabBar)
    }

    private func topBar(_ ritual: BrewRitual) -> some View {
        HStack {
            circleButton("chevron.left") { dismiss() }

            Spacer()

            HStack(spacing: 10) {
                circleButton(ritual.isSaved ? "heart.fill" : "heart") {
                    store.toggleSave(ritualID: ritual.id)
                }
            }
        }
    }

    private func heroBanner(_ ritual: BrewRitual) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let uiImg = UIImage.recipeImage(named: ritual.imageName) {
                Image(uiImage: uiImg)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 220)
                    .frame(maxWidth: .infinity)
                    .overlay(
                        LinearGradient(
                            colors: [Color.black.opacity(0.1), Color.black.opacity(0.78)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            } else {
                LinearGradient(
                    colors: [Color(hex: "3D2314"), Color(hex: "1E110A")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(height: 200)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(methodLabel(ritual.method).uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(CoffeeTheme.accentWarmGold)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.45))
                    .clipShape(Capsule())

                Text(ritual.title)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)

                Text(description(for: ritual))
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.85))
                    .lineLimit(2)
            }
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(warmBorder, lineWidth: 1)
        )
        .shadow(color: CoffeeTheme.shadow.opacity(0.2), radius: 12, x: 0, y: 6)
    }

    private func specsCard(_ ritual: BrewRitual) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Brew Specs")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(CoffeeTheme.textPrimary)

                Spacer()

                Text("\(ritual.metrics.ratioText) · \(grindTitle(for: ritual))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(deepMocha)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(surfaceLevel3)
                    .clipShape(Capsule())
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                metricPill("Coffee Dose", "\(Int(ritual.metrics.doseGrams))g")
                metricPill("Water", "\(ritual.metrics.waterMilliliters)ml")
                metricPill("Target Time", TimeFormatting.mmss(from: ritual.metrics.targetTimeSeconds))
                metricPill("Water Temp", "\(ritual.metrics.temperatureCelsius)°C")
            }
        }
        .padding(16)
        .brewCard(cornerRadius: 22, fill: surfaceLevel1, border: warmBorder)
    }

    private func instructionsSection(_ ritual: BrewRitual) -> some View {
        let steps = displaySteps(for: ritual)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Steps")
                .font(.headline.weight(.bold))
                .foregroundStyle(CoffeeTheme.textPrimary)

            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    let duration = max(1, step.endSecond - step.startSecond)
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(CoffeeTheme.accentPrimary))

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(step.title)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CoffeeTheme.textPrimary)
                                Spacer()
                                Text("\(duration)s")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(CoffeeTheme.accentPrimary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(surfaceLevel1)
                                    .clipShape(Capsule())
                            }

                            Text(step.details)
                                .font(.caption)
                                .foregroundStyle(CoffeeTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 12)

                    if index < steps.count - 1 {
                        Divider().padding(.leading, 36)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .brewCard(cornerRadius: 22, fill: surfaceLevel3, border: warmBorder)
        }
    }

    private func flavorPairingCard(_ ritual: BrewRitual) -> some View {
        let tags = ritual.bean.notes.prefix(4).map { $0.rawValue.capitalized }

        return VStack(alignment: .leading, spacing: 10) {
            Text("Flavor Pairing")
                .font(.title3.weight(.semibold))
                .foregroundStyle(CoffeeTheme.textPrimary)

            if tags.isEmpty {
                Text("Balanced, smooth, and easy to pair with pastries or light desserts.")
                    .font(.subheadline)
                    .foregroundStyle(CoffeeTheme.textSecondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                    ForEach(tags, id: \.self) { tag in
                        Text(tag)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(CoffeeTheme.cardAlt)
                            .clipShape(Capsule())
                    }
                }
            }

            Text(pairingText(for: ritual))
                .font(.subheadline)
                .foregroundStyle(CoffeeTheme.textSecondary)
        }
        .padding(16)
        .brewCard(cornerRadius: 30, fill: surfaceLevel1, border: warmBorder)
    }

    private func circleButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline.weight(.semibold))
                .foregroundStyle(CoffeeTheme.textPrimary)
                .frame(width: 42, height: 42)
                .background(CoffeeTheme.card)
                .clipShape(Circle())
                .overlay(Circle().stroke(CoffeeTheme.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func metricPill(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(CoffeeTheme.textSecondary)
            Text(value)
                .font(.headline.weight(.semibold))
                .foregroundStyle(CoffeeTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(surfaceLevel3)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(warmBorder.opacity(0.7), lineWidth: 1)
        )
    }

    private func methodLabel(_ method: BrewMethod) -> String {
        switch method {
        case .pourOver: return "Pour Over"
        case .aeropress: return "AeroPress"
        case .frenchPress: return "French Press"
        case .coldBrew: return "Cold Brew"
        case .espresso: return "Espresso"
        case .v60: return "V60"
        case .latte: return "Latte"
        case .flatWhite: return "Flat White"
        }
    }

    private func description(for ritual: BrewRitual) -> String {
        let subtitle = ritual.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if !subtitle.isEmpty {
            return subtitle
        }

        let notes = ritual.bean.notes.prefix(3).map { $0.rawValue.capitalized }.joined(separator: ", ")
        let noteText = notes.isEmpty ? "smooth balance" : notes.lowercased()
        return "A calm cup with \(noteText), brewed at \(ritual.metrics.ratioText)."
    }

    private func displaySteps(for ritual: BrewRitual) -> [BrewStep] {
        if !ritual.steps.isEmpty {
            return ritual.steps
        }

        let total = max(120, ritual.metrics.targetTimeSeconds)
        let firstSplit = max(25, Int(Double(total) * 0.22))
        let secondSplit = max(firstSplit + 25, Int(Double(total) * 0.62))

        switch ritual.method {
        case .v60, .pourOver:
            return [
                BrewStep(order: 1, title: "Bloom", details: "Wet the coffee evenly and let it open up.", startSecond: 0, endSecond: firstSplit),
                BrewStep(order: 2, title: "Main Pour", details: "Pour in steady circles to keep the flow smooth.", startSecond: firstSplit, endSecond: secondSplit),
                BrewStep(order: 3, title: "Finish", details: "Let the coffee settle and drip through fully.", startSecond: secondSplit, endSecond: total)
            ]
        case .espresso:
            return [
                BrewStep(order: 1, title: "Prepare", details: "Fill and level the coffee before brewing.", startSecond: 0, endSecond: 12),
                BrewStep(order: 2, title: "Brew", details: "Start the shot and stop at your target time.", startSecond: 12, endSecond: total)
            ]
        case .coldBrew:
            return [
                BrewStep(order: 1, title: "Combine", details: "Mix coffee and water until fully saturated.", startSecond: 0, endSecond: 30),
                BrewStep(order: 2, title: "Steep", details: "Let it rest slowly to build smooth flavor.", startSecond: 30, endSecond: total - 30),
                BrewStep(order: 3, title: "Filter", details: "Filter and pour into a clean cup.", startSecond: total - 30, endSecond: total)
            ]
        default:
            return [
                BrewStep(order: 1, title: "Prepare", details: "Set your coffee amount and water heat.", startSecond: 0, endSecond: firstSplit),
                BrewStep(order: 2, title: "Brew", details: "Follow a steady flow for consistent flavor.", startSecond: firstSplit, endSecond: secondSplit),
                BrewStep(order: 3, title: "Serve", details: "Finish the brew and enjoy while warm.", startSecond: secondSplit, endSecond: total)
            ]
        }
    }

    private func grindTitle(for ritual: BrewRitual) -> String {
        switch ritual.metrics.grindSize {
        case .extraFine: return "Extra Fine"
        case .fine: return "Fine"
        case .mediumFine: return "Medium Fine"
        case .medium: return "Medium"
        case .mediumCoarse: return "Medium Coarse"
        case .coarse: return "Coarse"
        }
    }

    private func pairingText(for ritual: BrewRitual) -> String {
        if let pairing = ritual.pairing {
            return "Best with \(pairing.name) for a softer, sweeter sip."
        }
        return "Pairs beautifully with pastries or mild desserts."
    }

    private func startBrewStickyBar(_ ritual: BrewRitual) -> some View {
        VStack(spacing: 0) {
            Divider().opacity(0.4)
            Button {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.prepare()
                generator.impactOccurred()
                showBrewFlow = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "play.fill")
                        .font(.subheadline.weight(.bold))
                    Text("Start Guided Brew")
                        .font(.headline.weight(.bold))
                    Spacer()
                    Text(TimeFormatting.mmss(from: ritual.metrics.targetTimeSeconds))
                        .font(.subheadline.weight(.semibold))
                        .opacity(0.9)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.vertical, 15)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "D19046"), Color(hex: "A35E24")],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .shadow(color: CoffeeTheme.accentPrimary.opacity(0.32), radius: 8, x: 0, y: 4)
            }
            .buttonStyle(.bounce)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .background(.ultraThinMaterial)
    }

}

private extension View {
    func brewCard(cornerRadius: CGFloat, fill: Color, border: Color) -> some View {
        self
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(border, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.08), radius: 12, x: 0, y: 6)
    }
}
