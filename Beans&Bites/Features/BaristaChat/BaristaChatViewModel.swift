//
//  BaristaChatViewModel.swift
//  Beans&Bites
//

import Foundation
import Combine
import SwiftData

@MainActor
final class BaristaChatViewModel: ObservableObject {
    @Published private(set) var messages: [BaristaChatMessage] = []
    @Published var draftText: String = ""
    @Published private(set) var isTyping: Bool = false

    private let store = AppDataStore.shared
    private var lastRecommendedRitual: BrewRitual?
    private var lastMethod: BrewMethod?

    init() {
        resetConversation()
    }

    func resetConversation() {
        lastRecommendedRitual = nil
        lastMethod = nil
        let name = store.profile.user.displayName.components(separatedBy: " ").first ?? "there"
        messages = [
            BaristaChatMessage(
                sender: .assistant,
                text: "Hey \(name)! Pick a quick topic below or ask me anything — recipe picks, water ratios, bean cellar ideas, or fixing bitter/sour cups.",
                followUpPrompts: [
                    "Easy morning pour-over",
                    "18g coffee water ratio",
                    "Use beans from my cellar"
                ]
            )
        ]
    }

    func send(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isTyping else { return }

        draftText = ""
        messages.append(BaristaChatMessage(sender: .user, text: trimmed))
        isTyping = true

        Task {
            try? await Task.sleep(nanoseconds: 360_000_000)
            let reply = buildReply(for: trimmed)
            isTyping = false
            messages.append(reply)
        }
    }

    // MARK: - Context-Aware On-Device Barista Engine
    private func buildReply(for query: String) -> BaristaChatMessage {
        let q = query.lowercased()
        let allRituals = uniqueRituals(store.curatedRituals + store.trendingRituals + [store.featuredRitual] + store.communityPosts.map(\.ritual))
        let cellarBeans = fetchCellarBeans()

        // 1. Ratio / Dose Calculator (e.g. "20g coffee", "2 cups", "water ratio")
        if matchesAny(q, ["ratio", "grams", "gram", "dose", "how much water", "cups", "cup of coffee"]) || extractGrams(from: q) != nil {
            return ratioCalculatorReply(query: q, allRituals: allRituals)
        }

        // 2. Dial-In / Taste Troubleshooting
        if matchesAny(q, ["bitter", "harsh", "burnt", "ashy", "over-extract", "sour", "acidic", "tart", "under-extract", "watery", "weak", "thin", "channeling", "too fast", "too slow", "fix"]) {
            return troubleshootingReply(query: q)
        }

        // 3. Bean Cellar Query
        if matchesAny(q, ["cellar", "my bean", "my bag", "stash", "roast date", "fresh", "what beans", "inventory"]) {
            return cellarReply(beans: cellarBeans, allRituals: allRituals)
        }

        // 4. Contextual Follow-Up on Previously Recommended Recipe (pairing, steps, grind, stronger/lighter)
        if let active = lastRecommendedRitual {
            if matchesAny(q, ["pair", "snack", "food", "pastry", "bite", "eat"]) {
                let pairingName = active.pairing?.name ?? "warm butter croissant or almond biscotti"
                let note: String
                if let pairing = active.pairing {
                    note = "It's a \(pairing.category.lowercased()) bite that brings out \(pairing.accentFlavor.rawValue.lowercased()) notes."
                } else {
                    note = "Soft pastry sweetness balances roasted caramel notes cleanly."
                }
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "For **\(active.title)**, try pairing with **\(pairingName)**. \(note)",
                    followUpPrompts: ["Show brew steps", "Try a different brew", "Water ratio for this"]
                )
            }

            if matchesAny(q, ["step", "how do i", "guide", "brew it", "instructions", "how long"]) {
                let stepsText = active.steps.prefix(3).enumerated().map { idx, step in
                    "\(idx + 1). **\(step.title)** — \(step.details)"
                }.joined(separator: "\n")
                let fallback = "Use \(Int(active.metrics.doseGrams))g coffee with \(active.metrics.waterMilliliters)ml water at \(active.metrics.temperatureCelsius)°C for \(active.totalBrewTimeText)."
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "Here's your quick guide for **\(active.title)** (\(active.totalBrewTimeText)):\n\n\(stepsText.isEmpty ? fallback : stepsText)",
                    recommendedRitual: active,
                    followUpPrompts: ["What snack pairs well?", "What if it tastes bitter?", "Make it stronger"]
                )
            }

