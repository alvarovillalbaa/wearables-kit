import Foundation

/// A document still has to pass WebKit's main-frame and exact file checks.
/// These fields correlate independent asynchronous operations, not credentials.
struct JournalRequest {
    let action: String
    let app: String
    let id: String
    let context: String
    let issuedAt: Int64
    let expiresAt: Int64

    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    init?(_ data: [String: Any], expectedApp: String, now: Int64 = Self.now) {
        guard ["memory", "travel", "workbench"].contains(expectedApp),
              (data["version"] as? Int) == 1, data["origin"] as? String == "file://",
              data["app"] as? String == expectedApp,
              let action = data["action"] as? String, ["photo","cancel","embed"].contains(action),
              action != "embed" || expectedApp == "memory",
              let context = data["context"] as? String, !context.isEmpty, context.utf16.count <= 256,
              let id = data["request"] as? String, UUID(uuidString: id) != nil,
              let issued = data["issuedAt"] as? Int64,
              let expires = data["expiresAt"] as? Int64,
              issued >= 0, issued <= now, now < expires,
              expires - issued <= (action == "embed" ? 10_000 : 75_000) else { return nil }
        self.action = action
        self.app = expectedApp
        self.id = id
        self.context = context
        self.issuedAt = issued
        self.expiresAt = expires
    }

    var envelope: [String: Any] {
        ["version": 1, "app": app, "origin": "file://", "context": context,
         "request": id, "issuedAt": issuedAt, "expiresAt": expiresAt]
    }

    var live: Bool { (issuedAt..<expiresAt).contains(Self.now) }

    func matches(_ other: JournalRequest?) -> Bool {
        guard let other else { return false }
        return app == other.app && id == other.id && context == other.context
            && issuedAt == other.issuedAt && expiresAt == other.expiresAt
    }
}
