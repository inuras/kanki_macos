//
//  MacLog.swift
//  MacFeature
//

import Foundation
import os

extension Logger {
    /// A logger filed under the app's own bundle identifier, so Console.app's
    /// subsystem filter follows the bundle ID wherever it is set.
    static func kanki(_ category: String) -> Logger {
        Logger(subsystem: Bundle.main.bundleIdentifier ?? "Kanki", category: category)
    }
}
