import XCTest

extension XCTestCase {
    /// A unique name for a test's settings directory in Application Support.
    /// The directory is removed when the test finishes, whether it passed or failed.
    func makeAppDirectoryName() -> String {
        let name = "MLXServerManagerTests-\(UUID().uuidString)"
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first
        if let directory = applicationSupport?.appendingPathComponent(name, isDirectory: true) {
            addTeardownBlock {
                try? FileManager.default.removeItem(at: directory)
            }
        }
        return name
    }
}
