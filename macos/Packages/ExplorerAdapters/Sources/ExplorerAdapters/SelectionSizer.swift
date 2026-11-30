import Foundation
import ExplorerDomain

/// Everything found under a set of items, the items themselves included.
public struct SelectionSummary: Equatable {
    public var bytes: UInt64 = 0
    public var files = 0
    public var folders = 0
    public init(bytes: UInt64 = 0, files: Int = 0, folders: Int = 0) {
        self.bytes = bytes
        self.files = files
        self.folders = folders
    }
}

/// The collective size of a selection, folders walked recursively.
public enum SelectionSizer {
    /// Adds up `items`. Symbolic links count as links and are never followed, so a cycle cannot loop;
    /// entries that cannot be read are skipped. Items with no local path count by their listed size.
    /// Returns nil if `token` was cancelled. Blocking: run it off the main thread.
    public static func summarize(_ items: [FileItem], token: CancellationToken) -> SelectionSummary? {
        var total = SelectionSummary()
        let keys: [URLResourceKey] = [.fileSizeKey, .isDirectoryKey, .isSymbolicLinkKey]
        for item in items {
            if token.isCancelled { return nil }
            guard let path = item.location.localPath else {
                if item.isDirectory { total.folders += 1 } else { total.files += 1; total.bytes += item.size }
                continue
            }
            let root = URL(fileURLWithPath: path)
            let values = try? root.resourceValues(forKeys: Set(keys))
            guard values?.isDirectory == true, values?.isSymbolicLink != true else {
                total.files += 1
                total.bytes += UInt64(max(values?.fileSize ?? 0, 0))
                continue
            }
            total.folders += 1
            let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true })
            while let url = walker?.nextObject() as? URL {
                if token.isCancelled { return nil }
                guard let entry = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                if entry.isDirectory == true && entry.isSymbolicLink != true {
                    total.folders += 1
                } else {
                    total.files += 1
                    total.bytes += UInt64(max(entry.fileSize ?? 0, 0))
                }
            }
        }
        return total
    }
}
