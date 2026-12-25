import Foundation

/// Two files side by side: `sessions.json` is the history, `active.json` is the
/// session currently in flight. `active.json` existing at launch means the app
/// died without finishing — that is how an interrupted session is detected.
public struct SessionLog {
    private let directory: URL
    private var historyURL: URL { directory.appendingPathComponent("sessions.json") }
    private var activeURL: URL { directory.appendingPathComponent("active.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    public static var defaultDirectory: URL { BlockStore.defaultDirectory }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    /// One bad record costs that record, not the history. A file that is damaged
    /// throughout reads as empty rather than throwing: it must never stop a
    /// session from starting.
    public func all() -> [SessionRecord] {
        (try? Data(contentsOf: historyURL)).map(Self.readable(in:)) ?? []
    }

    /// Never writes over records it could not read: a damaged file is copied
    /// aside first. If that fails, losing this one record beats losing them all.
    public func append(_ record: SessionRecord) {
        var records: [SessionRecord] = []
        if FileManager.default.fileExists(atPath: historyURL.path) {
            guard let data = try? Data(contentsOf: historyURL) else {
                NSLog("TimepassPanel: sessions.json could not be read, so it was left alone")
                return
            }
            if (try? Self.decoder.decode([SessionRecord].self, from: data)) == nil, !setAside(data) {
                NSLog("TimepassPanel: sessions.json is damaged and could not be copied, so it was left alone")
                return
            }
            records = Self.readable(in: data)
        }
        records.append(record)
        write(records, to: historyURL)
    }

    private struct MaybeRecord: Decodable {
        let record: SessionRecord?
        init(from decoder: Decoder) throws { record = try? SessionRecord(from: decoder) }
    }

    private static func readable(in data: Data) -> [SessionRecord] {
        ((try? decoder.decode([MaybeRecord].self, from: data)) ?? []).compactMap(\.record)
    }

    private func setAside(_ data: Data) -> Bool {
        let name = "sessions-damaged-\(Int(Date().timeIntervalSince1970 * 1000)).json"
        return (try? data.write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)) != nil
    }

    /// Pass nil to clear it, which is what ending a session cleanly does.
    public func saveActive(_ session: Session?) {
        guard let session else {
            try? FileManager.default.removeItem(at: activeURL)
            return
        }
        ensureDirectory()
        guard let data = try? Self.encoder.encode(session) else { return }
        try? data.write(to: activeURL, options: .atomic)
    }

    public func loadActive() -> Session? {
        guard let data = try? Data(contentsOf: activeURL) else { return nil }
        return try? Self.decoder.decode(Session.self, from: data)
    }

    private func write(_ records: [SessionRecord], to url: URL) {
        ensureDirectory()
        guard let data = try? Self.encoder.encode(records) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory,
                                                 withIntermediateDirectories: true)
    }
}
