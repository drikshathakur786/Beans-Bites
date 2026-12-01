//
//  SmartBaristaFloatingButton.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

/// Native Liquid Glass floating helper pill for finding a beginner-friendly brew match.
struct SmartBaristaFloatingButton: View {
    let action: () -> Void

    var body: some View {
        Button {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            action()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)

                Text("Pick a Brew")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.textPrimary)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .interactiveGlassCapsule()
        }
        .buttonStyle(.bounce)
        .accessibilityLabel("Pick a Brew")
        .accessibilityHint("Double tap to get a simple coffee recipe suggestion")
    }
}
