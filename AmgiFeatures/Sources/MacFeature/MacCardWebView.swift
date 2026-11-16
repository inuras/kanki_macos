//
//  MacCardWebView.swift
//  MacFeature
//

import AmgiCardWeb
import AppKit
import ReviewCore
import SwiftUI
import WebKit

/// Hosts one card side in a `WKWebView`, serving media and MathJax through the
/// shared `CardAssetScheme`.
struct MacCardWebView: NSViewRepresentable {
    let document: String
    /// Bumped by the review view to replay the side's audio without a reload.
    var replayRequest: Int = 0

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(CardAssetScheme(), forURLScheme: CardAssetPath.scheme)
        // Card audio autoplays on reveal; there is no user gesture to wait for.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        let webView = CardHostWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if context.coordinator.replayRequest != replayRequest {
            context.coordinator.replayRequest = replayRequest
            webView.evaluateJavaScript("amgiReplay()")
        }
        // Reloading identical HTML would replay the card's audio.
        guard context.coordinator.loadedDocument != document else { return }
        context.coordinator.loadedDocument = document
        webView.loadHTMLString(document, baseURL: CardAssetPath.cardBaseURL)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        // Stops audio that would otherwise keep playing after leaving review.
        webView.loadHTMLString("", baseURL: nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        var loadedDocument: String?
        var replayRequest = 0

        /// Links inside a card open in the default browser, never in the card.
        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            guard navigationAction.navigationType == .linkActivated,
                  let url = navigationAction.request.url,
                  let scheme = url.scheme?.lowercased(),
                  ["http", "https", "mailto"].contains(scheme)
            else { return .allow }
            NSWorkspace.shared.open(url)
            return .cancel
        }
    }
}

/// Refuses first responder so review shortcuts (space, 1–4) reach the SwiftUI
/// review view instead of scrolling or being swallowed by the page. Clicks on
/// replay buttons and trackpad scrolling still work.
private final class CardHostWebView: WKWebView {
    override var acceptsFirstResponder: Bool { false }
}
