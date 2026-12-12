//
//  FileSystemHelperRunProcessTests.swift
//  FolderSizeVisualizerTests
//
//  Validates the timeout / termination behavior of FileSystemHelper.runProcess.
//

import Foundation
import Testing

@testable import FolderSizeVisualizer

@Suite("FileSystemHelper.runProcess Timeout Tests", .serialized)
struct FileSystemHelperRunProcessTests {

    private let helper = FileSystemHelper()

    /// Creates a shell script that sleeps for `seconds` then prints a token.
    private func makeSleepingScript(seconds: Int, label: String) throws -> URL {
        let fm = FileManager.default
        let url = fm.temporaryDirectory
            .appendingPathComponent("FSVRunProcess-\(UUID().uuidString)-\(label)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)

        let script = """
        #!/bin/bash
        sleep $1
        echo "DONE-\(label)"
        """
        let scriptURL = url.appendingPathComponent("run.sh")
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: 0o755)],
            ofItemAtPath: scriptURL.path
        )
        return scriptURL
    }

    @Test("returns output for a fast process")
    func returnsOutputForFastProcess() async throws {
        let script = try makeSleepingScript(seconds: 0, label: "fast")

        let start = DispatchTime.now().uptimeNanoseconds
        let result = await helper.runProcess(
            launchPath: "/bin/bash",
            arguments: [script.path, "0"],
            timeout: 30
        )
        let elapsedMs = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000

        #expect(result != nil)
        if let result {
            #expect(result.exitCode == 0)
            if let output = result.output {
                let text = String(data: output, encoding: .utf8)
                #expect(text == "DONE-fast\n")
            }
        }
        // Should complete well under the timeout window. Shared CI runners can
        // spend seconds just spawning a process under load, so the window is
        // generous; a real hang is still caught by `result != nil` (the timeout
        // path returns nil) and by this bound approaching the 30s timeout.
        #expect(elapsedMs < 25_000)
    }

    @Test("terminates a hung process at the timeout and returns nil")
    func terminatesHungProcessAtTimeout() async throws {
        let script = try makeSleepingScript(seconds: 30, label: "hung")

        let start = DispatchTime.now().uptimeNanoseconds
        let result = await helper.runProcess(
            launchPath: "/bin/bash",
            arguments: [script.path, "30"],
            timeout: 1
        )
        let elapsedMs = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000

        #expect(result == nil)
        // Should give up around the 1s timeout, not run for 30s. On loaded
        // shared runners the terminate path can take extra seconds, so the
        // upper bound stays below the script's 30s sleep but is generous; a
        // regression that runs the process to completion is caught by
        // `result == nil` (it would come back with exit 0 and output).
        #expect(elapsedMs >= 900)
        #expect(elapsedMs < 25_000)
    }

    @Test("returns nil when the process cannot be launched")
    func returnsNilWhenLaunchFails() async throws {
        let result = await helper.runProcess(
            launchPath: "/nonexistent/binary/please",
            arguments: [],
            timeout: 5
        )
        #expect(result == nil)
    }
}
