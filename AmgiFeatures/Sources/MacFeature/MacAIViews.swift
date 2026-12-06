//
//  MacAIViews.swift
//  MacFeature
//

import AppKit
import SwiftUI

/// Kanki's own AI settings, kept in the standard user defaults.
enum AIPreferences {
    /// Whether the main window's toolbar shows the AI button.
    static let showsToolbarButtonKey = "ai.showsToolbarButton"
}

/// The AI panel the main window's toolbar opens: one switch, how to connect
/// an assistant, things to ask it, and what it has done.
struct MacAIPanel: View {
    @Bindable private var server = KankiMCPServer.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                AIHeader()
                if server.isEnabled {
                    AIConnectGuide()
                    Divider()
                    AIExamplePrompts()
                    Divider()
                    AIActivityList(limit: 6) { search in
                        MacCoordinator.shared.requestBrowse(search: search)
                        openWindow(id: MacWindowID.browse)
                    }
                } else {
                    AIHowItWorks()
                }
                HStack {
                    Spacer()
                    Button("AI Settings…") { openSettings() }
                        .buttonStyle(.link)
                }
            }
            .padding(20)
        }
        .frame(width: 400)
        .frame(maxHeight: 640)
    }
}

/// The on/off switch with the server's status under it.
struct AIHeader: View {
    @Bindable private var server = KankiMCPServer.shared

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "sparkles")
                .font(.title)
                .foregroundStyle(.tint)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 4) {
                Text("AI Assistant").font(.headline)
                Text("Let an AI such as Claude create decks and add cards for you.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                AIStatusLabel().font(.callout)
            }
            Spacer(minLength: 8)
            Toggle("Allow AI assistants to add cards", isOn: $server.isEnabled)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.large)
        }
    }
}

/// "Running · Claude Code connected", in the colour of the state.
struct AIStatusLabel: View {
    private let server = KankiMCPServer.shared

    var body: some View {
        switch server.status {
        case .stopped:
            Label("Off", systemImage: "circle").foregroundStyle(.secondary)
        case .starting:
            Label("Starting…", systemImage: "circle.dotted").foregroundStyle(.secondary)
        case .running:
            Label {
                if let client = server.clientName {
                    Text("Ready · \(client) connected")
                } else {
                    Text("Ready · waiting for an assistant")
                }
            } icon: {
                Image(systemName: "circle.fill").foregroundStyle(.green)
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
        }
    }
}

/// Shown while the server is off: what turning it on does.
struct AIHowItWorks: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            step(1, "Turn on the switch above.")
            step(2, "Connect Claude Code or Claude Desktop with the command Kanki gives you.")
            step(3, "Ask the assistant for cards. They appear in Kanki right away.")
            Text("Only apps on this Mac can connect, and only while Kanki is open.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(number, format: .number)
                .font(.callout.monospacedDigit().weight(.semibold))
                .frame(width: 22, height: 22)
                .background(.tint.opacity(0.15), in: Circle())
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Connecting

/// The assistant apps Kanki gives setup instructions for.
enum AIClient: String, CaseIterable, Identifiable {
    case claudeCode, claudeDesktop, other

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .claudeCode: "Claude Code"
        case .claudeDesktop: "Claude Desktop"
        case .other: "Other"
        }
    }

    var instructions: LocalizedStringKey {
        switch self {
        case .claudeCode:
            "Run this once in Terminal, then start Claude Code."
        case .claudeDesktop:
            "In Claude Desktop, open Settings ▸ Developer ▸ Edit Config, paste this into the file, save, and restart Claude Desktop. Needs Node.js."
        case .other:
            "Any MCP client that supports Streamable HTTP can connect with this address and header."
        }
    }

    @MainActor
    func snippet(for server: KankiMCPServer) -> String {
        switch self {
        case .claudeCode:
            return "claude mcp add --transport http kanki \(server.endpoint) --header \"Authorization: Bearer \(server.token)\""
        case .claudeDesktop:
            // Claude Desktop starts local servers as commands; mcp-remote
            // bridges that to Kanki's HTTP endpoint.
            return """
            {
              "mcpServers": {
                "kanki": {
                  "command": "npx",
                  "args": ["-y", "mcp-remote", "\(server.endpoint)", "--allow-http", "--header", "Authorization:${KANKI_AUTH}"],
                  "env": { "KANKI_AUTH": "Bearer \(server.token)" }
                }
              }
            }
            """
        case .other:
            return """
            URL: \(server.endpoint)
            Authorization: Bearer \(server.token)
            """
        }
    }
}

/// Picks an assistant app and shows the one thing to copy for it.
struct AIConnectGuide: View {
    @AppStorage("mcp.client") private var client: AIClient = .claudeCode
    private let server = KankiMCPServer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect an assistant").font(.headline)
            Picker("Assistant", selection: $client) {
                ForEach(AIClient.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(client.instructions)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            CopyableSnippet(text: client.snippet(for: server))
        }
    }
}

/// A block of monospaced text with a Copy button that confirms the copy.
struct CopyableSnippet: View {
    let text: String
    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            ScrollView(.horizontal) {
                Text(verbatim: text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                didCopy = true
            } label: {
                Label(didCopy ? "Copied" : "Copy", systemImage: didCopy ? "checkmark" : "doc.on.doc")
                    .contentTransition(.symbolEffect(.replace))
            }
            .task(id: didCopy) {
                guard didCopy else { return }
                try? await Task.sleep(for: .seconds(2))
                didCopy = false
            }
        }
    }
}

// MARK: - Asking

/// Requests that work well, one click to copy.
struct AIExamplePrompts: View {
    private static let prompts: [LocalizedStringResource] = [
        "Create a deck Spanish::Food with 20 Basic cards for common foods.",
        "Look at my decks and add 10 cards on what my biggest deck is missing.",
        "Turn these lecture notes into cloze cards in my Biology deck: …",
        "Find cards with spelling mistakes in my French deck and fix them.",
    ]

    @State private var copied: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Try asking").font(.headline)
            ForEach(Self.prompts.indices, id: \.self) { index in
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(String(localized: Self.prompts[index]), forType: .string)
                    copied = index
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(Self.prompts[index])
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Image(systemName: copied == index ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .padding(8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 6))
                .help("Copy this request")
            }
        }
    }
}

// MARK: - Activity

/// What assistants did since Kanki opened, newest first.
struct AIActivityList: View {
    var limit: Int = KankiMCPServer.maximumActivity
    let show: (String) -> Void
    private let server = KankiMCPServer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Recent activity").font(.headline)
            if server.activity.isEmpty {
                Text("Nothing yet. What an assistant adds or changes shows up here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(server.activity.prefix(limit)) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: entry.kind.systemImage)
                            .foregroundStyle(entry.kind == .failed ? AnyShapeStyle(.red) : AnyShapeStyle(.tint))
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: entry.text).font(.callout)
                            Text(entry.date, format: .relative(presentation: .named))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        if let search = entry.search {
                            Button("Show") { show(search) }
                                .controlSize(.small)
                                .help("Show these notes in Browse")
                        }
                    }
                }
            }
        }
    }
}
