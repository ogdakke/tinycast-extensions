import Foundation
import Testing
import TinycastProtocol

struct ManifestTests {
    private static let folders = try! FileManager.default.contentsOfDirectory(
        at: URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../extensions").standardizedFileURL,
        includingPropertiesForKeys: nil, options: .skipsHiddenFiles)

    @Test(arguments: folders) func isValid(_ folder: URL) throws {
        let manifest = try ExtensionManifest.validated(
            from: Data(contentsOf: folder.appending(path: "extension.json")))
        #expect(manifest.id == folder.lastPathComponent)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: manifest.icon).path))
    }
}
