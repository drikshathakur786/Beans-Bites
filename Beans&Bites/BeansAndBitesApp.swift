//
//  BeansAndBitesApp.swift
//  Beans&Bites
//

import SwiftUI
import SwiftData

@main
struct BeansAndBitesApp: App {
    init() {
        CoffeeNotificationManager.shared.configureDelegate()
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
        .modelContainer(CoffeeModelContainer.shared)
    }
}