            if matchesAny(q, ["stronger", "bolder", "more caffeine", "richer"]) {
                let newDose = Int(active.metrics.doseGrams) + 2
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "To make **\(active.title)** richer without turning bitter, bump your coffee dose from \(Int(active.metrics.doseGrams))g to **\(newDose)g** (keep water at \(active.metrics.waterMilliliters)ml) or grind one click finer.",
                    recommendedRitual: active,
                    followUpPrompts: ["Switch to Espresso", "What snack pairs well?"]
                )
            }
        }

        // 5. Brew History / Palate Summary
        if matchesAny(q, ["history", "my taste", "palate", "stats", "usually brew", "favorite"]) {
            return historyInsightsReply(allRituals: allRituals)
        }

        // 6. Food Pairing General
        if matchesAny(q, ["pair", "snack", "pastry", "croissant", "breakfast", "dessert"]) {
            let pick = allRituals.first(where: { $0.pairing != nil }) ?? store.featuredRitual
            lastRecommendedRitual = pick
            lastMethod = pick.method
            let pairing = pick.pairing?.name ?? "Almond Croissant"
            return BaristaChatMessage(
                sender: .assistant,
                text: "A great match right now is **\(pick.title)** alongside **\(pairing)** — smooth, balanced, and easy to enjoy.",
                recommendedRitual: pick,
                followUpPrompts: ["Show brew steps", "Give me an iced option", "Calculate ratio for 2 cups"]
            )
        }

        // 7. Recipe / Mood / Method / Flavor Matching
        if let matched = matchRitual(for: q, rituals: allRituals) {
            lastRecommendedRitual = matched
            lastMethod = matched.method
            let intro: String
            if matchesAny(q, ["new", "beginner", "easy", "first", "simple", "start"]) {
                intro = "If you're brewing for the first time, start with **\(matched.title)**. Just **\(Int(matched.metrics.doseGrams))g coffee** + **\(matched.metrics.waterMilliliters)ml hot water**, ready in **\(matched.totalBrewTimeText)**."
            } else {
                intro = "Here's a great fit: **\(matched.title)** (\(matched.method.rawValue.capitalized), \(matched.roast.rawValue.capitalized) roast) — brewed at \(matched.metrics.ratioText) in \(matched.totalBrewTimeText)."
            }

            return BaristaChatMessage(
                sender: .assistant,
                text: intro,
                recommendedRitual: matched,
                followUpPrompts: ["Show brew steps", "Make it stronger", "Snack pairing"]
            )
        }

        // 8. Friendly Catch-All
        let fallback = store.featuredRitual
        lastRecommendedRitual = fallback
        return BaristaChatMessage(
            sender: .assistant,
            text: "I can help pick a recipe, calculate coffee-to-water ratios, check your Bean Cellar, or troubleshoot sour/bitter cups. Here's today's approachable favorite if you want to start right away:",
            recommendedRitual: fallback,
            followUpPrompts: ["18g water ratio", "Fix bitter coffee", "Use my cellar beans"]
        )
    }

    // MARK: - Specialized Helpers
    private func ratioCalculatorReply(query: String, allRituals: [BrewRitual]) -> BaristaChatMessage {
        let method = detectedMethod(in: query) ?? lastMethod ?? lastRecommendedRitual?.method ?? .v60
        let ratioMultiplier: Double
        let methodName: String

        switch method {
        case .espresso:
            ratioMultiplier = 2.0
            methodName = "Espresso (1:2)"
        case .coldBrew:
            ratioMultiplier = 8.0
            methodName = "Cold Brew (1:8)"
        case .aeropress:
            ratioMultiplier = 15.0
            methodName = "AeroPress (1:15)"
        case .frenchPress:
            ratioMultiplier = 15.0
            methodName = "French Press (1:15)"
        default:
            ratioMultiplier = 16.0
            methodName = "Pour Over / V60 (1:16)"
        }

        let dose: Int
        if let parsed = extractGrams(from: query) {
            dose = max(5, min(200, parsed))
        } else if let cups = extractCups(from: query) {
            dose = max(12, min(120, cups * 15))
        } else {
            dose = 18
        }

        let water = Int(round(Double(dose) * ratioMultiplier))
        let linked = allRituals.first(where: { $0.method == method }) ?? lastRecommendedRitual

        return BaristaChatMessage(
            sender: .assistant,
            text: "For **\(methodName)** with **\(dose)g** of coffee, pour **\(water)ml** of water.\n• Light/clean cup: \(Int(round(Double(dose) * (ratioMultiplier + 1))))ml\n• Richer cup: \(Int(round(Double(dose) * max(1.5, ratioMultiplier - 1))))ml",
            recommendedRitual: linked,
            followUpPrompts: ["Brew with \(dose)g now", "What grind size?", "Fix sour or bitter"]
        )
    }

    private func troubleshootingReply(query: String) -> BaristaChatMessage {
        if matchesAny(query, ["sour", "acidic", "tart", "under", "fast", "watery", "weak", "thin"]) {
            return BaristaChatMessage(
                sender: .assistant,
                text: "A **sour or watery** cup usually means **under-extraction** (water passed through too fast):\n1. **Grind slightly finer** (like table salt instead of coarse sand).\n2. **Use hotter water** (93–96°C / right off the boil).\n3. **Swirl or extend bloom** to 40 seconds so all grounds wet evenly.",
                followUpPrompts: ["What if it's bitter instead?", "18g water ratio", "Recommend a sweet brew"]
            )
        }

        return BaristaChatMessage(
            sender: .assistant,
            text: "A **bitter or dry** cup usually means **over-extraction**:\n1. **Grind slightly coarser** so water flows cleanly.\n2. **Drop water temp slightly** (~90–92°C, especially for medium-dark roasts).\n3. **Shorten brew time** by 15–20 seconds or pour more gently.",
            followUpPrompts: ["What if it tastes sour?", "Easy sweet recipe", "Check my cellar beans"]
        )
    }

    private func cellarReply(beans: [CoffeeBeanEntity], allRituals: [BrewRitual]) -> BaristaChatMessage {
        guard let bean = beans.first else {
            let pick = store.featuredRitual
            lastRecommendedRitual = pick
            return BaristaChatMessage(
                sender: .assistant,
                text: "Your Bean Cellar doesn't have any bags scanned yet — open **Bean Cellar** from Home or Profile to scan a coffee bag with your camera! Meanwhile, here's a great all-rounder:",
                recommendedRitual: pick,
                followUpPrompts: ["Beginner-friendly recipe", "18g water ratio"]
            )
        }

        let matched = allRituals.first(where: { $0.roast == bean.roastLevel }) ?? store.featuredRitual
        lastRecommendedRitual = matched
        lastMethod = matched.method

        let notes = bean.flavorNotes.isEmpty ? "balanced roast notes" : bean.flavorNotes.prefix(3).joined(separator: ", ")
        return BaristaChatMessage(
            sender: .assistant,
            text: "You have **\(bean.name)** (\(bean.origin), \(bean.roastLevel.rawValue.capitalized) roast · **\(bean.freshnessStage)**, \(Int(bean.remainingGrams))g left) featuring \(notes). It pairs great with **\(matched.title)**!",
            recommendedRitual: matched,
            followUpPrompts: ["Show brew steps", "Water ratio for this", "Snack pairing"]
        )
    }

    private func historyInsightsReply(allRituals: [BrewRitual]) -> BaristaChatMessage {
        let count = store.profile.brewHistory.count
        if count == 0 {
            let pick = store.featuredRitual
            lastRecommendedRitual = pick
            return BaristaChatMessage(
                sender: .assistant,
                text: "You haven't logged a brew yet! Start **\(pick.title)** and rate how it tastes at the end — your Taste Radar will update automatically.",
                recommendedRitual: pick,
                followUpPrompts: ["Show brew steps", "Beginner tips"]
            )
        }

        let methodCounts = Dictionary(grouping: store.profile.brewHistory, by: \.method).mapValues(\.count)
        let favMethod = methodCounts.max { $0.value < $1.value }?.key ?? .v60
        let avg = Double(store.profile.brewHistory.map(\.rating).reduce(0, +)) / Double(count)
        let pick = allRituals.first(where: { $0.method == favMethod }) ?? store.featuredRitual
        lastRecommendedRitual = pick

        return BaristaChatMessage(
            sender: .assistant,
            text: "You've logged **\(count) brew\(count == 1 ? "" : "s")** (average rating **\(String(format: "%.1f", avg))★**), mostly using **\(favMethod.rawValue.capitalized)**. Want another cup in that style?",
            recommendedRitual: pick,
            followUpPrompts: ["Try something iced", "Use beans from cellar", "Snack pairing"]
        )
    }

    private func matchRitual(for query: String, rituals: [BrewRitual]) -> BrewRitual? {
        if let method = detectedMethod(in: query) {
            if let found = rituals.first(where: { $0.method == method }) {
                return found
            }
        }
        if matchesAny(query, ["iced", "cold", "refreshing", "summer"]) {
            return rituals.first(where: { $0.method == .coldBrew || $0.title.lowercased().contains("iced") })
        }
        if matchesAny(query, ["chocolate", "bold", "dark", "intense", "strong"]) {
            return rituals.first(where: { $0.bean.notes.contains(.chocolate) || $0.roast == .dark || $0.roast == .mediumDark })
        }
        if matchesAny(query, ["citrus", "bright", "fruity", "berry", "floral", "light"]) {
            return rituals.first(where: { $0.bean.notes.contains(.citrus) || $0.bean.notes.contains(.berry) || $0.bean.notes.contains(.floral) || $0.roast == .light })
        }
        if matchesAny(query, ["milk", "creamy", "latte", "cozy", "sweet", "caramel", "nutty"]) {
            return rituals.first(where: { $0.method == .latte || $0.method == .flatWhite || $0.bean.notes.contains(.caramel) || $0.bean.notes.contains(.nutty) })
        }
        if matchesAny(query, ["new", "beginner", "easy", "first", "simple", "morning", "calm"]) {
            return rituals.first(where: { $0.level == .beginner }) ?? store.featuredRitual
        }
        return store.featuredRitual
    }

    private func detectedMethod(in query: String) -> BrewMethod? {
        if query.contains("espresso") { return .espresso }
        if query.contains("v60") { return .v60 }
        if query.contains("pour over") || query.contains("pourover") { return .pourOver }
        if query.contains("aeropress") || query.contains("aero press") { return .aeropress }
        if query.contains("french press") { return .frenchPress }
        if query.contains("cold brew") || query.contains("iced") { return .coldBrew }
        if query.contains("latte") { return .latte }
        if query.contains("flat white") { return .flatWhite }
        return nil
    }

    private func fetchCellarBeans() -> [CoffeeBeanEntity] {
        let descriptor = FetchDescriptor<CoffeeBeanEntity>(
            sortBy: [SortDescriptor(\.addedAt, order: .reverse)]
        )
        let fetched = (try? CoffeeModelContainer.shared.mainContext.fetch(descriptor)) ?? []
        return fetched.sorted { $0.isFavorite && !$1.isFavorite }
    }

    private func uniqueRituals(_ rituals: [BrewRitual]) -> [BrewRitual] {
        var seen = Set<UUID>()
        return rituals.filter { seen.insert($0.id).inserted }
    }

    private func matchesAny(_ text: String, _ keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private func extractGrams(from text: String) -> Int? {
        let pattern = #"(\d{1,3})\s*g(?:rams?)?\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }

    private func extractCups(from text: String) -> Int? {
        let pattern = #"(\d{1,2})\s*cups?\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[range])
    }
}
