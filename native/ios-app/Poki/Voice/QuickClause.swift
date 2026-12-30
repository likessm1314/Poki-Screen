import Foundation

/// Only start a reversible app launch. The rest of the utterance, including all
/// typing, navigation inside the app and confirmation, belongs to the final turn.
struct QuickClause: Equatable {
    let command: String
    let remainder: String

    private static let apps = ["淘宝", "淘寶", "京东", "京東", "美团", "美團", "微信", "支付宝", "支付寶",
                               "备忘录", "備忘錄", "计算器", "計算機", "地图", "地圖", "小红书", "小紅書",
                               "抖音", "哔哩哔哩", "浏览器", "瀏覽器", "设置", "設定", "相册", "相簿", "照片",
                               "天气", "天氣", "日历", "日曆", "Safari", "Taobao", "Maps", "Notes", "Calculator"]
    private static let separators = CharacterSet(charactersIn: "，,。.;；、：: ").union(.whitespaces)
    private static let transitions = ["然后", "然後", "接着", "接著", "再", "并且", "並且", "并", "並", "and then ", "then ", "and "]
    private static let verbs = ["搜索", "搜一下", "查找", "查一下", "帮我", "幫我", "看看", "找到", "进入", "進入",
                                "点击", "點擊", "输入", "輸入", "新建", "写下", "寫下", "计算", "計算", "search ", "find "]

    static func parse(_ input: String, final: Bool = false) -> QuickClause? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        guard text.count <= 160,
              !["不要", "别开", "別開", "不是", "算了", "取消", "等等", "停下", "等一下", "不对", "不對",
                "别动", "別動", "不用", "撤销", "吗", "嗎", "？", "?", "don't", "cancel", "instead", "stop "]
                .contains(where: { lower.contains($0) }),
              let prefix = ["帮我打开", "幫我打開", "请打开", "請打開", "先打开", "先打開", "打开", "打開", "open "]
                .first(where: { lower.hasPrefix($0) }) else { return nil }
        let tail = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        guard let name = apps.first(where: { tail.lowercased().hasPrefix($0.lowercased()) }) else { return nil }
        let raw = String(tail.dropFirst(name.count))
        let command = (prefix == "open " ? "open " : (prefix.hasSuffix("打開") ? "打開" : "打开")) + name
        if raw.isEmpty { return final ? QuickClause(command: command, remainder: "") : nil }
        let separated = raw.trimmingCharacters(in: separators)
        var rest = separated
        let transition = transitions.first(where: { rest.lowercased().hasPrefix($0) })
        if let transition { rest = String(rest.dropFirst(transition.count)).trimmingCharacters(in: separators) }
        guard raw.first.map({ "，,。.;；、：:".contains($0) }) == true || transition != nil ||
              verbs.contains(where: { rest.lowercased().hasPrefix($0) }) else { return nil }
        return QuickClause(command: command, remainder: rest)
    }
}
