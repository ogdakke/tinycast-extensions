import Foundation

/// One entry of the manifest's `commands`.
public protocol Command: Sendable {
    /// Draws the current screen: at start, and again when Tinycast shows another one. A command
    /// without a screen does its work here and calls `finish`.
    func show(on host: Host) async
    func handle(_ input: ExtensionWire.Input, on host: Host) async
    /// Takes a form's values. Throw a `Rejection` or any other error to keep the form open.
    func submit(_ action: String, _ values: [String: ExtensionUI.Form.Value], on host: Host) async throws
    /// What to show beside the selected item of a list with `showsPreview`.
    func preview(of item: String) async throws -> ExtensionUI.Detail?
    /// The picture for a `.deferred` image, as a path in the data folder.
    func image(for key: String) async -> String?
}

extension Command {
    public func handle(_ input: ExtensionWire.Input, on host: Host) async {}
    public func submit(
        _ action: String, _ values: [String: ExtensionUI.Form.Value], on host: Host
    ) async throws {}
    public func preview(of item: String) async throws -> ExtensionUI.Detail? { nil }
    public func image(for key: String) async -> String? { nil }
}

/// A command that does one thing and ends.
public struct Action: Command {
    private let perform: @Sendable (Host) async throws -> String?

    /// `perform` returns the message to show.
    public init(_ perform: @escaping @Sendable (Host) async throws -> String?) {
        self.perform = perform
    }

    public func show(on host: Host) async {
        do {
            host.finish(hud: try await perform(host))
        } catch {
            host.finish(hud: explain(error))
        }
    }
}

extension Host {
    /// Runs the command Tinycast asks for until it says stop. Messages are handled in order, so an
    /// action that arrived before `stop` completes. Images and previews load beside them.
    ///
    /// `command` is `@Sendable` because a closure in `main.swift` otherwise belongs to the main actor,
    /// and one nested in it traps when it runs here.
    public func run(_ command: @Sendable (ExtensionWire.Start) -> (any Command)?) async {
        var running: (any Command)?
        for await message in messages {
            switch message {
            case .start(let start):
                running = command(start)
                guard let running else {
                    finish(hud: "This extension has no command named \(start.command).")
                    return
                }
                await running.show(on: self)
            case .screen:
                await running?.show(on: self)
            case .event(let event):
                if case .submit(let action, let values) = event.input {
                    var rejection: ExtensionUI.Form.Rejection?
                    do {
                        try await running?.submit(action, values, on: self)
                    } catch {
                        rejection = error as? ExtensionUI.Form.Rejection ?? .init(message: explain(error))
                    }
                    // Without a reply the form stays locked.
                    if let id = event.actionToken {
                        send(.formSubmission(.init(id: id, screenToken: event.screenToken, rejection: rejection)))
                    }
                } else if case .loadImage(let id, let key) = event.input {
                    // A nil key cancels a load, which still gets the reply from its own task.
                    guard let key, let running else { continue }
                    Task {
                        let path = await running.image(for: key)
                        send(.image(.init(id: id, screenToken: event.screenToken, path: path)))
                    }
                } else if case .loadPreview(let request) = event.input {
                    guard let request, let running else { continue }
                    Task {
                        let detail = try? await running.preview(of: request.itemID)
                        send(
                            .preview(
                                .init(
                                    request: request, screenToken: event.screenToken, detail: detail,
                                    failed: detail == nil)))
                    }
                } else {
                    await running?.handle(event.input, on: self)
                }
            case .reply:
                break
            case .stop:
                return
            }
        }
    }
}
