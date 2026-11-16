//
//  MacStatsWindow.swift
//  MacFeature
//

import StatsFeature
public import SwiftUI

/// Content of the Statistics window: the shared stats dashboard over the
/// open collection.
public struct MacStatsWindow: View {
    public init() {}

    public var body: some View {
        StatsDashboardView()
            .frame(minWidth: 720, minHeight: 520)
    }
}
