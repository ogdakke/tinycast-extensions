import Foundation
import Synchronization
@_exported import TinycastProtocol

/// The pipe to Tinycast: messages in, renders and requests out.
public final class Host: Sendable {
    public typealias Message = ExtensionWire.ToExtension

    private struct State {
        var lastRequestID = 0
        var revision = 0
        var screen: ExtensionWire.Screen?
        var isClosed = false
        var waiting: [Int: CheckedContinuation<ExtensionWire.Value?, any Error>] = [:]
    }

    /// Everything Tinycast sends except replies, which resume their `request`. Ends with the pipe.
    public let messages: AsyncStream<Message>

    private let state = Mutex(State())
    private let input: FileHandle
    private let output: FileHandle
    private let continuation: AsyncStream<Message>.Continuation

    public init(input: FileHandle, output: FileHandle) {
        self.input = input
        self.output = output
        (messages, continuation) = AsyncStream.makeStream()
        Thread.detachNewThread { [self] in read() }
    }

    /// Talks over stdin and stdout, and points `print` at stderr so it can't corrupt a frame.
    public static func standardIO() -> Host {
        let output = FileHandle(fileDescriptor: dup(STDOUT_FILENO), closeOnDealloc: true)
        dup2(STDERR_FILENO, STDOUT_FILENO)
        return Host(input: .standardInput, output: output)
    }

    /// The screen the last `push` opened, or nil on the command's first one.
    public var screen: String? { state.withLock { $0.screen?.id } }

    /// Opens another screen of this command. Tinycast then asks for it, and Escape leads back.
    public func push(_ screen: String, replacing: Bool = false) async throws {
        let origin = state.withLock { $0.screen?.token }
        try await request(.navigate(screen: screen, replacing: replacing, origin: origin))
    }

    public func pop() async throws {
        let origin = state.withLock { $0.screen?.token }
        try await request(.popScreen(origin: origin))
    }

    public func render(_ ui: ExtensionUI) {
        // Written under the lock, so revisions reach Tinycast in order.
        state.withLock { state in
            state.revision += 1
            write(
                .render(.init(revision: state.revision, ui: ui, screenToken: state.screen?.token)))
        }
    }

    public func finish(hud: String? = nil) {
        send(.finish(.init(hud: hud)))
    }

    func send(_ message: ExtensionWire.ToMainApp) {
        state.withLock { _ in write(message) }
    }

    @discardableResult
    public func request(_ call: ExtensionWire.HostCall) async throws -> ExtensionWire.Value? {
        try await withCheckedThrowingContinuation { waiter in
            let isClosed = state.withLock { state in
                guard !state.isClosed else { return true }
                state.lastRequestID += 1
                state.waiting[state.lastRequestID] = waiter
                write(.request(.init(id: state.lastRequestID, call: call)))
                return false
            }
            if isClosed { waiter.resume(throwing: CancellationError()) }
        }
    }

    /// For calls that answer with JSON in a text value, such as `audioOutputs`.
    public func request<Result: Decodable>(
        _ call: ExtensionWire.HostCall, as type: Result.Type
    ) async throws -> Result {
        guard case .text(let json)? = try await request(call) else {
            throw ExtensionWire.HostCallError.failure(message: "Tinycast sent an empty reply.")
        }
        return try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    private func write(_ message: ExtensionWire.ToMainApp) {
        do {
            try PipeFraming.write(message, to: output, maximum: ExtensionWire.maximumFrameBytes)
        } catch {
            log("Couldn't send a message: \(error)")
        }
    }

    private func read() {
        do {
            while let message = try PipeFraming.read(
                Message.self, from: input, maximum: ExtensionWire.maximumFrameBytes)
            {
                receive(message)
            }
        } catch {
            log("Couldn't read a message: \(error)")
        }
        let waiting = state.withLock { state in
            state.isClosed = true
            defer { state.waiting = [:] }
            return state.waiting
        }
        for waiter in waiting.values { waiter.resume(throwing: CancellationError()) }
        continuation.finish()
    }

    private func receive(_ message: Message) {
        switch message {
        case .reply(let reply):
            let waiter = state.withLock { $0.waiting.removeValue(forKey: reply.id) }
            waiter?.resume(with: reply.result.mapError { $0 as any Error })
        case .screen(let screen):
            // Tinycast drops a render that carries another screen's token.
            state.withLock { $0.screen = screen }
            continuation.yield(message)
        default:
            continuation.yield(message)
        }
    }

    /// Tinycast Dev shows stderr under Settings › Extensions › Live Logs.
    private func log(_ text: String) {
        try? FileHandle.standardError.write(contentsOf: Data("\(text)\n".utf8))
    }
}
