import ExtensionKit
import Foundation
import Testing

@testable import brew

struct BrewTests {
    private static func formula(_ name: String, _ summary: String = "") -> Package {
        .init(
            kind: .formula, name: name, title: name, summary: summary, homepage: nil, version: "1",
            installedVersion: nil)
    }

    @Test func ranksAnExactNameThenAPrefixThenTheRest() {
        let packages = [
            Self.formula("legit", "Git workflow helper"), Self.formula("tig", "Text interface for Git"),
            Self.formula("git-lfs"), Self.formula("git"), Self.formula("wget"),
        ]
        #expect(
            Package.search(packages, for: "GIT", limit: 10).map(\.name) == ["git", "git-lfs", "legit", "tig"])
        #expect(Package.search(packages, for: "git lfs", limit: 10).map(\.name) == ["git-lfs"])
        #expect(Package.search(packages, for: " ", limit: 10).isEmpty)
    }

    @Test func readsInstalledPackages() throws {
        let json = """
            {"formulae": [{"name": "wget", "full_name": "wget", "desc": "Retriever",
                "homepage": "https://www.gnu.org/software/wget/", "versions": {"stable": "1.25.0", "bottle": true},
                "installed": [{"version": "1.24.5", "installed_on_request": false}], "disabled": false}],
             "casks": [{"token": "zed", "full_token": "zed", "name": ["Zed"], "desc": null,
                "homepage": "https://zed.dev/", "version": "0.200.0", "installed": "0.199.0"}]}
            """
        let packages = try JSONDecoder().decode(BrewInfo.self, from: Data(json.utf8)).packages
        #expect(packages.map(\.id) == ["formula/wget", "cask/zed"])
        #expect(packages.map(\.title) == ["wget", "Zed"])
        #expect(packages.map(\.installedVersion) == ["1.24.5", "0.199.0"])
        #expect(packages.map(\.isDependency) == [true, nil])
    }

    @Test func marksAPinnedFormula() throws {
        let json = """
            {"formulae": [
                {"name": "node", "installed_versions": ["24.0.0"], "current_version": "25.0.0", "pinned": true},
                {"name": "wget", "installed_versions": ["1.24.5"], "current_version": "1.25.0", "pinned": false}],
             "casks": [{"name": "zed", "installed_versions": ["0.199.0"], "current_version": "0.200.0"}]}
            """
        let packages = try JSONDecoder().decode(BrewOutdated.self, from: Data(json.utf8)).packages
        #expect(packages.map(\.isPinned) == [true, false, nil])
        #expect(
            PackageList.upgradeSteps(for: packages)
                == [["upgrade", "--formula", "node", "wget"], ["upgrade", "--cask", "zed"]])
    }

    @Test func tidiesProgressBarsAndColors() {
        #expect(Job.tidy("\u{1B}[34m==>\u{1B}[0m Go\n 1%\r 50%\r100%\ndone\n", lines: 10) == "==> Go\n100%\ndone")
    }

    @Test func quotesForTheShell() {
        #expect(Brew.quoted("it's") == #"'it'\''s'"#)
    }

    @Test func readsTaps() throws {
        let json = """
            [{"name": "user/tools", "installed": true, "official": false, "trusted": false,
              "formula_names": ["user/tools/x"], "cask_tokens": [], "remote": "https://github.com/user/homebrew-tools"},
             {"name": "homebrew/core", "installed": false, "official": true, "formula_names": [],
              "cask_tokens": [], "remote": null}]
            """
        let taps = try JSONDecoder().decode([Tap].self, from: Data(json.utf8))
        #expect(taps.map(\.trusted) == [false, nil])
        #expect(taps[0].formulaNames == ["user/tools/x"])
    }

    @Test func checksANewTap() throws {
        let tap = try TapList.newTap(from: ["name": .text(" user/tools "), "url": .text("")])
        #expect(tap.name == "user/tools" && tap.url == nil)
        for values: [String: ExtensionUI.Form.Value] in [
            ["name": .text("tools")], ["name": .text("--force/x")], ["name": .text("a/b/c")],
            ["name": .text("user/tools"), "url": .text("ssh://example.com/x")],
        ] {
            #expect(throws: ExtensionUI.Form.Rejection.self) { try TapList.newTap(from: values) }
        }
    }

    @Test func readsADoctorReport() throws {
        let json = """
            {"tier": "unsupported", "findings": [
                {"text": "Warning: You have unlinked kegs.\\n  wget\\n", "tier": 1, "affects": ["wget"], "links": [],
                 "remediation": {"commands": ["brew link wget"], "text": "Run `brew link`"}},
                {"text": "Old macOS", "tier": 2, "affects": [], "links": ["https://docs.brew.sh"], "remediation": null}]}
            """
        let findings = try JSONDecoder().decode(DoctorReport.self, from: Data(json.utf8)).findings
        #expect(findings.map(\.title) == ["You have unlinked kegs.", "Old macOS"])
        #expect(findings.map(\.commands) == [["brew link wget"], []])
    }

    @Test func aFailedCommandThrowsBrewsMessage() async throws {
        let (brew, folder) = try fakeBrew("echo working; echo 'Error: No such keg' >&2; exit 1")
        defer { try? FileManager.default.removeItem(at: folder) }
        await #expect { try await brew.run(["services", "start", "x"]) } throws: {
            $0.localizedDescription == "Error: No such keg"
        }
    }

    /// A stand-in brew, so nothing on this Mac changes.
    private func fakeBrew(_ script: String) throws -> (brew: Brew, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "brew-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let executable = folder.appending(path: "brew")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return (try Brew(path: executable.path), folder)
    }

    private func waitForEnd(of job: Job, in folder: URL) async throws -> Job.State {
        for _ in 0..<100 where job.state(in: folder) == .running {
            try await Task.sleep(for: .milliseconds(50))
        }
        return job.state(in: folder)
    }

    @Test func aJobRecordsItsOutputAndStatus() async throws {
        let (brew, folder) = try fakeBrew(#"echo "$@"; exit 3"#)
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = try Job.start("Installing x", [["install", "--formula", "x"], ["cleanup"]], with: brew, in: folder)
        #expect(Job.last(in: folder) == job)
        #expect(try await waitForEnd(of: job, in: folder) == .ended(status: 3))
        #expect(job.output(in: folder) == "install --formula x\ncleanup")
    }

    @Test func oneJobRunsAtATimeAndCanBeStopped() async throws {
        let (brew, folder) = try fakeBrew("exec sleep 30")
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = try Job.start("Upgrading", [["upgrade"], ["cleanup"]], with: brew, in: folder)
        #expect(throws: (any Error).self) { try Job.start("Another", [["upgrade"]], with: brew, in: folder) }
        // The wrapper needs a moment to set its trap.
        try await Task.sleep(for: .milliseconds(300))
        job.stop()
        #expect(try await waitForEnd(of: job, in: folder) != .running)
    }
}
