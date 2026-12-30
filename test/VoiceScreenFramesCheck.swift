import Foundation

@main
struct VoiceScreenFramesCheck {
    static func main() throws {
        typealias Store = VoiceScreenFrames
        var frames = Store()
        let bytes = Data([1, 2])
        func insert(_ time: Double, image: Data = Data([1, 2]), app: String = "example") {
            frames.insert(image, width: 390, height: 844, bundle: app, captured: time, now: time + 0.01)
        }
        precondition(Store.interval == 0.5)
        precondition(Store.Revision.off.canReuse(.off))
        precondition(!Store.Revision.waiting.canReuse(.waiting))
        precondition(frames.revision(at: 0) == .waiting)
        insert(1)
        let token = frames.revision(at: 1.01)
        precondition(!token.canReuse(.off))
        precondition(frames.fresh(at: 0.99) == nil)
        precondition(frames.fresh(at: 1.86) == nil)
        insert(1.5)
        precondition(token.canReuse(frames.revision(at: 1.7)))
        precondition(frames.matching(token, bundle: "example", width: 390, height: 844, now: 2)?.jpeg == bytes)
        precondition(frames.matching(token, bundle: "other", width: 390, height: 844, now: 2) == nil)
        precondition(frames.matching(token, bundle: "example", width: 844, height: 390, now: 2) == nil)
        insert(2, image: Data([3]))
        precondition(!token.canReuse(frames.revision(at: 2.1)))
        let changed = frames.revision(at: 2.1)
        insert(2.5, image: Data([3]), app: "other")
        precondition(!changed.canReuse(frames.revision(at: 2.55)))
        frames.invalidate(at: 3)
        insert(2.9)
        precondition(frames.fresh(at: 3) == nil)
        insert(3.5)
        precondition(!token.canReuse(frames.revision(at: 3.6)))
        let fresh = frames.revision(at: 3.6)
        frames.expire(at: 4.5)
        precondition(frames.fresh(at: 3.7) == nil)
        insert(5)
        precondition(!fresh.canReuse(frames.revision(at: 5.01)))
        for args in [#"{"picture":false}"#, #"{"picture":"full"}"#, #"{"pane":"right"}"#,
                     #"{"full":true}"#, #"{"unexpected":true}"#, "bad"] {
            precondition(Store.treeArguments(args) == nil)
        }
        for args in ["{}", #"{"light":false,"full":false,"picture":true}"#] {
            let json = Store.treeArguments(args)!
            let tree = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Bool]
            precondition(tree["picture"] == false)
            if args != "{}" { precondition(tree["light"] == false && tree["full"] == false) }
        }
        print("Voice frame checks passed")
    }
}
