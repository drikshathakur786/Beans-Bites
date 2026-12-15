//
//  BaristaChatSheetView.swift
//  Beans&Bites
//

import SwiftUI
import UIKit

/// Conversational Coffee Barista Chatbot supporting 1-tap guided choices + free-form chat.
struct BaristaChatSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = BaristaChatViewModel()
    @FocusState private var isComposerFocused: Bool

    let onSelectRitual: (BrewRitual) -> Void
    var onViewRitual: ((BrewRitual) -> Void)? = nil

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Quick-Choose Starter Strip (choose first, then type or tap follow-ups)
                quickChoiceStrip

                Divider().opacity(0.45)

                // Chat Thread
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 14) {
                            ForEach(vm.messages) { message in
                                messageRow(message)
                                    .id(message.id)
                            }

                            if vm.isTyping {
                                typingIndicatorRow
                                    .id("TYPING_ROW")
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                    }
                    .onTapGesture {
                        isComposerFocused = false
                    }
                    .onChange(of: vm.messages.count) { _, _ in
                        scrollToBottom(proxy)
                    }
                    .onChange(of: vm.isTyping) { _, typing in
                        if typing {
                            scrollToBottom(proxy)
                        }
                    }
                }

                // Liquid Glass Composer Bar
                composerBar
            }
            .background(CoffeeTheme.bgPrimary.ignoresSafeArea())
            .navigationTitle("Barista AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        vm.resetConversation()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textSecondary)
                    }
                    .accessibilityLabel("Start new chat")
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoffeeTheme.accentPrimary)
                }
            }
        }
    }

    // MARK: - Quick Choose Strip
    private var quickChoiceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(BaristaQuickChoice.starters) { choice in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        vm.send(choice.prompt)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: choice.icon)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(CoffeeTheme.accentPrimary)
                            Text(choice.label)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(CoffeeTheme.textPrimary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .interactiveGlassCapsule()
                    }
                    .buttonStyle(.bounce)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Chat Message Row
    @ViewBuilder
    private func messageRow(_ message: BaristaChatMessage) -> some View {
        if message.sender == .user {
            HStack {
                Spacer(minLength: 56)
                Text(message.text)
                    .font(.subheadline)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image("BaristaBotIcon")
                        .resizable()
                        .scaledToFill()
                        .frame(width: 32, height: 32)
                        .clipShape(Circle())
                        .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 10) {
                        Text(LocalizedStringKey(message.text))
                            .font(.subheadline)
                            .foregroundStyle(CoffeeTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .glassCard(cornerRadius: 18)

                        if let ritual = message.recommendedRitual {
                            inlineRecipeCard(ritual)
                        }

                        if !message.followUpPrompts.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(message.followUpPrompts, id: \.self) { prompt in
                                        Button {
                                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                            vm.send(prompt)
                                        } label: {
                                            Text(prompt)
                                                .font(.caption.weight(.medium))
                                                .foregroundStyle(CoffeeTheme.accentPrimary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 6)
                                                .background(CoffeeTheme.accentPrimary.opacity(0.1))
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.bounce)
                                    }
                                }
                            }
                        }
                    }
                    Spacer(minLength: 18)
                }
            }
        }
    }

    // MARK: - Inline Recommended Recipe Card
    private func inlineRecipeCard(_ ritual: BrewRitual) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Group {
                    if let uiImg = UIImage.recipeImage(named: ritual.imageName) {
                        Image(uiImage: uiImg)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            CoffeeTheme.cardAlt
                            Image(systemName: "cup.and.saucer.fill")
                                .foregroundStyle(CoffeeTheme.accentPrimary)
                        }
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(ritual.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(CoffeeTheme.textPrimary)
                        .lineLimit(1)

                    Text("\(Int(ritual.metrics.doseGrams))g · \(ritual.metrics.waterMilliliters)ml · \(ritual.totalBrewTimeText)")
                        .font(.caption)
                        .foregroundStyle(CoffeeTheme.textSecondary)
                }
                Spacer()
            }

            HStack(spacing: 8) {
                if let onViewRitual {
                    Button {
                        onViewRitual(ritual)
                    } label: {
                        Text("Details")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(CoffeeTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(CoffeeTheme.cardAlt)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.bounce)
                }

                Button {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    onSelectRitual(ritual)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "play.fill")
                            .font(.caption2.weight(.bold))
                        Text("Brew Now")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(CoffeeTheme.accentPrimary)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.bounce)
            }
        }
        .padding(12)
        .coffeeCard(cornerRadius: 16)
    }

    // MARK: - Typing Indicator
    private var typingIndicatorRow: some View {
        HStack(spacing: 10) {
            Image("BaristaBotIcon")
                .resizable()
                .scaledToFill()
                .frame(width: 32, height: 32)
                .clipShape(Circle())

            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Analyzing flavor & brew match...")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CoffeeTheme.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .glassCard(cornerRadius: 18)

            Spacer()
        }
    }

    // MARK: - Composer Bar
    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Ask about ratios, taste, beans...", text: $vm.draftText, axis: .vertical)
                .lineLimit(1...4)
                .font(.subheadline)
                .foregroundStyle(CoffeeTheme.textPrimary)
                .focused($isComposerFocused)
                .submitLabel(.send)
                .onSubmit {
                    vm.send(vm.draftText)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .glassCard(cornerRadius: 22)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                vm.send(vm.draftText)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(canSend ? CoffeeTheme.accentPrimary : CoffeeTheme.textTertiary.opacity(0.4))
                    .clipShape(Circle())
            }
            .buttonStyle(.bounce)
            .disabled(!canSend)
            .accessibilityLabel("Send message")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    private var canSend: Bool {
        !vm.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !vm.isTyping
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.25)) {
            if vm.isTyping {
                proxy.scrollTo("TYPING_ROW", anchor: .bottom)
            } else if let last = vm.messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }
}
