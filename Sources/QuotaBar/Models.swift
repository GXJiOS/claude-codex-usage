import Foundation

enum ProviderKind: String, CaseIterable, Codable, Sendable {
    case claude
    case codex
    case gemini

    /// One-letter tag shown in the menu bar.
    var shortLabel: String {
        switch self {
        case .claude: return "C"
        case .codex: return "X"
        case .gemini: return "G"
        }
    }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .gemini: return "Gemini"
        }
    }

    /// The command that signs this provider's CLI in, shown on the account page.
    var signInCommand: String {
        switch self {
        case .claude: return "claude"
        case .codex: return "codex login"
        case .gemini: return "agy"
        }
    }

    /// The single window shown in the menu bar: Claude always its session; Codex and
    /// Gemini their session, or the weekly window when no session window is reported.
    func menuBarWindow(in snapshot: UsageSnapshot) -> UsageWindow? {
        switch self {
        case .claude: return snapshot.session
        case .codex, .gemini: return snapshot.session ?? snapshot.weekly
        }
    }
}

struct UsageWindow: Sendable {
    let usedPercent: Double
    let resetsAt: Date?
}

struct LabeledWindow: Sendable {
    let label: String
    let window: UsageWindow
}

/// Banked "full reset" credits Codex hands out; each one wipes the current rate-limit windows.
struct ResetCredits: Sendable {
    let availableCount: Int
    let earliestExpiry: Date?
}

/// Prepaid Codex credits, as the `credits` object of the usage API and of the session log
/// describes them. Nil for accounts without credits.
enum CreditBalance: Equatable, Sendable {
    case amount(Double)
    case unlimited

    init?(_ value: Any?) {
        guard let object = value as? [String: Any] else { return nil }
        if object["unlimited"] as? Bool == true {
            self = .unlimited
        } else if object["has_credits"] as? Bool == true, let balance = JSON.double(object["balance"]) {
            self = .amount(balance)
        } else {
            return nil
        }
    }
}

struct UsageSnapshot: Sendable {
    /// Rolling ~5 hour window.
    let session: UsageWindow?
    /// Rolling ~7 day window.
    let weekly: UsageWindow?
    /// Extra windows worth listing in the menu (e.g. Claude's per-model weekly caps).
    let extras: [LabeledWindow]
    let planLabel: String?
    /// Signed-in account, shown at the right of the provider header.
    let accountLabel: String?
    let resetCredits: ResetCredits?
    let creditBalance: CreditBalance?
    /// Tokens consumed today according to this Mac's local transcripts.
    let tokensToday: Int?
    let fetchedAt: Date
    /// Shown in the menu when the numbers did not come straight from the live API.
    let sourceNote: String?

    init(session: UsageWindow?, weekly: UsageWindow?, extras: [LabeledWindow] = [], planLabel: String?,
         accountLabel: String? = nil, resetCredits: ResetCredits? = nil, creditBalance: CreditBalance? = nil,
         tokensToday: Int? = nil, fetchedAt: Date, sourceNote: String?) {
        self.session = session
        self.weekly = weekly
        self.extras = extras
        self.planLabel = planLabel
        self.accountLabel = accountLabel
        self.resetCredits = resetCredits
        self.creditBalance = creditBalance
        self.tokensToday = tokensToday
        self.fetchedAt = fetchedAt
        self.sourceNote = sourceNote
    }
}

struct ProviderStatus: Sendable {
    var snapshot: UsageSnapshot?
    var errorMessage: String?
    var isLoading = false
    var providerError: ProviderError?
    var retryAt: Date?

    var localizedErrorMessage: String? {
        if let retryAt { return L("Rate limited; next try %@", Format.time(retryAt)) }
        if let providerError { return providerError.errorDescription }
        return errorMessage.map { L($0) }
    }
}

enum ProviderError: LocalizedError, Sendable {
    case notLoggedIn(String)
    case tokenExpired(String)
    case rateLimited
    case http(status: Int, body: String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notLoggedIn(let hint): return L("Not logged in. %@", L(hint))
        case .tokenExpired(let hint): return L("Token expired. %@", L(hint))
        case .rateLimited: return L("Usage API rate-limited this app; backing off.")
        case .http(let status, let body): return L("HTTP %d: %@", status, body)
        case .decoding(let detail): return L("Unexpected response: %@", detail)
        }
    }
}

protocol UsageProvider: Sendable {
    var kind: ProviderKind { get }
    func fetch() async throws -> UsageSnapshot
}

/// Whether percentages are shown as consumed quota or what is still available.
enum DisplayMode: String, Sendable {
    case used
    case remaining

    private static let defaultsKey = "displayMode"

    static func load() -> DisplayMode {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(DisplayMode.init(rawValue:)) ?? .used
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: Self.defaultsKey)
    }

    func value(usedPercent: Double) -> Double {
        self == .used ? usedPercent : max(0, 100 - usedPercent)
    }
}
