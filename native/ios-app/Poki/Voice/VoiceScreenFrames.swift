import Foundation

/// Confined to the voice session's main actor. Only the newest frame is retained.
struct VoiceScreenFrames {
    static let interval: TimeInterval = 0.5
    static let maxAge: TimeInterval = 0.85

    struct Frame {
        let jpeg: Data
        let width: Int
        let height: Int
        let bundle: String
        let captured: TimeInterval
        let revision: UUID
    }

    enum Revision: Equatable {
        case off, waiting, ready(UUID)

        func canReuse(_ other: Self) -> Bool {
            self != .waiting && self == other
        }
    }

    private var latest: Frame?
    private var after = -TimeInterval.infinity

    mutating func expire(at time: TimeInterval) {
        if let latest, time - latest.captured > Self.maxAge { self.latest = nil }
    }

    mutating func invalidate(at time: TimeInterval) {
        after = max(after, time)
        latest = nil
    }

    mutating func insert(_ jpeg: Data, width: Int, height: Int, bundle: String,
                         captured: TimeInterval, now: TimeInterval) {
        guard captured > after, captured > (latest?.captured ?? -.infinity),
              captured <= now, now - captured <= Self.maxAge,
              !bundle.isEmpty, width > 0, height > 0, !jpeg.isEmpty else { return }
        let previous = fresh(at: now)
        let revision: UUID
        if let previous, previous.bundle == bundle, previous.width == width,
           previous.height == height, previous.jpeg == jpeg {
            revision = previous.revision
        } else {
            revision = UUID()
        }
        latest = Frame(jpeg: jpeg, width: width, height: height, bundle: bundle,
                       captured: captured, revision: revision)
    }

    func fresh(at now: TimeInterval) -> Frame? {
        guard let latest, now >= latest.captured, now - latest.captured <= Self.maxAge else { return nil }
        return latest
    }

    func revision(at now: TimeInterval) -> Revision {
        guard let frame = fresh(at: now) else { return .waiting }
        return .ready(frame.revision)
    }

    func matching(_ token: Revision, bundle: String?, width: Double, height: Double, now: TimeInterval) -> Frame? {
        guard let frame = fresh(at: now), token == .ready(frame.revision), frame.bundle == bundle,
              width.rounded() == Double(frame.width), height.rounded() == Double(frame.height) else { return nil }
        return frame
    }

    /// No change for text-only reads, full resolution, pane selection or unknown argument shapes.
    static func treeArguments(_ arguments: String) -> String? {
        guard var object = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) as? [String: Any],
              Set(object.keys).isSubset(of: ["picture", "full", "light"]),
              object["picture"] == nil || object["picture"] as? Bool == true,
              object["full"] == nil || object["full"] as? Bool == false else { return nil }
        object["picture"] = false
        guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

// One live observation at a time. Keep only the latest candidate, never a queue of old screens.
struct ScreenPace {
    private var last: Int?
    private var bundle = ""
    private var next: TimeInterval = 0
    private(set) var failures = 0
    private(set) var inFlight = false
    private(set) var done = 0
    private(set) var limitReached = false

    mutating func begin(_ frame: VoiceScreenFrames.Frame, now: TimeInterval) -> Bool {
        guard !limitReached, !inFlight, now >= next,
              now >= frame.captured, now - frame.captured <= VoiceScreenFrames.maxAge,
              frame.bundle != bundle || last != frame.jpeg.hashValue else { return false }
        next = now + 4
        inFlight = true
        return true
    }

    mutating func skip() {
        inFlight = false
    }

    mutating func finish(_ frame: VoiceScreenFrames.Frame, success: Bool, now: TimeInterval) {
        guard inFlight else { return }
        inFlight = false
        if success {
            last = frame.jpeg.hashValue
            bundle = frame.bundle
            failures = 0
            done += 1
            limitReached = done >= 60
        } else {
            failures += 1
            next = now + (failures == 1 ? 12 : 30)
            limitReached = failures >= 3
        }
    }
}

struct ScreenNotes {
    private var notes: [(time: TimeInterval, text: String)] = []
    mutating func insert(_ text: String, now: TimeInterval) {
        let line = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(240))
        guard !line.isEmpty else { return }
        if notes.last?.text == line { notes.removeLast() }
        notes.append((now, line))
        if notes.count > 3 { notes.removeFirst() }
    }
    mutating func expire(_ now: TimeInterval) {
        notes.removeAll { $0.time > now || now - $0.time > 60 }
    }
    func recent(_ now: TimeInterval) -> [String] {
        notes.filter { $0.time <= now && now - $0.time <= 60 }.map { $0.text }
    }
}
