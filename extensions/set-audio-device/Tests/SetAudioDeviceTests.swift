import ExtensionKit
import Foundation
import Testing

@testable import set_audio_device

/// Plays Tinycast's side of the pipe.
private final class FakeTinycast: Sendable {
    let host: ExtensionKit.Host
    private let toExtension = Pipe()
    private let fromExtension = Pipe()

    init() {
        host = ExtensionKit.Host(
            input: toExtension.fileHandleForReading, output: fromExtension.fileHandleForWriting)
    }

    func send(_ message: ExtensionWire.ToExtension) throws {
        try PipeFraming.write(
            message, to: toExtension.fileHandleForWriting, maximum: ExtensionWire.maximumFrameBytes)
    }

    func receive() throws -> ExtensionWire.ToMainApp {
        try #require(
            try PipeFraming.read(
                ExtensionWire.ToMainApp.self, from: fromExtension.fileHandleForReading,
                maximum: ExtensionWire.maximumFrameBytes))
    }

    func start(_ command: String) throws {
        try send(
            .start(
                .init(
                    api: .current, command: command, reason: .user, preferences: [:],
                    dataFolder: URL(filePath: "/tmp"), locale: "en-US", appearance: .dark)))
    }

    func act(_ action: String) throws {
        try send(.event(.init(revision: 1, input: .action(action))))
    }

    /// Reads the next request, checks it and answers it.
    func expect(
        _ call: ExtensionWire.HostCall,
        reply: Result<ExtensionWire.Value?, ExtensionWire.HostCallError> = .success(nil)
    ) throws {
        guard case .request(let request) = try receive() else {
            Issue.record("Expected a request")
            return
        }
        #expect(request.call == call)
        try send(.reply(.init(id: request.id, result: reply)))
    }

    func expectList() throws -> (list: ExtensionUI.List, render: ExtensionWire.Render) {
        guard case .render(let render) = try receive(), case .list(let list) = render.ui else {
            throw CocoaError(.coderReadCorrupt)
        }
        return (list, render)
    }
}

@Suite(.timeLimit(.minutes(1)))
struct SetAudioDeviceTests {
    private static let outputs = Result<ExtensionWire.Value?, ExtensionWire.HostCallError>.success(
        .text(
            #"[{"uid":"a","name":"Speakers","isDefault":true},{"uid":"b:1","name":"AirPods","isDefault":false}]"#
        ))

    private func run(_ tinycast: FakeTinycast) -> Task<Void, Never> {
        let host = tinycast.host
        return Task {
            await host.run(["output": DevicePicker(direction: .output, devices: HostOutputs(host: host))])
        }
    }

    @Test func choosingADeviceSetsItThenClosesThePalette() async throws {
        let tinycast = FakeTinycast()
        let running = run(tinycast)
        try tinycast.start("output")
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        let list = try tinycast.expectList().list
        let items = try #require(list.sections.first).items
        #expect(items.map(\.title) == ["Speakers", "AirPods"])
        #expect(items.map { $0.accessories?.count ?? 0 } == [1, 0])

        try tinycast.act(try #require(items[1].actions.first).id)
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        try tinycast.expect(.setAudioOutput(uid: "b:1"))
        try tinycast.expect(.showHUD("Sound output: AirPods"))
        try tinycast.expect(.closePalette)
        try tinycast.send(.stop(.init(reason: .closed)))
        await running.value
    }

    @Test func aFailedChangeReportsItAndListsAgain() async throws {
        let tinycast = FakeTinycast()
        let running = run(tinycast)
        try tinycast.start("output")
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        _ = try tinycast.expectList()
        try tinycast.act("select:b:1")
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        try tinycast.expect(.setAudioOutput(uid: "b:1"), reply: .failure(.deviceUnavailable))
        try tinycast.expect(.showHUD("That device is no longer available."))
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        _ = try tinycast.expectList()
        try tinycast.send(.stop(.init(reason: .closed)))
        await running.value
    }

    @Test func aFailedListOffersARetry() async throws {
        let tinycast = FakeTinycast()
        let running = run(tinycast)
        try tinycast.start("output")
        try tinycast.expect(.audioOutputs, reply: .failure(.failure(message: "Nope")))
        let state = try #require(try tinycast.expectList().list.emptyState)
        #expect(state.kind == .failure)
        #expect(state.message == "Nope")
        try tinycast.act(try #require(state.action).id)
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        #expect(try tinycast.expectList().list.sections.first?.items.count == 2)
        try tinycast.send(.stop(.init(reason: .closed)))
        await running.value
    }

    @Test func aNewScreenIsDrawnWithItsTokenAndAHigherRevision() async throws {
        let tinycast = FakeTinycast()
        let running = run(tinycast)
        try tinycast.start("output")
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        #expect(try tinycast.expectList().render.revision == 1)
        let token = UUID()
        try tinycast.send(.screen(.init(id: nil, token: token)))
        try tinycast.expect(.audioOutputs, reply: Self.outputs)
        let render = try tinycast.expectList().render
        #expect(render.revision == 2)
        #expect(render.screenToken == token)
        try tinycast.send(.stop(.init(reason: .closed)))
        await running.value
    }

    @Test func theManifestIsValid() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try ExtensionManifest.validated(
            from: Data(contentsOf: folder.appending(path: "extension.json")))
        #expect(manifest.id == folder.lastPathComponent)
        #expect(manifest.commands.map(\.name) == ["output", "input"])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: manifest.icon).path))
    }
}
