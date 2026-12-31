import Foundation

/// The question put to a decision model about one app or website, and how much
/// of its answer to believe. Networking stays in the app target.
public enum KindClassifier {
    public static let endpoint = URL(string: "https://openrouter.ai/api/v1/decisions")!
    public static let model = "~typesafe/jev-latest"
    /// Below this the user is asked instead. LinkedIn comes back as "work" at
    /// 0.25; believing that would quietly corrupt every total.
    static let believable = 0.6

    /// Sites where the name answers nothing and only the page does.
    public static let mixed: Set<String> = [
        "site:google.com", "site:youtube.com", "site:reddit.com", "site:linkedin.com",
        "site:x.com", "site:twitter.com", "site:bing.com", "site:duckduckgo.com",
    ]

    /// The page title without the parts that change while nothing else does.
    public static func cleanTitle(_ title: String) -> String? {
        var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        // "(3) Video - YouTube": unread counts.
        if text.hasPrefix("("), let close = text.firstIndex(of: ")"),
            text[text.index(after: text.startIndex)..<close].allSatisfy({ $0.isNumber || $0 == "+" })
        {
            text = String(text[text.index(after: close)...]).trimmingCharacters(in: .whitespaces)
        }
        return text.isEmpty ? nil : String(text.prefix(200))
    }

    /// With a plan the question is "is this what you planned?", not "is this
    /// work?": asked the second way, music during "Listen to music" comes back
    /// as a distraction.
    public static func pageBody(site: String, title: String, plan: String?) -> Data? {
        var state = ["website": site, "page_title": title]
        let distraction = "Entertainment, music videos, sport, celebrities, memes, shopping, gossip, or aimless browsing."
        let work = "Looking something up for a job, learning a skill, making, coding, writing, planning, or meeting."
        let unclear = "The title does not say enough to tell."
        var questions: [String: Any] = [:]
        func choice(_ instructions: String, _ criteria: [String: String]) -> [String: Any] {
            ["type": "choice", "instructions": instructions, "criteria": criteria]
        }
        if let plan = plan?.trimmingCharacters(in: .whitespacesAndNewlines), !plan.isEmpty {
            state["planned_task"] = plan
            questions["kind"] = choice(
                "A person has planned the task in planned_task for right now. Judge the open page by its title. Are they doing what they planned, or something else? The plan may be leisure, such as music, a film or a game: then that leisure is on plan. Task names may be misspelled.",
                [
                    "on_plan": "The page is the planned task itself, or plausibly helps with it.",
                    "other_work": "Not the planned task, but still useful. \(work)",
                    "distraction": "Not the planned task. \(distraction)",
                    "unclear": unclear,
                ])
            questions["plan"] = choice(
                "Is the task in planned_task leisure or work? It may be misspelled.",
                [
                    "leisure": "Rest or fun: music, films, games, social time, a break.",
                    "work": "A job, study, a project, chores, planning, or anything that is not clearly leisure.",
                ])
        } else {
            questions["kind"] = choice(
                "Someone is at their computer trying to get work done. Judge the open page by its title. Is being on this page work or a distraction?",
                ["work": work, "distraction": distraction, "unclear": unclear])
        }
        return try? JSONSerialization.data(withJSONObject: ["model": model, "state": state, "questions": questions])
    }

    /// The verdict on a page. `.unsorted` means the answer was not sure enough.
    public static func pageKind(from data: Data) -> ActivityKind? {
        struct Reply: Decodable {
            struct Answer: Decodable { let choice: String; let probabilities: [String: Double]? }
            let answers: [String: Answer]
        }
        guard let answers = (try? JSONDecoder().decode(Reply.self, from: data))?.answers,
            let odds = answers["kind"]?.probabilities
        else { return nil }
        let onPlan = odds["on_plan"] ?? 0
        let useful = onPlan + (odds["other_work"] ?? 0) + (odds["work"] ?? 0)
        if useful >= believable {
            return onPlan >= useful / 2 && answers["plan"]?.choice == "leisure" ? .planned : .work
        }
        return (odds["distraction"] ?? 0) >= believable ? .distraction : .unsorted
    }

    /// What may be sent, or nil. Addresses on this machine or a private network
    /// mean nothing to a model and say something about the user.
    public static func subject(key: String, name: String) -> String? {
        guard key.hasPrefix("site:") else { return name }
        let host = String(key.dropFirst(5))
        let labels = host.split(separator: ".")
        guard labels.count >= 2, let last = labels.last, !host.contains(":"),
            last.allSatisfy(\.isLetter),
            !["local", "internal", "lan", "home", "corp", "test", "localhost"].contains(String(last))
        else { return nil }
        return host
    }

    public static func body(subject: String) -> Data? {
        try? JSONSerialization.data(
            withJSONObject: [
                "model": model,
                "state": ["app_or_website": subject],
                "questions": [
                    "kind": [
                        "type": "choice",
                        "instructions":
                            "Someone is at their computer trying to get work done. What does time spent in this app or website usually count as?",
                        "criteria": [
                            "work": "Tools for making, studying, planning, coding, writing, meetings, or running the computer.",
                            "distraction":
                                "Entertainment, social feeds, video streaming, gaming, shopping, sport, gossip or news browsing.",
                            "unclear": "Commonly used for both, or not recognisable from its name.",
                        ],
                    ] as [String: Any]
                ],
            ] as [String: Any])
    }

    /// `.unsorted` means "answered, but ask the user"; nil means no usable answer.
    public static func kind(from data: Data) -> ActivityKind? {
        struct Reply: Decodable {
            struct Answer: Decodable { let choice: String; let confidence: Double? }
            let answers: [String: Answer]
        }
        guard let answer = (try? JSONDecoder().decode(Reply.self, from: data))?.answers["kind"] else { return nil }
        guard (answer.confidence ?? 0) >= believable else { return .unsorted }
        return ActivityKind(rawValue: answer.choice) ?? .unsorted
    }
}
