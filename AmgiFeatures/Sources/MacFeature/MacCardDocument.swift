//
//  MacCardDocument.swift
//  MacFeature
//

import AmgiCardWeb
import AnkiKit
import Foundation
import SwiftUI

/// Builds the self-contained HTML page the Mac card web view loads for one
/// side of a card.
///
/// Leaner than the iOS bridge frame (`ReviewFeature/CardHTMLBuilder`): the page
/// is reloaded per side instead of patched over a JS bridge, and it covers what
/// a desktop review needs — template CSS, night mode, media, audio replay and
/// autoplay, and MathJax.
enum MacCardDocument {
    static func html(
        cardHTML: String,
        css: String,
        ordinal: UInt32,
        isDarkMode: Bool,
        colors: CardColors,
        autoplay: Bool,
        skippingAutoplayOf skipped: [String]
    ) -> String {
        let body = CardHTMLRewriter.rewrite(cardHTML)
        let nightClass = isDarkMode ? "night_mode nightMode" : ""
        let colorScheme = isDarkMode ? "dark" : "light"
        let skippedJSON = (try? JSONEncoder().encode(skipped)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let mathJaxScripts = containsMath(cardHTML) ? """
        <script src="\(CardAssetPath.mathJaxConfigScriptURLString)"></script>
        <script src="\(CardAssetPath.mathJaxCoreScriptURLString)" async></script>
        """ : ""

        return """
        <!DOCTYPE html>
        <html class="\(nightClass)">
        <head>
        <meta charset="utf-8">
        \(CardAssetPath.mediaBaseTag())
        <style>
        :root { color-scheme: \(colorScheme); }
        html, body { margin: 0; padding: 0; }
        body { color: \(colors.text); background: \(colors.background); padding: 24px; \
        font-family: -apple-system, "Helvetica Neue", sans-serif; font-size: 20px; }
        img { max-width: 100%; height: auto; }
        hr#answer { opacity: 0.3; }
        .amgi-play { border: none; background: transparent; font-size: 1.2em; cursor: pointer; \
        color: inherit; opacity: 0.7; }
        .amgi-play:hover { opacity: 1; }
        </style>
        <style>\(css)</style>
        \(mathJaxScripts)
        </head>
        <body class="card card\(ordinal + 1) \(nightClass)">
        \(body)
        <script>
        function amgiStopAll() {
          document.querySelectorAll("audio").forEach(a => { a.pause(); a.currentTime = 0; });
        }
        function amgiPlay(id) {
          amgiStopAll();
          const el = document.getElementById(id);
          if (el) { el.play(); }
          return false;
        }
        // Plays sounds in order. Autoplay skips the ones the question side
        // already played (an answer template usually embeds {{FrontSide}});
        // replay (the R key, via amgiReplay) plays every sound on the side.
        let amgiQueueGeneration = 0;
        function amgiPlayQueue(skipped) {
          amgiStopAll();
          const generation = ++amgiQueueGeneration;
          const queue = Array.from(document.querySelectorAll("audio")).filter(a => {
            const name = decodeURIComponent((a.getAttribute("src") || "").split("/").pop());
            return !skipped.has(name);
          });
          let i = 0;
          function next() {
            if (generation !== amgiQueueGeneration || i >= queue.length) { return; }
            const el = queue[i++];
            el.addEventListener("ended", next, { once: true });
            el.play().catch(next);
          }
          next();
        }
        function amgiReplay() { amgiPlayQueue(new Set()); }
        if (\(autoplay ? "true" : "false")) { amgiPlayQueue(new Set(\(skippedJSON))); }
        // mathjax.js sets startup.typeset = false; typeset once startup settles.
        window.addEventListener("load", () => {
          if (window.MathJax && MathJax.startup && MathJax.startup.promise) {
            MathJax.startup.promise.then(() => MathJax.typesetPromise());
          }
        });
        </script>
        </body>
        </html>
        """
    }

    /// The theme's colors as CSS, for the page under the card's own styles.
    struct CardColors: Equatable {
        let background: String
        let text: String

        init(background: Color.Resolved, text: Color.Resolved) {
            self.background = Self.css(background)
            self.text = Self.css(text)
        }

        private static func css(_ color: Color.Resolved) -> String {
            func channel(_ value: Float) -> Int { Int((min(max(value, 0), 1) * 255).rounded()) }
            return "rgba(\(channel(color.red)), \(channel(color.green)), \(channel(color.blue)), \(color.opacity))"
        }
    }

    /// MathJax is 1.3 MB of script, and the page is rebuilt on every flip, so
    /// it is loaded only for a side that has something to typeset: Anki's
    /// rendered `\(…\)` / `\[…\]` delimiters, or a raw `<anki-mathjax>` tag.
    static func containsMath(_ html: String) -> Bool {
        html.contains(#"\("#) || html.contains(#"\["#)
            || html.range(of: "<anki-mathjax", options: .caseInsensitive) != nil
    }
}
