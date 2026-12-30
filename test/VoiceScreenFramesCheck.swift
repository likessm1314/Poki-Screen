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
        let snapshot = Store.Frame(jpeg: bytes, width: 390, height: 844, bundle: "test", captured: 2, revision: UUID())
        var pace = ScreenPace()
        precondition(pace.begin(snapshot, now: 2.01))
        precondition(!pace.begin(snapshot, now: 2.02))
        pace.finish(snapshot, success: true, now: 3)
        let duplicate = Store.Frame(jpeg: bytes, width: 390, height: 844, bundle: "test", captured: 7, revision: UUID())
        precondition(!pace.begin(duplicate, now: 7.1))
        let change = Store.Frame(jpeg: Data([9]), width: 390, height: 844, bundle: "test", captured: 7, revision: UUID())
        precondition(pace.begin(change, now: 7.1))
        pace.finish(change, success: false, now: 8)
        precondition(pace.done == 1 && pace.failures == 1 && !pace.inFlight)
        var notes = ScreenNotes()
        for i in 0...4 { notes.insert(String(i), now: Double(i)) }
        precondition(notes.recent(5) == ["2", "3", "4"])
        notes.expire(65)
        precondition(notes.recent(65).isEmpty)
        precondition(QuickClause.parse("打开淘宝") == nil)
        precondition(QuickClause.parse("打开淘宝，搜索耳机")?.remainder == "搜索耳机")
        precondition(QuickClause.parse("打开淘宝搜索耳")?.command == "打开淘宝")
        precondition(QuickClause.parse("Open Notes and write hello")?.remainder == "write hello")
        precondition(QuickClause.parse("打开淘宝闪购，搜索") == nil)
        precondition(QuickClause.parse("别打开淘宝，搜索") == nil)
        precondition(QuickClause.parse("打开淘宝，等等不要了") == nil)
        precondition(QuickClause.parse("发送消息给小张") == nil)
        precondition(QuickClause.parse("打开微信，然后给他发消息")?.command == "打开微信")
        precondition(QuickClause.parse("打开淘宝", final: true)?.remainder == "")
        precondition(QuickClause.parse("打开淘宝然后")?.command == "打开淘宝")
        precondition(QuickClause.parse("打开淘宝，然后搜耳机")?.remainder == "搜耳机")
        precondition(QuickClause.parse("帮我打开微信，")?.command == "打开微信")
        precondition(QuickClause.parse("打开微信，还是算了") == nil)
        precondition(QuickClause.parse("打开微信，取消") == nil)
        precondition(QuickClause.parse("打开微信，然后付款吗") == nil)
        precondition(QuickClause.parse("打开淘宝的订单") == nil)
        precondition(QuickClause.parse("请问能打开淘宝吗") == nil)
        precondition(QuickClause.parse("先打开支付宝，等一下") == nil)
        precondition(QuickClause.parse("打开微信，输入123")?.command == "打开微信")
        precondition(QuickClause.parse("Open Maps then find a cafe")?.remainder == "find a cafe")
        print("Shared display, pacing and first-clause checks passed")
    }
}
