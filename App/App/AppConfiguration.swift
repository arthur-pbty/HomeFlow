import Foundation

/// Paramètres de build lus dans l'Info.plist.
enum AppConfiguration {
    /// Identifiant du conteneur CloudKit, renseigné uniquement dans les
    /// builds signés avec la capacité iCloud.
    static var cloudKitContainerIdentifier: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "HFCloudKitContainer") as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }

    static var appGroupIdentifier: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "HFAppGroup") as? String, !value.isEmpty, !value.hasPrefix("$(") else { return nil }
        return value
    }

    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    /// Vérifie que le profil de provisionnement embarqué (s'il existe)
    /// autorise bien CloudKit. Les builds App Store n'en contiennent pas :
    /// on se fie alors à la configuration du build.
    static var provisioningAllowsCloudKit: Bool {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return true }
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return false }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let services = entitlements["com.apple.developer.icloud-services"] else { return false }
        if let list = services as? [String] { return list.contains("CloudKit") || list.contains("*") }
        if let single = services as? String { return single == "*" || single == "CloudKit" }
        return false
    }

    /// La synchronisation iCloud est-elle compilée et autorisée dans ce build ?
    static var isCloudSyncBuildEnabled: Bool {
        cloudKitContainerIdentifier != nil && provisioningAllowsCloudKit
    }
}
