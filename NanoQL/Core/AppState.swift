import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    @Published var profiles: [ServerProfile] = []
    @Published var currentProfileID: String? = nil
    @Published var isLoggedIn: Bool = false
    @Published var loginError: String? = nil
    @Published var needsTwoFactor: Bool = false

    @Published var dashboardSupported: Bool = true
    @Published var cronFilterStatuses: Set<Int>? = nil
    @Published var switchingProfileID: String? = nil
    @Published var switchError: String? = nil
    @Published var dashboardReloadTrigger = 0

    private(set) var api: APIClient? = nil

    private let profilesKey = "nanoql.profiles"
    private let currentKey = "nanoql.currentProfile"

    init() {
        loadProfiles()
        if let id = currentProfileID {
            dashboardSupported = effectiveDashboardSupported(id)
        }
        if let id = currentProfileID, let p = profiles.first(where: { $0.id == id }) {
            api = APIClient(profile: p)

            if api?.hasValidToken == true { isLoggedIn = true }
        }
    }

    var currentProfile: ServerProfile? {
        profiles.first { $0.id == currentProfileID }
    }

    func loadProfiles() {
        if let data = UserDefaults.standard.data(forKey: profilesKey),
           let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) {
            profiles = decoded
        }
        currentProfileID = UserDefaults.standard.string(forKey: currentKey)
        if currentProfileID == nil { currentProfileID = profiles.first?.id }
    }

    func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: profilesKey)
        }
        UserDefaults.standard.set(currentProfileID, forKey: currentKey)
    }

    func addProfile(_ p: ServerProfile, password: String, clientSecret: String, certPassword: String) {
        profiles.append(p)
        if !password.isEmpty { KeychainStore.set(password, for: KeychainStore.passwordKey(p.id)) }
        if !clientSecret.isEmpty { KeychainStore.set(clientSecret, for: KeychainStore.secretKey(p.id)) }
        if !certPassword.isEmpty { KeychainStore.set(certPassword, for: KeychainStore.certPasswordKey(p.id)) }
        saveProfiles()
    }

    func updateProfile(_ p: ServerProfile, password: String?, clientSecret: String?, certPassword: String?) {
        if let idx = profiles.firstIndex(where: { $0.id == p.id }) {
            profiles[idx] = p
        }
        if let password, !password.isEmpty { KeychainStore.set(password, for: KeychainStore.passwordKey(p.id)) }
        if let clientSecret, !clientSecret.isEmpty { KeychainStore.set(clientSecret, for: KeychainStore.secretKey(p.id)) }
        if let certPassword, !certPassword.isEmpty { KeychainStore.set(certPassword, for: KeychainStore.certPasswordKey(p.id)) }
        saveProfiles()
        if p.id == currentProfileID { api?.updateProfile(p) }
    }

    func deleteProfile(_ p: ServerProfile) {
        profiles.removeAll { $0.id == p.id }
        KeychainStore.delete(KeychainStore.passwordKey(p.id))
        KeychainStore.delete(KeychainStore.secretKey(p.id))
        KeychainStore.delete(KeychainStore.certPasswordKey(p.id))
        KeychainStore.delete(KeychainStore.tokenKey(p.id))
        KeychainStore.delete(KeychainStore.tokenExpiryKey(p.id))
        TLSManager.shared.removeCert(profileID: p.id)
        TLSManager.shared.removeCA(profileID: p.id)
        if currentProfileID == p.id {
            currentProfileID = profiles.first?.id
            isLoggedIn = false
            api = currentProfile.map { APIClient(profile: $0) }
        }
        saveProfiles()
    }

    func switchTo(_ p: ServerProfile) async {
        switchingProfileID = p.id
        switchError = nil
        defer { switchingProfileID = nil }

        if let old = api { Task { await old.logout() } }
        currentProfileID = p.id
        dashboardSupported = effectiveDashboardSupported(p.id)
        api = APIClient(profile: p)
        isLoggedIn = false
        needsTwoFactor = false
        saveProfiles()
        await attemptLogin()

        if let idx = profiles.firstIndex(where: { $0.id == p.id }) {
            profiles[idx].status = isLoggedIn ? .online : .error
            profiles[idx].lastCheckTime = Date()
            saveProfiles()
        }
        if !isLoggedIn {
            switchError = loginError ?? "切换失败"
        }
    }

    func forceRelogin(_ p: ServerProfile? = nil) async {
        if let p, p.id != currentProfileID { await switchTo(p) }
        await attemptLogin(force: true)
        if isLoggedIn {
            dashboardReloadTrigger += 1
        }
    }

    func attemptLogin(twoFactorCode: String? = nil, force: Bool = false) async {
        guard let p = currentProfile else { return }
        if api == nil { api = APIClient(profile: p) }
        guard let api else { return }

        if !force, twoFactorCode == nil, api.hasValidToken {
            isLoggedIn = true
            needsTwoFactor = false
            loginError = nil
            Task { await probeDashboardSupport() }
            return
        }
        loginError = nil
        do {
            switch p.authMode {
            case .password:
                guard let pwd = KeychainStore.get(KeychainStore.passwordKey(p.id)) else {
                    loginError = "未保存密码"
                    return
                }
                if let code = twoFactorCode, !code.isEmpty {
                    try await api.loginTwoFactor(password: pwd, code: code)
                } else {
                    try await api.login(password: pwd)
                }
            case .openAPI:

                _ = try await api.systemInfo()
            }
            isLoggedIn = true
            needsTwoFactor = false
            Task { await probeDashboardSupport() }
        } catch APIError.twoFactorRequired {
            needsTwoFactor = true
            isLoggedIn = false
        } catch {
            loginError = error.localizedDescription
            isLoggedIn = false
        }
    }

    func probeDashboardSupport() async {
        guard let api, let pid = currentProfileID else { return }

        if UserDefaults.standard.object(forKey: "dashboardHidden.\(pid)") != nil {
            dashboardSupported = effectiveDashboardSupported(pid)
            return
        }
        let key = "dashboardUnsupported.\(pid)"
        if UserDefaults.standard.bool(forKey: key) {
            dashboardSupported = false
            return
        }
        if (try? await api.dashboardOverview()) != nil {
            dashboardSupported = true
            return
        }
        if (try? await api.listCrons()) != nil {
            dashboardSupported = false
            UserDefaults.standard.set(true, forKey: key)
        }
    }

    private func effectiveDashboardSupported(_ pid: String) -> Bool {
        if let manual = UserDefaults.standard.object(forKey: "dashboardHidden.\(pid)") as? Bool {
            return !manual
        }
        return !UserDefaults.standard.bool(forKey: "dashboardUnsupported.\(pid)")
    }

    func setDashboardHidden(_ hidden: Bool) {
        guard let pid = currentProfileID else { return }
        UserDefaults.standard.set(hidden, forKey: "dashboardHidden.\(pid)")
        dashboardSupported = !hidden
    }

    func refreshDashboardSupported() {
        guard let pid = currentProfileID else { return }
        dashboardSupported = effectiveDashboardSupported(pid)
    }

    func logout() async {

        let client = api
        isLoggedIn = false
        needsTwoFactor = false
        if let pid = currentProfileID {
            KeychainStore.delete(KeychainStore.tokenKey(pid))
            KeychainStore.delete(KeychainStore.tokenExpiryKey(pid))
        }
        if let client {
            Task { await client.logout() }
        }
    }
}
