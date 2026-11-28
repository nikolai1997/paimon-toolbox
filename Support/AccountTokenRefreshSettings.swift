import Foundation

protocol AccountTokenRefreshStoring: AnyObject {
    func lastRefreshDate(accountID: String) -> Date?
    func setLastRefreshDate(_ date: Date, accountID: String)
    func needsReauthentication(accountID: String) -> Bool
    func setNeedsReauthentication(_ required: Bool, accountID: String)
}

enum AccountTokenRefreshSettings {
    static let lastRefreshPrefix = "account.tokenRefresh.lastRefresh"
    static let reauthenticationPrefix = "account.tokenRefresh.needsReauthentication"
    static let minimumRefreshInterval: TimeInterval = 60 * 60 * 24
}

final class UserDefaultsAccountTokenRefreshStore: AccountTokenRefreshStoring {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func lastRefreshDate(accountID: String) -> Date? {
        let value = defaults.double(forKey: key(for: accountID))
        guard value > 0 else { return nil }
        return Date(timeIntervalSince1970: value)
    }

    func setLastRefreshDate(_ date: Date, accountID: String) {
        defaults.set(date.timeIntervalSince1970, forKey: key(for: accountID))
    }

    func needsReauthentication(accountID: String) -> Bool {
        defaults.bool(forKey: "\(AccountTokenRefreshSettings.reauthenticationPrefix).\(accountID)")
    }

    func setNeedsReauthentication(_ required: Bool, accountID: String) {
        let key = "\(AccountTokenRefreshSettings.reauthenticationPrefix).\(accountID)"
        if required {
            defaults.set(true, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private func key(for accountID: String) -> String {
        "\(AccountTokenRefreshSettings.lastRefreshPrefix).\(accountID)"
    }
}
