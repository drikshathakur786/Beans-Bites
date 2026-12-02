//
//  SmartBaristaFloatingButton.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

/// Native Liquid Glass circular floating chatbot button featuring the Barista Bot mascot.
struct SmartBaristaFloatingButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            action()
        } label: {
            Image("BaristaBotIcon")
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                .padding(5)
                .interactiveGlassCircle()
                .shadow(color: CoffeeTheme.shadowElevated, radius: 10, x: 0, y: 4)
        }
        .buttonStyle(.bounce)
        .accessibilityLabel("Barista Chat")
        .accessibilityHint("Double tap to chat with the coffee assistant")
    }
}
