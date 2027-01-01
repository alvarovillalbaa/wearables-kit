import Foundation

@main
struct RequestChecks {
    static func main() throws {
        let start = JournalRequest.now
        let photo: [String: Any] = ["version": 1, "origin": "file://", "app": "workbench",
            "action": "photo", "context": "step-3", "request": UUID().uuidString,
            "issuedAt": start, "expiresAt": start + 75_000]
        let bytes = try JSONSerialization.data(withJSONObject: photo)
        let message = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        func parse(_ changes: [String: Any] = [:], at now: Int64 = start) -> JournalRequest? {
            JournalRequest(message.merging(changes) { _, value in value }, expectedApp: "workbench", now: now)
        }
        let first = parse()!
        precondition(first.live && first.matches(parse(["action": "cancel"])))
        precondition(!first.matches(parse(["context": "step-4"])))
        precondition(!first.matches(parse(["request": UUID().uuidString])))
        precondition(parse(at: start + 75_000) == nil)
        precondition(parse(at: start - 1) == nil)
        for changes in [["app": "travel"], ["action": "embed"], ["origin": "https://example.test"],
                        ["version": 2], ["request": "invalid"], ["expiresAt": start + 75_001]] as [[String:Any]] {
            precondition(parse(changes) == nil)
        }
        let embed = message.merging(["app": "memory", "action": "embed", "expiresAt": start + 10_000])
            { _, new in new }
        let request = JournalRequest(embed, expectedApp: "memory", now: start)!
        precondition(!first.matches(request))
        precondition(request.envelope["app"] as? String == "memory")
        print("Native request checks OK")
    }
}
