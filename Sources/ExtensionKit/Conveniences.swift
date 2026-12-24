import Foundation

extension Host {
    public func showHUD(_ message: String) async {
        _ = try? await request(.showHUD(message))
    }

    /// Closing the palette stops this process, so the message goes first.
    public func close(hud: String) async {
        await showHUD(hud)
        _ = try? await request(.closePalette)
    }

    public func copy(_ text: String, hud: String) async {
        do {
            try await request(.copy(text: text))
            await close(hud: hud)
        } catch {
            await showHUD(explain(error))
        }
    }

    public func open(_ url: URL) async {
        do {
            try await request(.open(url))
            _ = try? await request(.closePalette)
        } catch {
            await showHUD(explain(error))
        }
    }
}

extension ExtensionUI {
    /// An empty list that says what went wrong. `retry` is the action id Try Again sends.
    public static func failure(_ title: String, _ error: any Error, retry: String) -> ExtensionUI {
        .list(
            .init(
                sections: [],
                emptyState: .init(
                    kind: .failure, title: title, message: explain(error),
                    action: .init(id: retry, title: "Try Again"))))
    }
}

/// An error whose text is meant for the user.
public struct Problem: LocalizedError {
    public let errorDescription: String?

    public init(_ message: String) {
        errorDescription = message
    }
}

public func explain(_ error: any Error) -> String {
    switch error {
    case ExtensionWire.HostCallError.deviceUnavailable: "That device is no longer available."
    case ExtensionWire.HostCallError.applicationUnavailable: "That app is no longer running."
    case ExtensionWire.HostCallError.permissionOff: "macOS didn't allow that."
    case ExtensionWire.HostCallError.failure(let message): message
    case let error as LocalizedError: error.errorDescription ?? "Something went wrong."
    case is URLError: error.localizedDescription
    default: "Something went wrong."
    }
}

/// A JSON file in the extension's data folder.
public struct StoredFile<Value: Codable & Sendable>: Sendable {
    private let url: URL

    public init(_ name: String, in folder: URL) {
        url = folder.appending(path: name)
    }

    /// Nil when the file is missing, unreadable or older than `age` seconds.
    public func load(newerThan age: TimeInterval = .infinity) -> Value? {
        guard let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            .contentModificationDate, Date.now.timeIntervalSince(modified) < age,
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    public func save(_ value: Value) throws {
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }
}

public enum Web {
    public static func data(from url: URL) async throws -> Data {
        try await data(for: URLRequest(url: url))
    }

    public static func data(for request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw Problem("\(request.url?.host() ?? "The server") didn't answer as expected.")
        }
        return data
    }
}
