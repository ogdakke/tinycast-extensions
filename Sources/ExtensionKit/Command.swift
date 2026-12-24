/// One entry of the manifest's `commands`.
public protocol Command: Sendable {
    /// Draws the current screen: at start, and again when Tinycast shows another one.
    func show(on host: Host) async
    func handle(_ input: ExtensionWire.Input, on host: Host) async
}

extension Host {
    /// Runs the command Tinycast asks for until it says stop. Messages are handled in order, so an
    /// action that arrived before `stop` completes.
    public func run(_ commands: [String: any Command]) async {
        var command: (any Command)?
        for await message in messages {
            switch message {
            case .start(let start):
                command = commands[start.command]
                guard let command else {
                    finish(hud: "This extension has no command named \(start.command).")
                    return
                }
                await command.show(on: self)
            case .screen:
                await command?.show(on: self)
            case .event(let event):
                await command?.handle(event.input, on: self)
            case .reply:
                break
            case .stop:
                return
            }
        }
    }
}
