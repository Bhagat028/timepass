import Foundation

/// Tasks added in the widget that also belong in the Structured app: what is sent,
/// how the answer is read, and how a sent task is shown once and not twice.
public enum SentTasks {
    /// What Structured's own service needs for a timed task. No time zone is given,
    /// so the task keeps its clock time wherever the Mac is.
    public static func arguments(for task: [String: Any]) -> [String: Any]? {
        guard let name = (task["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
            let day = task["date"] as? String, let start = number(task["start"]),
            let duration = number(task["duration"])
        else { return nil }
        var sent: [String: Any] = [
            "title": name, "day": day, "start_time": start / 60,
            "duration": Int(min(1439, max(5, duration))),
            // Structured refuses a task without an icon, and this one fits any task.
            "symbol": "checklist",
        ]
        if let color = task["color"] as? String,
            color.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
        {
            sent["color"] = color
        }
        return sent
    }

    /// The task as the widget shows it from when Structured has it until this Mac's
    /// copy of Structured has it too. It carries the id that copy will have.
    public static func waiting(_ task: [String: Any], structuredID: String) -> [String: Any] {
        let id = structuredID.lowercased()
        return task.merging([
            "id": "structured:\(id)", "structuredID": id, "source": "structured", "readOnly": true, "repeat": "none",
        ]) { $1 }
    }

    /// Leaves out every waiting task that Structured's copy now has, and those of
    /// days gone by, which were deleted in Structured before they got here.
    public static func stillWaiting(_ waiting: [[String: Any]], structured: [[String: Any]], today: String) -> [[String: Any]] {
        let here = Set(structured.compactMap { ($0["structuredID"] as? String)?.lowercased() })
        return waiting.filter {
            guard let id = $0["structuredID"] as? String, let day = $0["date"] as? String else { return false }
            return !here.contains(id.lowercased()) && day >= today
        }
    }

    /// The id of a task in one of the service's answers, however deep it sits.
    public static func taskID(in answer: Any?, title: String, start: Double? = nil) -> String? {
        if let list = answer as? [Any] {
            for item in list { if let id = taskID(in: item, title: title, start: start) { return id } }
            return nil
        }
        guard let object = answer as? [String: Any] else { return nil }
        let wanted = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = object["id"] as? String, UUID(uuidString: id) != nil,
            (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == wanted,
            start == nil || number(object["start_time"]).map({ abs($0 - start!) < 0.01 }) == true
        {
            return id.lowercased()
        }
        for value in object.values { if let id = taskID(in: value, title: title, start: start) { return id } }
        return nil
    }

    /// The service answers with plain JSON or with a stream of events. Either way,
    /// this is the message that answers request `id`.
    public static func message(in data: Data, id: Int) -> [String: Any]? {
        func answers(_ json: Any?) -> [String: Any]? {
            if let list = json as? [Any] { return list.lazy.compactMap(answers).first }
            guard let object = json as? [String: Any], number(object["id"]) == Double(id) else { return nil }
            return object
        }
        if let json = try? JSONSerialization.jsonObject(with: data) { return answers(json) }
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        for event in text.components(separatedBy: "\n\n") {
            let lines = event.components(separatedBy: "\n").filter { $0.hasPrefix("data:") }
            let body = lines.map { String($0.dropFirst(5)) }.joined(separator: "\n")
            if let found = answers(try? JSONSerialization.jsonObject(with: Data(body.utf8))) { return found }
        }
        return nil
    }

    /// What a tool gave back: its own JSON, or the JSON inside its text.
    public static func content(of result: [String: Any]) -> Any? {
        if let structured = result["structuredContent"] { return structured }
        let parts = result["content"] as? [[String: Any]] ?? []
        return parts.compactMap { part -> Any? in
            guard let text = part["text"] as? String else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(text.utf8))
        }
    }

    private static func number(_ value: Any?) -> Double? { (value as? NSNumber)?.doubleValue }
}
