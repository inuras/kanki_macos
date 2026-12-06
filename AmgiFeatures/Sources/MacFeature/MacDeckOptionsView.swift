//
//  MacDeckOptionsView.swift
//  MacFeature
//

import AnkiClients
import AnkiKit
import Dependencies
import Observation
import os
import SwiftUI

private let logger = Logger.kanki("DeckOptions")

/// Desktop Anki's deck options: the settings of the preset the deck uses.
/// A preset can be shared by several decks, and the sheet says so, because a
/// change here applies to all of them.
struct MacDeckOptionsView: View {
    let deck: DeckTreeNode

    @State private var model: MacDeckOptionsModel
    @Environment(\.dismiss) private var dismiss

    init(deck: DeckTreeNode) {
        self.deck = deck
        _model = State(initialValue: MacDeckOptionsModel(deckID: deck.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if let error = model.loadError {
                    ContentUnavailableView {
                        Label("Couldn't Load Options", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { Task { await model.load() } }
                    }
                } else if model.isLoaded {
                    form
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            Divider()
            bottomBar
        }
        .frame(width: 540, height: 660)
        .task { await model.load() }
    }

    // MARK: - Form

    private var form: some View {
        Form {
            Section {
                LabeledContent("Deck", value: DeckPath.display(deck.fullName))
                LabeledContent("Preset", value: model.presetName)
                if model.presetUseCount > 1 {
                    Label(
                        "This preset is shared by \(model.presetUseCount) decks. Changes apply to all of them.",
                        systemImage: "info.circle"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }

            Section("Daily Limits") {
                NumberRow("New cards/day", value: $model.draft.newPerDay, range: 0...9999)
                NumberRow("Maximum reviews/day", value: $model.draft.reviewsPerDay, range: 0...99999)
            }

            Section {
                StepsRow("Learning steps", text: $model.learnStepsText, isValid: model.learnSteps != nil)
                NumberRow("Graduating interval", value: $model.draft.graduatingIntervalGood, range: 1...36500, unit: "days")
                NumberRow("Easy interval", value: $model.draft.graduatingIntervalEasy, range: 1...36500, unit: "days")
            } header: {
                Text("New Cards")
            } footer: {
                Text("Steps are separated by spaces: 1m 10m 1h 1d. A number alone means minutes.")
                    .foregroundStyle(.secondary)
            }

            Section("Lapses") {
                StepsRow("Relearning steps", text: $model.relearnStepsText, isValid: model.relearnSteps != nil)
                NumberRow("Minimum interval", value: $model.draft.minimumLapseInterval, range: 1...36500, unit: "days")
                NumberRow("Leech threshold", value: $model.draft.leechThreshold, range: 1...999, unit: "lapses")
                Picker("Leech action", selection: $model.draft.leechAction) {
                    Text("Tag Only").tag(LeechAction.tagOnly)
                    Text("Suspend Card").tag(LeechAction.suspend)
                }
            }

            Section("Burying") {
                Toggle("Bury new siblings", isOn: $model.draft.buryNew)
                Toggle("Bury review siblings", isOn: $model.draft.buryReviews)
                Toggle("Bury interday learning siblings", isOn: $model.draft.buryInterdayLearning)
            }

            Section {
                Toggle("FSRS", isOn: $model.fsrsEnabled)
                if model.fsrsEnabled {
                    LabeledContent("Desired retention") {
                        HStack {
                            Slider(value: $model.desiredRetentionPercent, in: 70...99, step: 1)
                                .frame(width: 180)
                            Text("\(Int(model.desiredRetentionPercent))%")
                                .monospacedDigit()
                                .frame(width: 40, alignment: .trailing)
                        }
                    }
                    LabeledContent("Parameters") {
                        HStack {
                            if model.isOptimizing {
                                ProgressView().controlSize(.small)
                            } else if let status = model.optimizeStatus {
                                Text(status).foregroundStyle(.secondary)
                            }
                            Button("Optimize All Presets") { Task { await model.optimize() } }
                                .disabled(!model.canSave || model.isOptimizing)
                                .help("Fits FSRS to your review history. Saves these options first.")
                        }
                    }
                } else {
                    NumberRow("Starting ease", value: $model.startingEasePercent, range: 131...999, unit: "%")
                }
                NumberRow("Maximum interval", value: $model.draft.maximumReviewInterval, range: 1...36500, unit: "days")
            } header: {
                Text("Advanced")
            } footer: {
                Text("FSRS is the modern scheduler. Turning it on or off affects every deck in the collection.")
                    .foregroundStyle(.secondary)
            }

            if deck.hasChildren {
                Section {
                    Toggle("Also use this preset for all subdecks", isOn: $model.applyToChildren)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var bottomBar: some View {
        HStack {
            if let error = model.saveError {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Save") {
                Task {
                    if await model.save() { dismiss() }
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canSave)
        }
        .padding(16)
    }
}

// MARK: - Rows

private struct NumberRow: View {
    let title: LocalizedStringKey
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: LocalizedStringKey?

    init(_ title: LocalizedStringKey, value: Binding<Int>, range: ClosedRange<Int>, unit: LocalizedStringKey? = nil) {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                TextField("", value: clamped, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Stepper("", value: clamped, in: range)
                    .labelsHidden()
                if let unit {
                    Text(unit)
                        .foregroundStyle(.secondary)
                        .frame(minWidth: 44, alignment: .leading)
                }
            }
        }
    }

    private var clamped: Binding<Int> {
        Binding(
            get: { value },
            set: { value = min(max($0, range.lowerBound), range.upperBound) }
        )
    }
}

private struct StepsRow: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let isValid: Bool

    init(_ title: LocalizedStringKey, text: Binding<String>, isValid: Bool) {
        self.title = title
        _text = text
        self.isValid = isValid
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                if !isValid {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .help("Use steps like 1m 10m 1h 1d")
                }
                TextField("", text: $text, prompt: Text("1m 10m"))
                    .labelsHidden()
                    .frame(width: 160)
            }
        }
    }
}

// MARK: - Model

@Observable @MainActor
final class MacDeckOptionsModel {
    let deckID: DeckID

    /// The edited settings. Meaningful once `isLoaded`.
    var draft = DeckConfig.Config()
    var learnStepsText = ""
    var relearnStepsText = ""
    var fsrsEnabled = false
    var desiredRetentionPercent: Double = 90
    var startingEasePercent = 250
    var applyToChildren = false

    private(set) var isLoaded = false
    private(set) var isSaving = false
    private(set) var isOptimizing = false
    private(set) var optimizeStatus: String?
    private(set) var loadError: String?
    var saveError: String?

    private var loaded: DeckConfig?
    private var context: DeckConfigsForUpdate?

    @ObservationIgnored @Dependency(\.deckClient) private var deckClient

    init(deckID: DeckID) {
        self.deckID = deckID
    }

    var presetName: String { loaded?.name ?? "" }

    var presetUseCount: Int {
        guard let loaded, let context else { return 0 }
        return context.allConfig.first { $0.config.id == loaded.id }?.useCount ?? 0
    }

    var learnSteps: [Float]? { LearningSteps.parse(learnStepsText) }
    var relearnSteps: [Float]? { LearningSteps.parse(relearnStepsText) }

    var canSave: Bool {
        isLoaded && !isSaving && learnSteps != nil && relearnSteps != nil
    }

    func load() async {
        loadError = nil
        do {
            // The context carries the collection-wide flags a save must send
            // back unchanged; saving without it could switch FSRS off.
            let config = try await deckClient.getDeckConfig(deckID)
            let context = try await deckClient.fetchDeckConfigContext(deckID)
            loaded = config
            self.context = context
            draft = config.config
            learnStepsText = LearningSteps.format(config.config.learnSteps)
            relearnStepsText = LearningSteps.format(config.config.relearnSteps)
            fsrsEnabled = context.fsrs
            let retention = context.currentDeck?.limits?.desiredRetention ?? config.config.desiredRetention
            desiredRetentionPercent = retention > 0 ? Double((retention * 100).rounded()) : 90
            startingEasePercent = config.config.initialEase > 0 ? Int((config.config.initialEase * 100).rounded()) : 250
            isLoaded = true
        } catch {
            logger.error("Deck options load failed: \(error)")
            loadError = error.localizedDescription
        }
    }

    /// Saves, then has the engine fit FSRS parameters to the review history
    /// for every preset, as desktop Anki's "Optimize All Presets" does.
    func optimize() async {
        guard await save() else { return }
        guard let config = loaded else { return }
        isOptimizing = true
        optimizeStatus = nil
        defer { isOptimizing = false }
        do {
            try await deckClient.optimizeFsrsPresets(deckID, config)
            await load()
            optimizeStatus = String(localized: "Optimized")
            MacCoordinator.shared.collectionDidChange()
        } catch {
            logger.error("FSRS optimize failed: \(error)")
            saveError = String(localized: "Couldn't optimize: \(error.localizedDescription)")
        }
    }

    func save() async -> Bool {
        guard canSave, var config = loaded, let context,
              let learnSteps, let relearnSteps
        else { return false }
        isSaving = true
        saveError = nil
        defer { isSaving = false }

        var edited = draft
        edited.learnSteps = learnSteps
        edited.relearnSteps = relearnSteps
        edited.desiredRetention = Float(desiredRetentionPercent / 100)
        edited.initialEase = Float(startingEasePercent) / 100
        config.config = edited
        loaded = config
        do {
            try await deckClient.updateDeckConfig(
                deckID,
                config,
                applyToChildren,
                fsrsEnabled,
                context.newCardsIgnoreReviewLimit,
                context.applyAllParentLimits,
                context.fsrsHealthCheck
            )
            MacCoordinator.shared.collectionDidChange()
            return true
        } catch {
            logger.error("Deck options save failed: \(error)")
            saveError = String(localized: "Couldn't save: \(error.localizedDescription)")
            return false
        }
    }
}

/// Learning steps as the user types them (`1m 10m 1h 1d`) and as Anki
/// stores them (minutes).
enum LearningSteps {
    static func format(_ minutes: [Float]) -> String {
        minutes.map(format(step:)).joined(separator: " ")
    }

    private static func format(step minutes: Float) -> String {
        if minutes < 1 { return "\(Int((minutes * 60).rounded()))s" }
        let whole = minutes.rounded() == minutes
        if whole, Int(minutes) % 1440 == 0 { return "\(Int(minutes) / 1440)d" }
        if whole, Int(minutes) % 60 == 0 { return "\(Int(minutes) / 60)h" }
        return whole ? "\(Int(minutes))m" : "\(minutes)m"
    }

    /// Nil when any step can't be read or isn't positive. An empty string is
    /// valid: no steps.
    static func parse(_ text: String) -> [Float]? {
        var steps: [Float] = []
        for token in text.split(whereSeparator: \.isWhitespace) {
            let unit = token.last.flatMap { $0.isLetter ? $0 : nil }
            let number = unit == nil ? token : token.dropLast()
            guard let value = Float(number), value > 0 else { return nil }
            switch unit.map({ Character($0.lowercased()) }) {
            case nil, "m": steps.append(value)
            case "s": steps.append(value / 60)
            case "h": steps.append(value * 60)
            case "d": steps.append(value * 1440)
            default: return nil
            }
        }
        return steps
    }
}
