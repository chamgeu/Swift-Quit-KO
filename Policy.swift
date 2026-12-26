// Swift Quit KO — modified 2026-12-26. Based on Swift Quit by Johnny Baird, GPL-3.0.
import Foundation

struct Target: Codable, Identifiable, Equatable {
    let id: String
    let name: String
}

struct Rules: Codable, Equatable {
    var enabled = true
    var selectedOnly = true
    var delay = 2
    var included: [Target] = []
    var excluded = [
        Target(id: "com.kakao.KakaoTalkMac", name: "카카오톡"),
        Target(id: "com.tinyspeck.slackmacgap", name: "Slack"),
        Target(id: "com.hnc.Discord", name: "Discord"),
        Target(id: "com.apple.Music", name: "음악"),
        Target(id: "com.spotify.client", name: "Spotify"),
        Target(id: "com.apple.MobileSMS", name: "메시지"),
        Target(id: "com.apple.mail", name: "Mail"),
        Target(id: "us.zoom.xos", name: "zoom.us"),
        Target(id: "com.microsoft.teams2", name: "Microsoft Teams")
    ]
    static let protectedIDs: Set<String> = [
        "ca.brawer.ubar", "com.apple.finder", "com.apple.spotlight",
        "com.apple.dock", "com.apple.systemuiserver", "com.apple.loginwindow",
        "com.apple.controlcenter", "onebadidea.swift-quit", "local.syk.swiftquitko"
    ]

    var list: [Target] {
        get { selectedOnly ? included : excluded }
        set {
            if selectedOnly { included = newValue } else { excluded = newValue }
        }
    }

    func allows(_ id: String) -> Bool {
        guard enabled, !id.isEmpty, !Self.protectedIDs.contains(id.lowercased()) else { return false }
        return selectedOnly == list.contains { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }
}

enum WindowCheck: Equatable {
    case unknown, remaining, empty

    static func evaluate(accessible: Int?, system: Int?) -> Self {
        guard let accessible, let system else { return .unknown }
        return accessible == 0 && system == 0 ? .empty : .remaining
    }
}

// A different generation invalidates all scheduled checks after a new window or rule change.
struct CloseAttempt {
    private(set) var generation = 0
    private var confirmed = false

    mutating func reset() {
        generation += 1
        confirmed = false
    }

    mutating func check(_ token: Int, _ state: WindowCheck) -> Bool {
        guard token == generation else { return false }
        guard state == .empty else {
            reset()
            return false
        }
        if confirmed {
            reset()
            return true
        }
        confirmed = true
        return false
    }
}
