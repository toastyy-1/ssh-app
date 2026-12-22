nonisolated enum TmuxName {
    static func firstFree(_ name: String, used: [String]) -> String {
        guard used.contains(name) else { return name }
        var number = 2
        while used.contains("\(name)-\(number)") { number += 1 }
        return "\(name)-\(number)"
    }
}
