import Foundation

/// Fires a callback when anything in a directory changes.
///
/// A directory, deliberately, and never a single file. SQLite in WAL mode
/// checkpoints by replacing files, and an NSPersistentCloudKitContainer store can
/// be swapped atomically underneath us; a descriptor opened on the file itself
/// follows the old inode and goes quietly deaf the first time that happens. The
/// containing directory survives all of it.
///
/// Timepass Panel is unsandboxed (ad-hoc signed, no entitlements — see
/// mac/build.sh), so `O_EVTONLY` on another app's container needs no permission
/// and prompts for nothing.
final class FileWatcher {
    private let source: DispatchSourceFileSystemObject
    private let descriptor: Int32
    private let debounce: TimeInterval
    private let onChange: () -> Void
    private var pending: DispatchWorkItem?

    /// Returns nil when the directory can't be opened — a caller that watches an
    /// optional path should treat that as "nothing to watch yet" and try again
    /// once the path exists, rather than as an error.
    init?(directory: URL, debounce: TimeInterval = 2.0, onChange: @escaping () -> Void) {
        let fd = open(directory.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        self.descriptor = fd
        self.debounce = debounce
        self.onChange = onChange
        // .extend and .attrib matter as much as .write here: a WAL append extends
        // without a write event, and an atomic replace lands as rename + attrib.
        self.source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename, .delete, .extend, .attrib],
            queue: .main)

        source.setEventHandler { [weak self] in self?.schedule() }
        // The descriptor is closed here rather than in deinit so it survives
        // exactly as long as the source that reads from it.
        source.setCancelHandler { close(fd) }
        source.resume()
    }

    deinit {
        pending?.cancel()
        source.cancel()
    }

    /// One notification per burst. A CloudKit sync or a WAL checkpoint fires
    /// dozens of events in a few milliseconds, and each one would otherwise cost a
    /// full snapshot-copy plus a SQLite read.
    private func schedule() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }
}
