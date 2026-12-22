import Foundation

enum AppVersion {
    static var displayString: String {
        format(info: Bundle.main.infoDictionary, revision: woydoGitRevision)
    }

    static func format(info: [String: Any]?, revision: String) -> String {
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Woydo \(version) (build \(build)) · \(revision)"
    }
}
