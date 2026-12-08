//
//  HomebrewDependency.swift
//  FolderSizeVisualizer
//
//  Model + parser for installed Homebrew formulas and casks.
//

import Foundation

/// A single Homebrew dependency installed on the system (a formula or a cask).
/// Pure value type: marked nonisolated so it can be used from any isolation domain
/// (detectors run off the main actor, but the project default-isolates to MainActor).
nonisolated struct HomebrewDependency: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let name: String
    let version: String?
    let kind: Kind
    let dependencies: [String]

    /// Whether the dependency was installed via `brew install <name>` (formula)
    /// or `brew install --cask <name>` (cask GUI app).
    enum Kind: String, Codable, Sendable, CaseIterable {
        case formula
        case cask

        var label: String {
            switch self {
            case .formula: return "Formula"
            case .cask: return "Cask"
            }
        }

        var systemImage: String {
            switch self {
            case .formula: return "terminal"
            case .cask: return "package"
            }
        }
    }

    init(
        id: UUID = UUID(),
        name: String,
        version: String? = nil,
        kind: Kind,
        dependencies: [String] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.kind = kind
        self.dependencies = dependencies
    }

    /// Display line used by the UI and the "Copy List" action, e.g.
    /// `git (formula)` or `github-cli 2.40.1 (formula)`.
    var displayText: String {
        let kindSuffix = "(\(kind.label.lowercased()))"
        if let version, !version.isEmpty {
            return "\(name) \(version) \(kindSuffix)"
        }
        return "\(name) \(kindSuffix)"
    }
}

extension HomebrewDependency {
    /// Parses the stdout of `brew list --formula` / `brew list --cask`.
    ///
    /// Each non-empty line is a package name. Lines are trimmed, blank lines
    /// and `#` comments are ignored, and duplicates are collapsed. This is a
    /// pure function so it can be unit-tested without invoking Homebrew.
    nonisolated static func parseBrewOutput(_ raw: String, kind: Kind) -> [HomebrewDependency] {
        var result: [HomebrewDependency] = []
        var seen = Set<String>()

        for line in raw.split(separator: "\n", omittingEmptySubsequences: true) {
            let name = line.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !name.hasPrefix("#"), seen.insert(name).inserted else { continue }
            result.append(HomebrewDependency(name: name, kind: kind))
        }

        return result.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}
