import Foundation

/// Reprend les réglages de l'ancienne app (SNCFWifi, `fr.sncf.wifi-widget`) au premier lancement
/// sous le nouvel identifiant : sans ça, gare d'arrivée, notifications et numéro de train
/// repartiraient de zéro après le renommage.
enum LegacyPreferences {
    static let legacyDomain = "fr.sncf.wifi-widget"
    static let migratedKey = "migratedFromSNCFWifi"

    /// Copie les clés absentes du domaine courant. Une valeur déjà réglée ici n'est jamais écrasée.
    @discardableResult
    static func migrateIfNeeded(into defaults: UserDefaults = .standard,
                                legacy: [String: Any]? = nil) -> Int {
        guard !defaults.bool(forKey: migratedKey) else { return 0 }
        defer { defaults.set(true, forKey: migratedKey) }

        let old = legacy ?? defaults.persistentDomain(forName: legacyDomain) ?? [:]
        var copied = 0
        // Les clés Apple (NSStatusItem…, NSWindow Frame…) décrivent l'ancien bundle, pas nos réglages.
        for (key, value) in old where !key.hasPrefix("NS") && !key.hasPrefix("Apple") {
            guard defaults.object(forKey: key) == nil else { continue }
            defaults.set(value, forKey: key)
            copied += 1
        }
        return copied
    }
}
