import Foundation

enum PlistFileWriter {
    static func write(_ output: Data, to destination: URL, original: Data?) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(
            writingItemAt: destination, options: .forReplacing, error: &coordinationError
        ) { url in
            result = Result {
                if let original {
                    guard try Data(contentsOf: url) == original else {
                        throw PlistEditError.changedOnDisk
                    }
                }
                try output.write(to: url, options: .atomic)
            }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        try result.get()
    }
}
