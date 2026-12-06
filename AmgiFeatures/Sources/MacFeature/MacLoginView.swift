//
//  MacLoginView.swift
//  MacFeature
//

import AnkiClients
import AnkiKit
import AnkiSync
import os
import SwiftUI

private let logger = Logger.kanki("MacLogin")

/// Sign-in sheet for AnkiWeb or a self-hosted sync server. An empty server
/// field means AnkiWeb and is stored as `SyncEndpoint.ankiWeb`.
struct MacLoginView: View {
    let onLogin: () -> Void
    let onCancel: () -> Void

    // AnkiWeb shows as the empty field, matching what the user typed.
    @State private var endpoint: String = {
        let saved = KeychainHelper.loadEndpoint() ?? ""
        return saved == SyncEndpoint.ankiWeb ? "" : saved
    }()
    @State private var username = KeychainHelper.loadUsername() ?? ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Sign In to Sync")
                .font(.title2.weight(.semibold))
            Text("Use the account you sign in to ankiweb.net with (the same one as AnkiMobile and desktop Anki), or enter the address of your own sync server.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Form {
                TextField("Server", text: $endpoint, prompt: Text("Leave empty for AnkiWeb"))
                    .autocorrectionDisabled()
                TextField("Username", text: $username)
                    .textContentType(.username)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                    .textContentType(.password)
            }
            .formStyle(.columns)
            .onSubmit { Task { await login() } }

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button {
                    Task { await login() }
                } label: {
                    if isSubmitting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Sign In")
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(username.isEmpty || password.isEmpty || isSubmitting)
            }
        }
        .padding(24)
        .frame(width: 420)
    }

    private func login() async {
        guard !username.isEmpty, !password.isEmpty, !isSubmitting else { return }
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            // A stale AnkiWeb shard redirect would point the new login at the old server.
            KeychainHelper.deleteCurrentEndpoint()
            let server = trimmed.isEmpty ? SyncEndpoint.ankiWeb : try SyncEndpoint.normalized(trimmed)
            try KeychainHelper.saveEndpoint(server)
            _ = try await SyncClient.login(username: username, password: password)
            onLogin()
        } catch let error as SyncEndpoint.ValidationError {
            errorMessage = error.localizedDescription
        } catch let error as SyncError where error == .authFailed {
            errorMessage = trimmed.isEmpty
                ? String(localized: "AnkiWeb didn't accept that email and password.")
                : String(localized: "The server didn't accept that username and password.")
        } catch let error as KeychainError {
            logger.error("Login failed saving credentials: \(error)")
            errorMessage = String(localized: "Signed in, but Kanki couldn't save the login: \(error)")
        } catch {
            logger.error("Login failed: \(error)")
            errorMessage = String(localized: "Couldn't reach the server: \(error.localizedDescription)")
        }
    }
}
