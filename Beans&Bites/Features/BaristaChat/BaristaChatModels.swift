//
//  BaristaChatModels.swift
//  Beans&Bites
//

import Foundation

struct BaristaChatMessage: Identifiable, Hashable {
    enum Sender: Hashable {
        case user
        case assistant
    }

    let id: UUID
    let sender: Sender
    let text: String
    let recommendedRitual: BrewRitual?
    let followUpPrompts: [String]
    let timestamp: Date

    init(
        id: UUID = UUID(),
        sender: Sender,
        text: String,
        recommendedRitual: BrewRitual? = nil,
        followUpPrompts: [String] = [],
        timestamp: Date = Date()
    ) {
        self.id = id
        self.sender = sender
        self.text = text
        self.recommendedRitual = recommendedRitual
        self.followUpPrompts = followUpPrompts
        self.timestamp = timestamp
    }
}

struct BaristaQuickChoice: Identifiable, Hashable {
    let id: String
    let label: String
    let icon: String
    let prompt: String

    static let starters: [BaristaQuickChoice] = [
        BaristaQuickChoice(
            id: "beginner",
            label: "Beginner Brew",
            icon: "cup.and.saucer.fill",
            prompt: "I'm new to making coffee. Recommend an easy morning brew."
        ),
        BaristaQuickChoice(
            id: "cellar",
            label: "Use My Beans",
            icon: "shippingbox.fill",
            prompt: "What should I brew with the beans in my cellar?"
        ),
        BaristaQuickChoice(
            id: "troubleshoot",
            label: "Fix Bitter / Sour",
            icon: "slider.horizontal.3",
            prompt: "My coffee tastes a little bitter. How do I fix it?"
        ),
        BaristaQuickChoice(
            id: "ratio",
            label: "Water Ratio",
            icon: "drop.fill",
            prompt: "How much water should I use for 18g of coffee?"
        ),
        BaristaQuickChoice(
            id: "iced",
            label: "Iced Coffee",
            icon: "snowflake",
            prompt: "Recommend a refreshing iced coffee recipe."
        ),
        BaristaQuickChoice(
            id: "pairing",
            label: "Snack Pairing",
            icon: "fork.knife",
            prompt: "What snack or pastry pairs well with my coffee?"
        )
    ]
}
