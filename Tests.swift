import Foundation

@main
struct Tests {
    static func main() throws {
        var rules = Rules()
        let korean = Target(id: "kr.test.editor", name: "한글 #1")
        precondition(!rules.allows(korean.id))
        rules.list.append(korean)
        precondition(rules.allows("KR.TEST.editor"))
        precondition(!rules.allows("org.another"))
        rules.selectedOnly = false
        precondition(!rules.allows("com.apple.finder"))
        precondition(!rules.allows("ca.brawer.uBar"))
        precondition(!rules.allows("com.apple.Music"))
        precondition(rules.allows("org.another"))
        rules.list.append(korean)
        precondition(!rules.allows(korean.id))
        rules.selectedOnly = true
        precondition(rules.allows(korean.id))
        rules.enabled = false
        precondition(!rules.allows(korean.id))
        let restored = try JSONDecoder().decode(Rules.self, from: JSONEncoder().encode(rules))
        precondition(restored == rules)
        precondition(WindowCheck.evaluate(accessible: nil, system: 0) == .unknown)
        precondition(WindowCheck.evaluate(accessible: 0, system: nil) == .unknown)
        precondition(WindowCheck.evaluate(accessible: 0, system: 1) == .remaining)
        precondition(WindowCheck.evaluate(accessible: 1, system: 0) == .remaining)
        precondition(WindowCheck.evaluate(accessible: 0, system: 0) == .empty)
        var attempt = CloseAttempt()
        precondition(!attempt.check(0, .empty))
        attempt.reset()
        precondition(!attempt.check(0, .empty))
        precondition(!attempt.check(1, .empty))
        precondition(!attempt.check(1, .remaining))
        precondition(!attempt.check(1, .empty))
        precondition(!attempt.check(2, .unknown))
        precondition(!attempt.check(3, .empty))
        precondition(attempt.check(3, .empty))
        precondition(!attempt.check(3, .empty))
        print("PASS: 25 policy, persistence, cross-check and cancellation assertions")
    }
}
