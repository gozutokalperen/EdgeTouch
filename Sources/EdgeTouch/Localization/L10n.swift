import Foundation

/// Lightweight, thread-safe localization helper that automatically matches
/// macOS system preferred languages (`Locale.preferredLanguages`) against
/// bundled `.lproj` resources, falling back cleanly to English (`en`).
public enum L10n {
    private static let cacheLock = NSLock()
    private static var availableLocalizationsCache: [String: [String]] = [:]
    private static var subBundleCache: [String: Bundle] = [:]
    private static let missingSentinel = "__EDGETOUCH_MISSING_KEY__"

    public static func string(
        _ key: String,
        preferredLanguages: [String] = Locale.preferredLanguages,
        bundle: Bundle = .main
    ) -> String {
        let available = availableLocalizations(in: bundle)
        let matched = Bundle.preferredLocalizations(from: available, forPreferences: preferredLanguages).first ?? "en"

        if let matchedBundle = localizationBundle(named: matched, in: bundle) {
            let value = matchedBundle.localizedString(forKey: key, value: missingSentinel, table: "Localizable")
            if value != missingSentinel && !value.isEmpty {
                return value
            }
        }

        if matched != "en", let englishBundle = localizationBundle(named: "en", in: bundle) {
            let fallback = englishBundle.localizedString(forKey: key, value: missingSentinel, table: "Localizable")
            if fallback != missingSentinel && !fallback.isEmpty {
                return fallback
            }
        }

        let direct = bundle.localizedString(forKey: key, value: missingSentinel, table: "Localizable")
        return (direct != missingSentinel && !direct.isEmpty) ? direct : key
    }

    public static func format(
        _ key: String,
        _ args: CVarArg...,
        preferredLanguages: [String] = Locale.preferredLanguages,
        bundle: Bundle = .main
    ) -> String {
        let template = string(key, preferredLanguages: preferredLanguages, bundle: bundle)
        let localeIdentifier = preferredLanguages.first ?? Locale.current.identifier
        return String(format: template, locale: Locale(identifier: localeIdentifier), arguments: args)
    }

    public static func availableLocalizations(in bundle: Bundle) -> [String] {
        let cacheKey = bundle.bundlePath
        cacheLock.lock()
        if let cached = availableLocalizationsCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        var discovered: Set<String> = []
        let searchURLs: [URL] = [bundle.resourceURL, bundle.bundleURL].compactMap { $0 }
        let fm = FileManager.default
        for root in searchURLs {
            if let items = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                for item in items where item.pathExtension == "lproj" {
                    let lang = item.deletingPathExtension().lastPathComponent
                    if lang != "Base" {
                        discovered.add(lang)
                    }
                }
            }
        }
        if discovered.isEmpty {
            for lang in bundle.localizations where lang != "Base" {
                discovered.insert(lang)
            }
        }

        let result = discovered.sorted()
        cacheLock.lock()
        availableLocalizationsCache[cacheKey] = result
        cacheLock.unlock()
        return result
    }

    private static func localizationBundle(named language: String, in parentBundle: Bundle) -> Bundle? {
        let cacheKey = "\(parentBundle.bundlePath)::\(language)"
        cacheLock.lock()
        if let cached = subBundleCache[cacheKey] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()

        let candidatePaths: [String?] = [
            parentBundle.path(forResource: language, ofType: "lproj"),
            parentBundle.resourceURL?.appendingPathComponent("\(language).lproj").path,
            parentBundle.bundleURL.appendingPathComponent("\(language).lproj").path
        ]

        guard let path = candidatePaths.compactMap({ $0 }).first(where: { FileManager.default.fileExists(atPath: $0) }),
              let subBundle = Bundle(path: path) else {
            return nil
        }

        cacheLock.lock()
        subBundleCache[cacheKey] = subBundle
        cacheLock.unlock()
        return subBundle
    }
}

private extension Set {
    mutating func add(_ element: Element) {
        insert(element)
    }
}
