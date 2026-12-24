import XCTest
@testable import QuotaBar

final class CodexProviderTests: XCTestCase {
    private func credits(_ json: String) throws -> CreditBalance? {
        CreditBalance(try JSON.object(from: Data(#"{"credits": \#(json)}"#.utf8))["credits"])
    }

    /// Writes one session log holding a single `token_count` event and reads it back.
    private func loggedSnapshot(credits: String) throws -> UsageSnapshot? {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("CodexProviderTests-\(UUID().uuidString)")
        let day = home.appendingPathComponent("sessions/2026/12/23", isDirectory: true)
        try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        let event = #"{"timestamp":"2026-12-23T09:26:07.000Z","type":"event_msg","payload":{"type":"token_count","rate_limits":"#
            + #"{"limit_id":"codex","primary":{"used_percent":100.0,"window_minutes":10080,"resets_at":1798338628},"#
            + #""secondary":null,"credits":\#(credits),"plan_type":"pro"}}}"#
        try Data((event + "\n").utf8).write(to: day.appendingPathComponent("rollout-test.jsonl"))
        return SessionLogReader.latestRateLimits(codexHome: home)?.snapshot(tokensToday: nil, sourceNote: "log")
    }

    func testParsesTheUsageAPICreditsObject() throws {
        let balance = try credits("""
        {"approx_cloud_messages": [199, 1242], "approx_local_messages": [1242, 6460], "balance": "4969.0680205000",
         "has_credits": true, "overage_limit_reached": false, "unlimited": false}
        """)
        XCTAssertEqual(balance, .amount(4969.0680205))
    }

    func testAccountsWithoutCreditsHaveNoBalance() throws {
        XCTAssertNil(try credits(#"{"has_credits": false, "unlimited": false, "balance": "0"}"#))
        XCTAssertNil(try credits(#"{"has_credits": true, "unlimited": false, "balance": null}"#))
        XCTAssertNil(try credits("null"))
        XCTAssertNil(CreditBalance(nil))
    }

    func testUnlimitedNeedsNoBalance() throws {
        XCTAssertEqual(try credits(#"{"has_credits": true, "unlimited": true, "balance": null}"#), .unlimited)
        XCTAssertEqual(try credits(#"{"has_credits": false, "unlimited": true}"#), .unlimited)
    }

    func testSessionLogFallbackCarriesTheBalance() throws {
        let snapshot = try XCTUnwrap(loggedSnapshot(credits: #"{"has_credits":true,"unlimited":false,"balance":"7038.7583152500"}"#))
        XCTAssertEqual(snapshot.creditBalance, .amount(7038.75831525))
        XCTAssertEqual(try XCTUnwrap(snapshot.weekly?.usedPercent), 100, accuracy: 0.001)
        XCTAssertNil(try XCTUnwrap(loggedSnapshot(credits: "null")).creditBalance)
    }

    func testFormatsWholeCreditsRoundedDown() {
        let language = L10n.language
        defer { L10n.language = language }
        L10n.language = .simplifiedChinese
        XCTAssertEqual(Format.credits(.amount(4969.99)), "4,969")
        XCTAssertEqual(Format.credits(.unlimited), "不限")
        L10n.language = .english
        XCTAssertEqual(Format.credits(.amount(4969.99)), "4,969")
        XCTAssertEqual(Format.credits(.unlimited), "Unlimited")
    }
}
