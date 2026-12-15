//
//  BaristaChatViewModel.swift
//  Beans&Bites
//
//  Context-aware conversational Barista AI assistant powered by weighted
//  multi-attribute ritual scoring, Bean Cellar inventory awareness, and
//  sensory extraction troubleshooting.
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
                text: "Hey \(name)! I'm your Barista AI. Tell me what you're craving — something chocolatey, iced and sweet, a study boost, water ratios, or how to fix a bitter cup.",
                followUpPrompts: [
                    "Something chocolatey & cozy",
                    "I only drink instant coffee",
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
            try? await Task.sleep(nanoseconds: 520_000_000)
            let reply = buildReply(for: trimmed)
            isTyping = false
            messages.append(reply)
        }
    }

    // MARK: - Context-Aware Barista AI Engine
    private func buildReply(for query: String) -> BaristaChatMessage {
        let q = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let allRituals = uniqueRituals(
            store.curatedRituals + store.trendingRituals + [store.featuredRitual] + store.communityPosts.map(\.ritual)
        )
        let cellarBeans = fetchCellarBeans()

        // 1. Everyday Conversational Small-Talk (greetings, identity, how are you, thanks)
        if let smallTalk = conversationalSmallTalkReply(for: q) {
            return smallTalk
        }

        // 2. Beginner Transition from Instant Coffee (Nescafe / Bru / Desi)
        if matchesAny(q, ["instant", "nescafe", "bru", "no machine", "no equipment", "no grinder", "without machine"]) {
            let desiPick = allRituals.first {
                $0.title.lowercased().contains("pheti") || $0.title.lowercased().contains("kaapi")
            } ?? store.featuredRitual
            lastRecommendedRitual = desiPick
            lastMethod = desiPick.method
            return BaristaChatMessage(
                sender: .assistant,
                text: "Coming from instant coffee (like Nescafé), the best switch is something creamy and familiar rather than sharp black coffee. I matched **\(desiPick.title)** because it gives rich café body without sourness — and needs zero espresso machine!",
                recommendedRitual: desiPick,
                followUpPrompts: ["Show brew steps", "Something chocolatey", "What snack pairs well?"]
            )
        }

        // 3. Ratio / Dose Calculator
        if matchesAny(q, ["ratio", "grams", "gram", "how much water", "cups", "cup of coffee"]) || extractGrams(from: q) != nil {
            return ratioCalculatorReply(query: q, allRituals: allRituals)
        }

        // 4. Dial-In / Taste Troubleshooting
        if matchesAny(q, ["bitter", "harsh", "burnt", "ashy", "over-extract", "sour", "acidic", "tart", "under-extract", "watery", "weak", "thin", "channeling", "too fast", "too slow", "fix", "taste bad"])
            && !matchesAny(q, ["not bitter", "no bitter", "less bitter", "without bitter"]) {
            return troubleshootingReply(query: q)
        }

        // 5. Bean Cellar Query
        if matchesAny(q, ["cellar", "my bean", "my bag", "stash", "roast date", "fresh", "what beans", "inventory"]) {
            return cellarReply(beans: cellarBeans, allRituals: allRituals)
        }

        // 6. Contextual Follow-Up on Active Recommendation
        if let active = lastRecommendedRitual {
            if matchesAny(q, ["pair", "snack", "food", "pastry", "bite", "eat", "with it", "with this"]) {
                let pairingName = active.pairing?.name ?? "Dark Chocolate Brownie or Almond Biscotti"
                let note = active.pairing.map {
                    "It's a \($0.category.lowercased()) pairing that brings out \($0.accentFlavor.rawValue.lowercased()) undertones in the cup."
                } ?? "Soft sweetness rounds out roasted cocoa bitterness effortlessly."
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "For **\(active.title)**, my top pairing pick is **\(pairingName)**. \(note)",
                    recommendedRitual: active,
                    followUpPrompts: ["Show brew steps", "Try another vibe", "Water ratio for this"]
                )
            }

            if matchesAny(q, ["step", "how do i", "guide", "brew it", "instructions", "how long", "recipe steps"]) {
                let stepsText = active.steps.prefix(4).enumerated().map { idx, step in
                    "\(idx + 1). **\(step.title)** — \(step.details)"
                }.joined(separator: "\n")
                let fallback = "Use \(Int(active.metrics.doseGrams))g coffee with \(active.metrics.waterMilliliters)ml water at \(active.metrics.temperatureCelsius)°C for \(active.totalBrewTimeText)."
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "Here's your step-by-step plan for **\(active.title)** (\(active.totalBrewTimeText)):\n\n\(stepsText.isEmpty ? fallback : stepsText)",
                    recommendedRitual: active,
                    followUpPrompts: ["What snack pairs well?", "Make it stronger", "What if it tastes bitter?"]
                )
            }

            if matchesAny(q, ["stronger", "bolder", "more caffeine", "richer", "strong"]) && !matchesAny(q, ["want", "recommend", "craving", "need"]) {
                let newDose = Int(active.metrics.doseGrams) + 2
                return BaristaChatMessage(
                    sender: .assistant,
                    text: "To boost body in **\(active.title)** without turning harsh, raise your coffee dose from \(Int(active.metrics.doseGrams))g to **\(newDose)g** while keeping water at \(active.metrics.waterMilliliters)ml.",
                    recommendedRitual: active,
                    followUpPrompts: ["Switch to Espresso", "What snack pairs well?"]
                )
            }
        }

        // 7. Brew History / Palate Summary
        if matchesAny(q, ["history", "my taste", "palate", "stats", "usually brew", "favorite", "radar"]) {
            return historyInsightsReply(allRituals: allRituals)
        }

        // 8. Multi-Attribute Weighted AI Craving & Mood Matching (handles chocolately, cozy, sleepy, iced, fruity, etc.)
        if let scored = scoreBestRitual(for: q, rituals: allRituals, cellarBeans: cellarBeans) {
            lastRecommendedRitual = scored.ritual
            lastMethod = scored.ritual.method

            let pairingLine = scored.ritual.pairing.map { " Pair it with **\($0.name)**!" } ?? ""
            let replyText = """
            \(scored.leadLine) My top match is **\(scored.ritual.title)** (\(scored.ritual.method.rawValue.capitalized), \(scored.ritual.totalBrewTimeText)).

            **Why it fits:** \(scored.reasoning)\(pairingLine)
            """
            return BaristaChatMessage(
                sender: .assistant,
                text: replyText,
                recommendedRitual: scored.ritual,
                followUpPrompts: ["Show brew steps", "What snack pairs well?", "Water ratio for this"]
            )
        }

        // 9. Food Pairing General
        if matchesAny(q, ["pair", "snack", "pastry", "croissant", "breakfast", "dessert", "sweet"]) {
            let pick = allRituals.first(where: { $0.pairing != nil }) ?? store.featuredRitual
            lastRecommendedRitual = pick
            lastMethod = pick.method
            let pairing = pick.pairing?.name ?? "Warm Butter Croissant"
            return BaristaChatMessage(
                sender: .assistant,
                text: "For a café-style treat, try **\(pick.title)** alongside **\(pairing)** — the sweetness balances roasted notes beautifully.",
                recommendedRitual: pick,
                followUpPrompts: ["Show brew steps", "Something chocolatey", "Give me an iced option"]
            )
        }

        // 10. Friendly Smart AI Fallback for unexpected normal texts
        let fallback = store.featuredRitual
        lastRecommendedRitual = fallback
        return BaristaChatMessage(
            sender: .assistant,
            text: "Got it! Based on what you asked, I'm here to help you find the right cup. Tell me a **flavor vibe** (like *chocolatey*, *fruity*, or *creamy iced*), a **mood** (*sleepy*, *study focus*, *rainy evening*), or ask any **ratio/taste question** — or start with today's spotlight:",
            recommendedRitual: fallback,
            followUpPrompts: ["Something chocolatey", "I feel sleepy", "Give me an iced brew", "18g water ratio"]
        )
    }

    // MARK: - Conversational AI Small Talk

    private func conversationalSmallTalkReply(for q: String) -> BaristaChatMessage? {
        let userName = store.profile.user.displayName.components(separatedBy: " ").first ?? "friend"
        let words = q.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }

        if matchesAny(q, ["who are you", "why ai", "are you ai", "what can you do", "how do you work", "help me"]) {
            return BaristaChatMessage(
                sender: .assistant,
                text: "I'm your **Beans & Bites Barista AI** ☕ I analyze your cravings, mood, roast levels, Bean Cellar freshness, and SCA palate history across our **23 curated recipes** to recommend the ideal extraction — plus calculate ratios and fix sour or bitter brews offline in milliseconds.",
                followUpPrompts: ["Something chocolatey & cozy", "Check my cellar beans", "Fix bitter coffee"]
            )
        }

        if matchesAny(q, ["how are you", "how r u", "hows it going", "how's it going", "what's up", "whats up"]) {
            return BaristaChatMessage(
                sender: .assistant,
                text: "Doing great and already warmed up the kettle, \(userName)! What kind of cup are you in the mood for today — chocolatey & cozy, crisp & iced, or strong study fuel?",
                followUpPrompts: ["Something chocolatey", "Iced & refreshing", "Need study energy"]
            )
        }

        if matchesAny(q, ["thank", "thx", "ty", "awesome", "amazing", "love it", "perfect", "bye", "good night"]) && words.count <= 6 {
            return BaristaChatMessage(
                sender: .assistant,
                text: "Anytime, \(userName)! Enjoy your cup — drop back in if you want to dial in your next brew or pair a snack.",
                followUpPrompts: ["Another recipe", "Check my taste radar"]
            )
        }

        let greetings: Set<String> = ["hi", "hii", "hiii", "hello", "hey", "heyy", "namaste", "yo", "hola", "morning", "evening"]
        if words.count <= 3 && (words.contains(where: { greetings.contains($0) }) || q.hasPrefix("good morning") || q.hasPrefix("good afternoon") || q.hasPrefix("good evening")) {
            return BaristaChatMessage(
                sender: .assistant,
                text: "Hey \(userName)! Good to see you. Tell me how you're feeling or what flavor sounds good right now — like *\"something chocolatey\"*, *\"chilled iced latte\"*, or *\"need energy for studying\"*.",
                followUpPrompts: ["Something chocolatey", "Need energy for studying", "I'm a beginner"]
            )
        }

        return nil
    }

    // MARK: - Weighted Multi-Attribute Scoring Engine

    private struct ScoredRecommendation {
        let ritual: BrewRitual
        let leadLine: String
        let reasoning: String
    }

    private func scoreBestRitual(
        for query: String,
        rituals: [BrewRitual],
        cellarBeans: [CoffeeBeanEntity]
    ) -> ScoredRecommendation? {
        let wantsChocolately = matchesAny(query, ["chocolat", "choco", "cocoa", "mocha", "fudge", "brownie", "nutella", "hazelnut", "nutty", "dessert"])
        let wantsMilkyCozy = matchesAny(query, ["milk", "creamy", "latte", "flat white", "cozy", "comfort", "sweet", "caramel", "velvet", "rain", "winter", "not bitter", "less bitter", "no bitter", "smooth", "mild"])
        let wantsIced = matchesAny(query, ["iced", "ice", "cold", "chill", "chilled", "summer", "refresh", "kulfi", "tonic", "float"])
        let wantsFruityFloral = matchesAny(query, ["fruit", "fruity", "berry", "citrus", "floral", "jasmine", "peach", "bright", "tea", "tangy", "light roast"])
        let wantsEnergyBold = matchesAny(query, ["sleepy", "tired", "exhausted", "study", "exam", "focus", "energy", "wake", "gym", "bold", "dark", "intense", "strong", "kick"])
        let wantsBeginner = matchesAny(query, ["new", "beginner", "easy", "first", "simple", "calm", "morning"])
        let explicitMethod = detectedMethod(in: query)

        let hasAnyIntent = wantsChocolately || wantsMilkyCozy || wantsIced || wantsFruityFloral || wantsEnergyBold || wantsBeginner || explicitMethod != nil
        guard hasAnyIntent else { return nil }

        var bestRitual: BrewRitual?
        var bestScore = -1.0

        for ritual in rituals {
            var score = 0.0
            let titleLower = ritual.title.lowercased()
            let subLower = ritual.subtitle.lowercased()
            let notes = ritual.bean.notes

            if let explicitMethod {
                score += (ritual.method == explicitMethod) ? 8.0 : 0.0
            }
            if wantsChocolately {
                if notes.contains(.chocolate) || notes.contains(.cocoa) { score += 5.0 }
                if notes.contains(.nutty) || notes.contains(.caramel) { score += 2.5 }
                if ritual.roast == .medium || ritual.roast == .mediumDark { score += 2.0 }
                if titleLower.contains("choco") || titleLower.contains("mocha") || titleLower.contains("velvet") || subLower.contains("chocolate") || subLower.contains("cocoa") {
                    score += 3.5
                }
            }
            if wantsMilkyCozy {
                if ritual.method == .latte || ritual.method == .flatWhite { score += 4.5 }
                if notes.contains(.caramel) || notes.contains(.chocolate) || notes.contains(.nutty) { score += 2.5 }
                if ritual.roast == .medium { score += 1.5 }
            }
            if wantsIced {
                if ritual.method == .coldBrew || titleLower.contains("iced") || titleLower.contains("kulfi") || titleLower.contains("shakerato") || titleLower.contains("tonic") {
                    score += 6.0
                }
            }
            if wantsFruityFloral {
                if notes.contains(.citrus) || notes.contains(.berry) || notes.contains(.floral) || notes.contains(.stoneFruit) { score += 5.0 }
                if ritual.roast == .light { score += 2.0 }
            }
            if wantsEnergyBold {
                if ritual.method == .espresso || ritual.roast == .dark || ritual.roast == .mediumDark { score += 4.5 }
                if titleLower.contains("kaapi") || titleLower.contains("espresso") || titleLower.contains("turkish") { score += 2.0 }
            }
            if wantsBeginner {
                if ritual.level == .beginner { score += 3.5 }
            }
            // Small boost if it matches a bean roast in their Bean Cellar
            if cellarBeans.contains(where: { $0.roastLevel == ritual.roast }) {
                score += 1.0
            }

            if score > bestScore {
                bestScore = score
                bestRitual = ritual
            }
        }

        let pick = bestRitual ?? store.featuredRitual
        let notesText = pick.bean.notes.prefix(2).map(\.rawValue).joined(separator: " & ")

        let leadLine: String
        let reasoning: String
        if wantsChocolately {
            leadLine = "Craving something rich and chocolatey? 🍫"
            reasoning = "I scored our catalogue for cocoa sweetness, roasted nut depth, and smooth \(pick.roast.rawValue) body (\(notesText.isEmpty ? "cocoa & caramel" : notesText)) brewed gently at \(pick.metrics.temperatureCelsius)°C."
        } else if wantsIced {
            leadLine = "Cooling down with something refreshing 🧊"
            reasoning = "Chilled extraction keeps natural caramel sweetness bright while cutting harsh bitterness."
        } else if wantsFruityFloral {
            leadLine = "Looking for vibrant, aromatic clarity 🌸"
            reasoning = "This \(pick.roast.rawValue) roast highlights crisp \(notesText.isEmpty ? "floral & citrus" : notesText) notes at a clean \(pick.metrics.ratioText) ratio."
        } else if wantsEnergyBold {
            leadLine = "Need a focused energy kick? ⚡️"
            reasoning = "Higher brew strength (\(pick.metrics.ratioText)) delivers a bold, syrupy cup to power through work or studying."
        } else if wantsMilkyCozy {
            leadLine = "Going for cozy and comforting ☕️"
            reasoning = "Smooth caramel-chocolate tones and balanced \(pick.metrics.temperatureCelsius)°C temperature keep this cup naturally sweet with zero harsh edge."
        } else {
            leadLine = "Here's what fits best right now:"
            reasoning = "\(pick.method.rawValue.capitalized) at \(pick.metrics.ratioText) ratio brings out \(notesText.isEmpty ? "balanced" : notesText) notes in \(pick.totalBrewTimeText)."
        }

        return ScoredRecommendation(ritual: pick, leadLine: leadLine, reasoning: reasoning)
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
            text: "For **\(methodName)** with **\(dose)g** of coffee, pour **\(water)ml** of water.\n• Lighter/cleaner cup: \(Int(round(Double(dose) * (ratioMultiplier + 1))))ml\n• Richer cup: \(Int(round(Double(dose) * max(1.5, ratioMultiplier - 1))))ml",
            recommendedRitual: linked,
            followUpPrompts: ["Brew with \(dose)g now", "What grind size?", "Fix sour or bitter"]
        )
    }

    private func troubleshootingReply(query: String) -> BaristaChatMessage {
        if matchesAny(query, ["sour", "acidic", "tart", "under", "fast", "watery", "weak", "thin"]) {
            return BaristaChatMessage(
                sender: .assistant,
                text: "A **sour or watery** cup means **under-extraction** (water ran through too fast):\n1. **Grind slightly finer** (like table salt instead of coarse sand).\n2. **Use hotter water** (93–96°C / just off the boil).\n3. **Extend bloom** to 40 seconds with a gentle swirl.",
                followUpPrompts: ["What if it's bitter instead?", "18g water ratio", "Something chocolatey"]
            )
        }

        return BaristaChatMessage(
            sender: .assistant,
            text: "A **bitter or harsh** cup means **over-extraction**:\n1. **Grind slightly coarser** so water flows cleanly.\n2. **Drop water temp slightly** (~90–92°C, especially for medium-dark roasts).\n3. **Shorten brew time** by 15–20 seconds.",
            followUpPrompts: ["What if it tastes sour?", "Something sweet & creamy", "Check my cellar beans"]
        )
    }

    private func cellarReply(beans: [CoffeeBeanEntity], allRituals: [BrewRitual]) -> BaristaChatMessage {
        guard let bean = beans.first else {
            let pick = store.featuredRitual
            lastRecommendedRitual = pick
            return BaristaChatMessage(
                sender: .assistant,
                text: "Your Bean Cellar doesn't have any bags scanned yet — open **Bean Cellar** from Today or Profile to scan a bag with Apple Vision! Meanwhile, here's a great all-rounder:",
                recommendedRitual: pick,
                followUpPrompts: ["Something chocolatey", "18g water ratio"]
            )
        }

        let matched = allRituals.first(where: { $0.roast == bean.roastLevel }) ?? store.featuredRitual
        lastRecommendedRitual = matched
        lastMethod = matched.method

        let notes = bean.flavorNotes.isEmpty ? "balanced roast notes" : bean.flavorNotes.prefix(3).joined(separator: ", ")
        return BaristaChatMessage(
            sender: .assistant,
            text: "Looking at your Bean Cellar, **\(bean.name)** (\(bean.origin), \(bean.roastLevel.rawValue.capitalized) roast · **\(bean.freshnessStage)**, \(Int(bean.remainingGrams))g left) has \(notes). I paired it with **\(matched.title)** so its natural sweetness shines!",
            recommendedRitual: matched,
            followUpPrompts: ["Show brew steps", "Water ratio for this", "What snack pairs well?"]
        )
    }

    private func historyInsightsReply(allRituals: [BrewRitual]) -> BaristaChatMessage {
        let count = store.profile.brewHistory.count
        if count == 0 {
            let pick = store.featuredRitual
            lastRecommendedRitual = pick
            return BaristaChatMessage(
                sender: .assistant,
                text: "You haven't logged a brew yet! Try **\(pick.title)** and rate how it tastes at the end — your 5-axis Taste Radar updates automatically.",
                recommendedRitual: pick,
                followUpPrompts: ["Show brew steps", "I'm a beginner"]
            )
        }

        let methodCounts = Dictionary(grouping: store.profile.brewHistory, by: \.method).mapValues(\.count)
        let favMethod = methodCounts.max { $0.value < $1.value }?.key ?? .v60
        let avg = Double(store.profile.brewHistory.map(\.rating).reduce(0, +)) / Double(count)
        let pick = allRituals.first(where: { $0.method == favMethod }) ?? store.featuredRitual
        lastRecommendedRitual = pick

        return BaristaChatMessage(
            sender: .assistant,
            text: "Checking your Taste Radar: you've logged **\(count) brew\(count == 1 ? "" : "s")** averaging **\(String(format: "%.1f", avg))★**, mostly with **\(favMethod.rawValue.capitalized)**. Want another cup in that style or something different?",
            recommendedRitual: pick,
            followUpPrompts: ["Try something iced", "Something chocolatey", "Use beans from cellar"]
        )
    }

    private func detectedMethod(in query: String) -> BrewMethod? {
        if query.contains("espresso") { return .espresso }
        if query.contains("v60") { return .v60 }
        if query.contains("pour over") || query.contains("pourover") { return .pourOver }
        if query.contains("aeropress") || query.contains("aero press") { return .aeropress }
        if query.contains("french press") { return .frenchPress }
        if query.contains("cold brew") { return .coldBrew }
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
