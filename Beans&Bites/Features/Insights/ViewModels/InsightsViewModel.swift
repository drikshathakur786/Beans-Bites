//
//  InsightsViewModel.swift
//  Beans&Bites
//

import Foundation
import Combine
import SwiftData

@MainActor
final class InsightsViewModel: ObservableObject {
    struct FlavorPoint: Identifiable {
        var id: String { label }
        let label: String
        let value: Double
    }

    @Published private(set) var mostUsedMethod: BrewMethod = .espresso
    @Published private(set) var preferredRoast: RoastLevel = .medium
    @Published private(set) var weeklyBrewCount: Int = 0
    @Published private(set) var palateLevelTitle: String = "Explorer"
    @Published private(set) var consistencyInsight: String = "Log a few guided brews to unlock personalized extraction and palate consistency trends."
    @Published private(set) var flavorRadar: [FlavorPoint] = []

    private let store = AppDataStore.shared

    init() {
        reload()
    }

    func reload() {
        let logs = store.profile.brewHistory
        weeklyBrewCount = logs.filter { Calendar.current.isDate($0.brewedAt, equalTo: Date(), toGranularity: .weekOfYear) }.count

        let methodCounts = Dictionary(grouping: logs, by: \.method).mapValues(\.count)
        mostUsedMethod = methodCounts.max { $0.value < $1.value }?.key ?? store.activeBrewMethod

        let roastCounts = Dictionary(grouping: logs, by: \.roast).mapValues(\.count)
        preferredRoast = roastCounts.max { $0.value < $1.value }?.key ?? .medium

        let totalBrews = logs.count
        switch totalBrews {
        case 0...2: palateLevelTitle = "Explorer"
        case 3...7: palateLevelTitle = "Artisan"
        case 8...14: palateLevelTitle = "Sommelier"
        default: palateLevelTitle = "Master"
        }

        // Read actual sensory taste ratings from SwiftData when available
        let descriptor = FetchDescriptor<BrewSessionEntity>(
            sortBy: [SortDescriptor(\.brewedAt, order: .reverse)]
        )
        let entities = (try? CoffeeModelContainer.shared.mainContext.fetch(descriptor)) ?? []

        if !entities.isEmpty {
            let recent = Array(entities.prefix(10))
            let count = Double(recent.count)
            let avgAcidity = recent.map(\.acidity).reduce(0, +) / count
            let avgSweetness = recent.map(\.sweetness).reduce(0, +) / count
            let avgBody = recent.map(\.body).reduce(0, +) / count
            let avgClarity = max(1.0, min(5.0, 5.5 - (recent.map(\.bitterness).reduce(0, +) / count) * 0.5))
            let avgAftertaste = recent.map { Double($0.rating) }.reduce(0, +) / count

            flavorRadar = [
                FlavorPoint(label: "Acidity", value: min(5, max(1, avgAcidity))),
                FlavorPoint(label: "Sweetness", value: min(5, max(1, avgSweetness))),
                FlavorPoint(label: "Body", value: min(5, max(1, avgBody))),
                FlavorPoint(label: "Clarity", value: min(5, max(1, avgClarity))),
                FlavorPoint(label: "Aftertaste", value: min(5, max(1, avgAftertaste)))
            ]
        } else {
            let sample = logs.prefix(8)
            let avgRating = sample.isEmpty ? 3.2 : Double(sample.map(\.rating).reduce(0, +)) / Double(sample.count)
            flavorRadar = [
                FlavorPoint(label: "Acidity", value: min(5, avgRating + 0.3)),
                FlavorPoint(label: "Sweetness", value: min(5, avgRating + 0.2)),
                FlavorPoint(label: "Body", value: min(5, avgRating + 0.1)),
                FlavorPoint(label: "Clarity", value: min(5, avgRating + 0.25)),
                FlavorPoint(label: "Aftertaste", value: min(5, avgRating))
            ]
        }

        if totalBrews == 0 {
            consistencyInsight = "Complete your first guided brew and sensory log to build your personal palate signature."
        } else {
            let methodText = mostUsedMethod.rawValue.capitalized
            let roastText = preferredRoast.rawValue.capitalized
            consistencyInsight = "Across \(totalBrews) logged session\(totalBrews == 1 ? "" : "s"), you gravitate toward \(roastText.lowercased()) roasts brewed with \(methodText)."
        }
    }
}
