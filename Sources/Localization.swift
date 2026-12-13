import Foundation

/// Texte d'interface traduit. La clé est la chaîne française elle-même : faute de traduction
/// pour la langue courante, c'est elle qui s'affiche. Ajouter une langue = ajouter un dossier
/// `Resources/<code>.lproj/`, contrôlé par `scripts/check_l10n.py`.
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    guard !args.isEmpty else { return format }
    return String(format: format, locale: Locale.current, arguments: args)
}
