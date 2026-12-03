//
//  HomebrewArtifactDetectorTests.swift
//  FolderSizeVisualizerTests
//
//  Unit tests for the Homebrew dependency parser (HomebrewDependency.parseBrewOutput).
//  The parser is a pure function so it can be tested without invoking Homebrew.
//

import Testing

@testable import FolderSizeVisualizer

@Suite("HomebrewDependency Parser Unit Tests", .serialized)
struct HomebrewDependencyParserTests {

    @Test("parses a simple formula list")
    func parsesFormulaList() {
        let raw = "git\njq\ncmake\n"
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .formula)

        #expect(deps.count == 3)
        #expect(deps.map(\.name) == ["cmake", "git", "jq"])          // sorted, case-insensitive
        #expect(allSameKind(deps, .formula))
        #expect(deps.allSatisfy { $0.version == nil })
    }

    @Test("parses a cask list with the cask kind")
    func parsesCaskList() {
        let raw = "visual-studio-code\niterm\nfirefox\n"
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .cask)

        #expect(deps.count == 3)
        #expect(deps.map(\.name) == ["firefox", "iterm", "visual-studio-code"])
        #expect(allSameKind(deps, .cask))
    }

    @Test("ignores blank lines and comment lines")
    func ignoresBlanksAndComments() {
        let raw = """
        git

        # this is a comment
        jq

        #another comment
        """
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .formula)

        #expect(deps.map(\.name) == ["git", "jq"])
    }

    @Test("trims surrounding whitespace per line")
    func trimsWhitespace() {
        let raw = "  git  \n\tjq\n"
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .formula)

        #expect(deps.map(\.name) == ["git", "jq"])
    }

    @Test("collapses exact duplicate package names")
    func collapsesDuplicates() {
        let raw = "git\ngit\njq\njq\n"
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .formula)

        #expect(deps.map(\.name) == ["git", "jq"])
    }

    @Test("treats different-case names as distinct packages (Homebrew names are case-sensitive)")
    func caseSensitiveNamesAreDistinct() {
        let raw = "Git\ngit\nGIT\n"
        let deps = HomebrewDependency.parseBrewOutput(raw, kind: .formula)

        #expect(deps.map(\.name) == ["Git", "git", "GIT"])
    }

    @Test("returns an empty list for empty or whitespace-only input")
    func emptyInputYieldsNothing() {
        #expect(HomebrewDependency.parseBrewOutput("", kind: .formula).isEmpty)
        #expect(HomebrewDependency.parseBrewOutput("   \n\n  \n", kind: .cask).isEmpty)
    }

    @Test("displayText includes the kind suffix and omits version when unknown")
    func displayTextWithoutVersion() {
        let dep = HomebrewDependency(name: "git", kind: .formula)
        #expect(dep.displayText == "git (formula)")

        let cask = HomebrewDependency(name: "iterm", kind: .cask)
        #expect(cask.displayText == "iterm (cask)")
    }

    @Test("displayText includes version when present")
    func displayTextWithVersion() {
        let dep = HomebrewDependency(name: "git", version: "2.40.1", kind: .formula)
        #expect(dep.displayText == "git 2.40.1 (formula)")
    }

    // MARK: - Helpers

    private func allSameKind(_ deps: [HomebrewDependency], _ kind: HomebrewDependency.Kind) -> Bool {
        deps.allSatisfy { $0.kind == kind }
    }
}
