import Foundation

/// Resolves the App Group at runtime (spec §1.2, item 7).
///
/// When signing with a free Apple ID, AltStore changes the bundle id and App Group
/// (adds a Team ID suffix), so the group string must not be hard-coded.
/// Order of checks, the first working option wins:
/// 1. `com.apple.security.application-groups` from our bundle's `embedded.mobileprovision`;
/// 2. the `AppGroupID` key (and `ALTAppGroups`, written by AltStore) from our Info.plist;
/// 3. `group.<app bundle id>` (for the extension — without the last component).
enum AppGroup {
    static let infoPlistKey = "AppGroupID"
    static let altStoreInfoPlistKey = "ALTAppGroups"
    static let entitlementKey = "com.apple.security.application-groups"

    /// The result for the current process. Computed once.
    static let diagnostics: AppGroupDiagnostics = resolve()

    static var identifier: String? { diagnostics.resolved }

    static var containerURL: URL? {
        guard let identifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    // MARK: - Resolution

    static func resolve(bundle: Bundle = .main, fileManager: FileManager = .default) -> AppGroupDiagnostics {
        let bundleID = bundle.bundleIdentifier ?? ""
        let isExtension = bundle.bundleURL.pathExtension == "appex"

        var profile: ProvisioningProfile?
        if let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
           let data = try? Data(contentsOf: url) {
            profile = ProvisioningProfile(data: data)
        }

        var proposals: [(AppGroupCandidate.Source, String)] = []
        for group in profile?.applicationGroups ?? [] {
            proposals.append((.provisioningProfile, group))
        }
        if let group = bundle.object(forInfoDictionaryKey: altStoreInfoPlistKey) as? [String] {
            proposals.append(contentsOf: group.map { (.altStoreInfoPlist, $0) })
        }
        if let group = bundle.object(forInfoDictionaryKey: infoPlistKey) as? String, !group.isEmpty {
            proposals.append((.infoPlist, group))
        }
        let appBundleID = appBundleIdentifier(from: bundleID, isExtension: isExtension)
        if !appBundleID.isEmpty {
            proposals.append((.bundleIdentifier, "group." + appBundleID))
        }

        var seen = Set<String>()
        var candidates: [AppGroupCandidate] = []
        for (source, identifier) in proposals where !identifier.contains("*") {
            guard seen.insert(identifier).inserted else { continue }
            let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: identifier)
            let writable = container.map { isWritable($0, fileManager: fileManager) } ?? false
            candidates.append(AppGroupCandidate(
                source: source,
                identifier: identifier,
                containerFound: container != nil,
                writable: writable
            ))
        }

        return AppGroupDiagnostics(
            bundleIdentifier: bundleID,
            isExtension: isExtension,
            hasProvisioningProfile: profile != nil,
            profileName: profile?.name,
            teamIdentifier: profile?.teamIdentifier,
            profileExpiration: profile?.expirationDate,
            candidates: candidates,
            resolved: candidates.first(where: \.works)?.identifier
        )
    }

    /// For the extension, the app's bundle id is ours without the last component
    /// (`com.x.zvonok.TEAMID.widgets` → `com.x.zvonok.TEAMID`).
    static func appBundleIdentifier(from bundleID: String, isExtension: Bool) -> String {
        guard isExtension else { return bundleID }
        var parts = bundleID.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count > 1 else { return bundleID }
        parts.removeLast()
        return parts.joined(separator: ".")
    }

    private static func isWritable(_ container: URL, fileManager: FileManager) -> Bool {
        let probe = container.appendingPathComponent(".write-probe-\(UUID().uuidString)")
        do {
            try Data("ok".utf8).write(to: probe, options: .atomic)
            try? fileManager.removeItem(at: probe)
            return true
        } catch {
            return false
        }
    }
}

struct AppGroupCandidate: Codable, Hashable, Identifiable {
    enum Source: String, Codable {
        case provisioningProfile
        case altStoreInfoPlist
        case infoPlist
        case bundleIdentifier
    }

    var id: String { source.rawValue + ":" + identifier }
    let source: Source
    let identifier: String
    let containerFound: Bool
    let writable: Bool

    var works: Bool { containerFound && writable }
}

struct AppGroupDiagnostics: Codable, Hashable {
    let bundleIdentifier: String
    let isExtension: Bool
    let hasProvisioningProfile: Bool
    let profileName: String?
    let teamIdentifier: String?
    let profileExpiration: Date?
    let candidates: [AppGroupCandidate]
    let resolved: String?

    /// Text for "Share" in Diagnostics.
    var report: String {
        var lines: [String] = []
        lines.append("bundle: \(bundleIdentifier)\(isExtension ? " (extension)" : "")")
        lines.append("provisioning: \(hasProvisioningProfile ? (profileName ?? "yes") : "none")")
        if let teamIdentifier { lines.append("team: \(teamIdentifier)") }
        if let profileExpiration { lines.append("expires: \(profileExpiration.ISO8601Format())") }
        for candidate in candidates {
            let mark = candidate.works ? "OK" : (candidate.containerFound ? "not writable" : "no container")
            lines.append("[\(candidate.source.rawValue)] \(candidate.identifier) — \(mark)")
        }
        lines.append("resolved: \(resolved ?? "—")")
        return lines.joined(separator: "\n")
    }
}

/// `embedded.mobileprovision` is a plist inside a CMS container.
/// We extract the XML plist by markers, without private API.
struct ProvisioningProfile {
    let name: String?
    let teamIdentifier: String?
    let expirationDate: Date?
    let applicationGroups: [String]

    init?(data: Data) {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any]
        else { return nil }

        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        name = plist["Name"] as? String
        teamIdentifier = (plist["TeamIdentifier"] as? [String])?.first
            ?? entitlements["com.apple.developer.team-identifier"] as? String
        expirationDate = plist["ExpirationDate"] as? Date
        applicationGroups = entitlements[AppGroup.entitlementKey] as? [String] ?? []
    }
}
