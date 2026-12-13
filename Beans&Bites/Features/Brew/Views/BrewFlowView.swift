//
//  BrewFlowView.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

struct BrewFlowView: View {
    @StateObject private var vm = BrewFlowViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var didSaveBrew = false

    var ritual: BrewRitual?

    private let methodCards: [BrewMethod] = [.espresso, .v60, .frenchPress, .coldBrew, .aeropress, .latte, .flatWhite, .pourOver]
    private let initialStage: BrewFlowViewModel.BrewStage?

    init(ritual: BrewRitual? = nil, initialStage: BrewFlowViewModel.BrewStage? = nil) {
        self.ritual = ritual
        self.initialStage = initialStage
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CoffeeTheme.bgPrimary.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        stageProgressBar

                        switch vm.stage {
                        case .methodSelection:
                            methodSelectionStage
                        case .setup:
                            setupStage
                        case .guided:
                            guidedStopwatchStage
                        case .tasteLog:
                            tasteLogStage
                        }

                        if let statusMessage = vm.statusMessage {
                            Text(statusMessage)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(CoffeeTheme.accentPrimary)
                                .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
            }
            .navigationTitle(vm.activeRitualTitle ?? "Brew Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if vm.stage != .methodSelection {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            if vm.stage == .setup && ritual != nil {
                                dismiss()
                            } else {
                                vm.back()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "chevron.left")
                                    .font(.subheadline.weight(.semibold))
                                Text("Back")
                                    .font(.subheadline.weight(.medium))
                            }
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        dismiss()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)
                }
            }
            .onAppear {
                if let ritual {
                    vm.configureWithRitual(ritual)
                }
                if let initialStage {
                    vm.stage = initialStage
                }
            }
        }
    }

    // MARK: - Stage Progress Bar
    private var stageProgressBar: some View {
        HStack(spacing: 8) {
            stageStepPill(label: "Setup", targetStage: .setup, isActive: vm.stage == .methodSelection || vm.stage == .setup, isCompleted: vm.stage == .guided || vm.stage == .tasteLog)
            stageStepPill(label: "Brew", targetStage: .guided, isActive: vm.stage == .guided, isCompleted: vm.stage == .tasteLog)
            stageStepPill(label: "Taste", targetStage: .tasteLog, isActive: vm.stage == .tasteLog, isCompleted: false)
        }
        .padding(.vertical, 4)
    }

    private func stageStepPill(label: String, targetStage: BrewFlowViewModel.BrewStage, isActive: Bool, isCompleted: Bool) -> some View {
        Button {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                vm.stage = targetStage
            }
        } label: {
            HStack(spacing: 5) {
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                }
                Text(label)
                    .font(.caption2.weight(.bold))
                    .tracking(0.6)
            }
            .foregroundStyle(isActive || isCompleted ? .white : CoffeeTheme.textTertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isActive ? CoffeeTheme.accentPrimary : (isCompleted ? CoffeeTheme.accentSecondary : CoffeeTheme.card))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(isActive || isCompleted ? Color.clear : CoffeeTheme.border.opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Method Selection Stage
    private var methodSelectionStage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Select Brew Method")
                .font(.title3.weight(.bold))
                .foregroundStyle(CoffeeTheme.textPrimary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(methodCards, id: \.self) { method in
                    Button {
                        let generator = UIImpactFeedbackGenerator(style: .light)
                        generator.impactOccurred()
                        vm.selectMethod(method)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(vm.selectedMethod == method ? CoffeeTheme.accentPrimary.opacity(0.18) : CoffeeTheme.cardAlt)
                                    .frame(width: 38, height: 38)
                                Image(systemName: methodIcon(for: method))
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(vm.selectedMethod == method ? CoffeeTheme.accentPrimary : CoffeeTheme.textSecondary)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(method.rawValue.capitalized)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(CoffeeTheme.textPrimary)
                                Text("Select")
                                    .font(.caption2)
                                    .foregroundStyle(CoffeeTheme.textTertiary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(vm.selectedMethod == method ? CoffeeTheme.accentMuted.opacity(0.3) : CoffeeTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(vm.selectedMethod == method ? CoffeeTheme.accentPrimary : CoffeeTheme.borderSubtle, lineWidth: 1)
                        )
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }

            Button {
                let generator = UIImpactFeedbackGenerator(style: .medium)
                generator.impactOccurred()
                vm.advance()
            } label: {
                HStack(spacing: 8) {
                    Text("Continue to Recipe Setup")
                        .font(.headline.weight(.bold))
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(CoffeeTheme.accentPrimary)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: CoffeeTheme.accentPrimary.opacity(0.28), radius: 6, y: 3)
            }
            .padding(.top, 6)
        }
    }

    private var isPresetRecipe: Bool {
        ritual != nil || vm.activeRitualID != nil
    }

    // MARK: - Setup Stage
    private var setupStage: some View {
        Group {
            if isPresetRecipe {
                recipeSetupView
            } else {
                customCalibrationView
            }
        }
    }

    // MARK: - Non-Interactive Recipe Setup View
    private var recipeSetupView: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Prescribed Parameters")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(CoffeeTheme.textPrimary)

                Text("Calibrated for \(vm.activeRitualTitle ?? "this ritual").")
                    .font(.subheadline)
                    .foregroundStyle(CoffeeTheme.textSecondary)
            }

            let ratio = Double(vm.waterML) / max(1.0, vm.doseGrams)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                recipeSpecTile(icon: "scalemass.fill", title: "Coffee Dose", value: String(format: "%.1f g", vm.doseGrams))
                recipeSpecTile(icon: "drop.fill", title: "Water Target", value: "\(vm.waterML) ml · 1:\(String(format: "%.0f", ratio))")
                recipeSpecTile(icon: "dial.medium", title: "Grind Size", value: vm.grindSize.rawValue.capitalized)
                recipeSpecTile(icon: "flame.fill", title: "Roast", value: vm.roast.rawValue.capitalized)
            }

            if vm.totalGuidedSeconds > 0 {
                let minutes = vm.totalGuidedSeconds / 60
                let seconds = vm.totalGuidedSeconds % 60
                recipeSpecRow(
                    icon: "timer",
                    title: "Target Extraction Time",
                    value: String(format: "%d:%02d min", minutes, seconds),
                    badge: "\(vm.guidedSteps.count) Steps"
                )
            }

            HStack(spacing: 12) {
                Button {
                    if ritual != nil {
                        dismiss()
                    } else {
                        vm.back()
                    }
                } label: {
                    Text(ritual != nil ? "Cancel" : "Back")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CoffeeTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(CoffeeTheme.border.opacity(0.8), lineWidth: 1)
                        )
                }

                Button {
                    let generator = UIImpactFeedbackGenerator(style: .medium)
                    generator.impactOccurred()
                    vm.advance()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                        Text("Start Extraction")
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: CoffeeTheme.accentPrimary.opacity(0.3), radius: 6, y: 3)
                }
            }
            .padding(.top, 4)
        }
    }

    private func recipeSpecTile(icon: String, title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CoffeeTheme.accentPrimary)
            Text(title)
                .font(.caption2)
                .foregroundStyle(CoffeeTheme.textSecondary)
            Text(value)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(CoffeeTheme.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .coffeeCard(cornerRadius: 16)
    }

    private func recipeSpecRow(icon: String, title: String, value: String, badge: String? = nil) -> some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(CoffeeTheme.accentPrimary.opacity(0.12))
                    .frame(width: 36, height: 36)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(CoffeeTheme.textSecondary)
                Text(value)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CoffeeTheme.textPrimary)
            }

            Spacer()

            if let badge {
                Text(badge)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(CoffeeTheme.accentPrimary.opacity(0.1))
                    .clipShape(Capsule())
            }
        }
        .padding(14)
        .coffeeCard()
    }

    // MARK: - Interactive Custom Calibration View
    private var customCalibrationView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Calibrate Parameters")
                .font(.title3.weight(.bold))
                .foregroundStyle(CoffeeTheme.textPrimary)

            VStack(spacing: 12) {
                // Dose Slider
                setupSliderRow(
                    icon: "scalemass.fill",
                    title: "Coffee Dose",
                    valueText: String(format: "%.1f g", vm.doseGrams)
                ) {
                    Slider(value: $vm.doseGrams, in: 10...40, step: 0.5)
                        .tint(CoffeeTheme.accentPrimary)
                }

                // Water Yield Slider
                setupSliderRow(
                    icon: "drop.fill",
                    title: "Water Target",
                    valueText: "\(vm.waterML) ml"
                ) {
                    Slider(value: Binding(get: { Double(vm.waterML) }, set: { vm.waterML = Int($0) }), in: 100...800, step: 10)
                        .tint(CoffeeTheme.accentPrimary)
                }

                // Grind Size Picker
                HStack {
                    HStack(spacing: 8) {
                        Image(systemName: "dial.medium")
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                        Text("Grind Size")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                    }
                    Spacer()
                    Picker("Grind Size", selection: $vm.grindSize) {
                        ForEach(GrindSize.allCases, id: \.self) { size in
                            Text(size.rawValue.capitalized).tag(size)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(CoffeeTheme.accentPrimary)
                }
                .padding(14)
                .coffeeCard()

                // Roast Level Picker
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "flame.fill")
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                        Text("Roast Level")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                    }

                    CoffeeSegmentedPicker(
                        selection: $vm.roast,
                        items: RoastLevel.allCases,
                        title: { $0.rawValue.capitalized }
                    )
                }
                .padding(14)
                .coffeeCard()
            }

            HStack(spacing: 12) {
                Button {
                    vm.back()
                } label: {
                    Text("Back")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CoffeeTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(CoffeeTheme.border.opacity(0.8), lineWidth: 1)
                        )
                }

                Button {
                    let generator = UIImpactFeedbackGenerator(style: .medium)
                    generator.impactOccurred()
                    vm.advance()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.caption.weight(.bold))
                        Text("Start Timer")
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: CoffeeTheme.accentPrimary.opacity(0.3), radius: 6, y: 3)
                }
            }
            .padding(.top, 4)
        }
    }

    private func setupSliderRow<V: View>(icon: String, title: String, valueText: String, @ViewBuilder content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .foregroundStyle(CoffeeTheme.accentPrimary)
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.textPrimary)
                }
                Spacer()
                Text(valueText)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)
            }
            content()
        }
        .padding(14)
        .coffeeCard()
    }

    // MARK: - Live Guided Stopwatch Stage
    private var guidedStopwatchStage: some View {
        VStack(spacing: 20) {
            // Hero Circular Stopwatch Gauge
            ZStack {
                Circle()
                    .stroke(CoffeeTheme.accentMuted.opacity(0.6), lineWidth: 12)
                    .frame(width: 240, height: 240)

                Circle()
                    .trim(from: 0, to: vm.progress)
                    .stroke(
                        LinearGradient(
                            colors: [CoffeeTheme.accentWarmGold, CoffeeTheme.accentPrimary],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        style: StrokeStyle(lineWidth: 12, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .frame(width: 240, height: 240)
                    .animation(.linear(duration: 1.0), value: vm.progress)

                VStack(spacing: 6) {
                    Text(TimeFormatting.mmss(from: vm.elapsedSeconds))
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(CoffeeTheme.textPrimary)

                    if let step = vm.currentStep {
                        Text(step.title.uppercased())
                            .font(.caption.weight(.bold))
                            .tracking(1.2)
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(CoffeeTheme.accentMuted.opacity(0.6))
                            .clipShape(Capsule())
                    }

                    Text("Total: \(TimeFormatting.mmss(from: vm.totalGuidedSeconds))")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CoffeeTheme.textTertiary)
                }
            }
            .padding(.vertical, 8)

            // Current Step Instructions Card
            if let step = vm.currentStep {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("STEP \(vm.currentStepIndex + 1) OF \(vm.guidedSteps.count)")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1)
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                        Spacer()
                        Text("Target: \(TimeFormatting.mmss(from: step.durationSeconds))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textTertiary)
                    }

                    Text(step.title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(CoffeeTheme.textPrimary)

                    Text(step.detail)
                        .font(.subheadline)
                        .foregroundStyle(CoffeeTheme.textSecondary)
                        .lineLimit(3)
                }
                .padding(16)
                .coffeeCard()
            }

            // Transport Control Buttons
            HStack(spacing: 20) {
                // Pause / Resume Main Button
                Button {
                    let generator = UIImpactFeedbackGenerator(style: .medium)
                    generator.impactOccurred()
                    vm.toggleTimer()
                } label: {
                    ZStack {
                        Circle()
                            .fill(CoffeeTheme.accentPrimary)
                            .frame(width: 64, height: 64)
                        Image(systemName: vm.isTimerRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .shadow(color: CoffeeTheme.accentPrimary.opacity(0.35), radius: 8, y: 4)
                }

                // Next Step Button
                Button {
                    vm.completeCurrentStepAndNext()
                } label: {
                    HStack(spacing: 6) {
                        Text("Next Step")
                            .font(.subheadline.weight(.bold))
                        Image(systemName: "forward.fill")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(CoffeeTheme.textPrimary)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(CoffeeTheme.card)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(CoffeeTheme.border, lineWidth: 1))
                }

                // Finish Early Button
                Button {
                    vm.finishGuidedBrew()
                } label: {
                    Text("Finish")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.textTertiary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                }
            }

            // Step Checklist Card
            VStack(alignment: .leading, spacing: 10) {
                Text("BREW PHASES")
                    .font(.caption2.weight(.bold))
                    .tracking(1)
                    .foregroundStyle(CoffeeTheme.textTertiary)

                ForEach(Array(vm.guidedSteps.enumerated()), id: \.element.id) { index, step in
                    HStack(spacing: 12) {
                        Image(systemName: index < vm.currentStepIndex ? "checkmark.circle.fill" : (index == vm.currentStepIndex ? "circle.inset.filled" : "circle"))
                            .font(.subheadline)
                            .foregroundStyle(index < vm.currentStepIndex ? CoffeeTheme.accentSuccess : (index == vm.currentStepIndex ? CoffeeTheme.accentPrimary : CoffeeTheme.textTertiary))

                        Text(step.title)
                            .font(.subheadline.weight(index == vm.currentStepIndex ? .bold : .medium))
                            .foregroundStyle(index == vm.currentStepIndex ? CoffeeTheme.textPrimary : CoffeeTheme.textSecondary)

                        Spacer()

                        Text(TimeFormatting.mmss(from: step.durationSeconds))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(CoffeeTheme.textTertiary)
                    }
                    .padding(.vertical, 3)
                }
            }
            .padding(16)
            .coffeeCard()
        }
    }

    // MARK: - Sensory Taste Log Stage
    private var tasteLogStage: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Sensory Taste Log")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(CoffeeTheme.textPrimary)
                Text("Rate your extraction to calibrate future recommendations.")
                    .font(.caption)
                    .foregroundStyle(CoffeeTheme.textSecondary)
            }

            VStack(spacing: 12) {
                sensoryLevelRow(
                    title: "Acidity",
                    lowDesc: "Mellow & Soft",
                    medDesc: "Balanced & Refreshing",
                    highDesc: "Bright & Crisp",
                    value: $vm.acidity
                )
                sensoryLevelRow(
                    title: "Sweetness",
                    lowDesc: "Subtle & Natural",
                    medDesc: "Honey & Caramel",
                    highDesc: "Rich & Syrupy",
                    value: $vm.sweetness
                )
                sensoryLevelRow(
                    title: "Bitterness",
                    lowDesc: "Clean & Sweet Finish",
                    medDesc: "Mild Dark Chocolate",
                    highDesc: "Bold & Intense Roast",
                    value: $vm.bitterness
                )
                sensoryLevelRow(
                    title: "Body",
                    lowDesc: "Light & Tea-like",
                    medDesc: "Smooth & Velvety",
                    highDesc: "Heavy & Full-bodied",
                    value: $vm.body
                )
            }

            // SCA Cupping Flavor Palette
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "circle.hexagongrid.fill")
                            .font(.caption)
                            .foregroundStyle(CoffeeTheme.accentPrimary)
                        Text("SCA Cupping Palette")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                    }
                    Spacer()
                    Text("Tap notes to add")
                        .font(.caption2)
                        .foregroundStyle(CoffeeTheme.textTertiary)
                }

                SCAFlavorWheelPickerView(selectedNotes: $vm.selectedSCAFlavorNotes)
            }
            .padding(14)
            .coffeeCard()

            // Additional Cupping Notes
            VStack(alignment: .leading, spacing: 6) {
                Text("Additional Tasting Observations")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.textSecondary)

                TextField("e.g. Silky mouthfeel, lingering cane sugar finish...", text: $vm.flavorNotes, axis: .vertical)
                    .lineLimit(2...3)
                    .font(.subheadline)
                    .padding(12)
                    .background(CoffeeTheme.cardAlt)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .padding(14)
            .coffeeCard()

            // Save Actions
            VStack(spacing: 10) {
                Button {
                    let generator = UINotificationFeedbackGenerator()
                    generator.notificationOccurred(.success)
                    vm.saveBrewLog()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        didSaveBrew = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        vm.reset()
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: didSaveBrew ? "checkmark.seal.fill" : "checkmark.circle.fill")
                        Text(didSaveBrew ? "Saved to Brew History" : "Save to Brew History")
                            .font(.headline.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(didSaveBrew ? CoffeeTheme.accentSuccess : CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: (didSaveBrew ? CoffeeTheme.accentSuccess : CoffeeTheme.accentPrimary).opacity(0.3), radius: 6, y: 3)
                }
                .disabled(didSaveBrew)

                Button {
                    vm.reset()
                    dismiss()
                } label: {
                    Text("Close")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(CoffeeTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
            }
            .padding(.top, 4)
        }
    }

    // MARK: - Sensory Taste Level Model & View
    private enum SensoryLevel: String, CaseIterable {
        case low = "Low"
        case medium = "Medium"
        case high = "High"

        var value: Double {
            switch self {
            case .low: return 1.5
            case .medium: return 3.0
            case .high: return 4.5
            }
        }

        static func from(value: Double) -> SensoryLevel {
            if value <= 2.2 { return .low }
            if value >= 3.8 { return .high }
            return .medium
        }
    }

    private func sensoryLevelRow(
        title: String,
        lowDesc: String,
        medDesc: String,
        highDesc: String,
        value: Binding<Double>
    ) -> some View {
        let currentLevel = SensoryLevel.from(value: value.wrappedValue)
        let activeDescription: String = {
            switch currentLevel {
            case .low: return lowDesc
            case .medium: return medDesc
            case .high: return highDesc
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(CoffeeTheme.textPrimary)
                    Text(activeDescription)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(CoffeeTheme.accentWarmGold)
                        .animation(.easeInOut(duration: 0.2), value: activeDescription)
                }

                Spacer()

                // Current selected level badge
                Text(currentLevel.rawValue.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(CoffeeTheme.accentPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(CoffeeTheme.accentPrimary.opacity(0.14))
                    .clipShape(Capsule())
            }

            // 3-Option Segmented Selector: [ Low ]  [ Medium ]  [ High ]
            HStack(spacing: 8) {
                ForEach(SensoryLevel.allCases, id: \.self) { level in
                    let isSelected = currentLevel == level
                    Button {
                        let generator = UISelectionFeedbackGenerator()
                        generator.selectionChanged()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) {
                            value.wrappedValue = level.value
                        }
                    } label: {
                        Text(level.rawValue)
                            .font(.subheadline.weight(isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? .white : CoffeeTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                isSelected ?
                                AnyShapeStyle(
                                    LinearGradient(
                                        colors: [CoffeeTheme.accentPrimary, Color(red: 0.72, green: 0.34, blue: 0.16)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                ) :
                                AnyShapeStyle(CoffeeTheme.cardAlt)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .stroke(isSelected ? Color.white.opacity(0.2) : CoffeeTheme.borderSubtle, lineWidth: 1)
                            )
                            .shadow(color: isSelected ? CoffeeTheme.accentPrimary.opacity(0.35) : .clear, radius: 4, y: 2)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .coffeeCard()
    }

    private func methodIcon(for method: BrewMethod) -> String {
        switch method {
        case .espresso: return "cup.and.saucer.fill"
        case .v60, .pourOver: return "drop.fill"
        case .aeropress: return "capsule.portrait.fill"
        case .frenchPress: return "mug.fill"
        case .coldBrew: return "snowflake"
        case .latte, .flatWhite: return "heart.fill"
        }
    }
}

#Preview {
    BrewFlowView()
}
