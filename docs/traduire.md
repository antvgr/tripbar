# Traduire TripBar

TripBar est livré en français et en anglais, et suit la langue de macOS. Une langue est un dossier
`Resources/<code>.lproj/` : en ajouter une ne demande aucune ligne de Swift.

## Comment ça marche

Chaque texte affiché passe par `L("…")` (`Sources/Localization.swift`). **La clé est le texte
français lui-même** : faute de traduction, c'est lui qui s'affiche, et le français n'a donc rien à
traduire.

```swift
Text(L("Prochain arrêt"))
L("Vous arrivez à %1$@ dans environ %2$d min.", gare, minutes)
```

| Fichier | Rôle |
|---|---|
| `Resources/fr.lproj/Localizable.strings` | Vide, mais nécessaire pour que macOS propose le français |
| `Resources/en.lproj/Localizable.strings` | Les traductions anglaises, une ligne par clé |
| `Resources/<code>.lproj/InfoPlist.strings` | Le texte de la demande d'accès à la localisation |

`build.sh` copie tous les dossiers `.lproj` dans le bundle.

## Ajouter une langue

1. Copiez `Resources/en.lproj` vers `Resources/<code>.lproj` (`de`, `es`, `nb`, `it`…).
2. Traduisez la partie droite de chaque ligne des deux fichiers `.strings`, sans toucher à la
   partie gauche.
3. Ajoutez le code de la langue à `CFBundleLocalizations` dans `Resources/Info.plist`.
4. Vérifiez, compilez, et essayez sans changer la langue du système :

```bash
python3 scripts/check_l10n.py
./build.sh
open TripBar.app --args -AppleLanguages "(de)"
```

`check_l10n.py` s'exécute aussi en intégration continue. Il échoue si une clé manque, si une
traduction ne sert plus, ou si ses spécificateurs de format diffèrent de ceux de la clé.

## Règles de traduction

- **Spécificateurs de format** : `%d`, `%@`, `%.1f` doivent se retrouver à l'identique. Quand il y
  en a plusieurs ils sont numérotés (`%1$@`, `%2$d`), ce qui permet de changer leur ordre.
- **Singulier et pluriel** sont deux clés (`%d arrêt`, `%d arrêts`), choisies par le code selon la
  règle française : 0 et 1 au singulier. L'anglais affiche donc « 0 device ».
- **Rester court.** La pastille de la barre de menus est plafonnée à 150 points et les étiquettes
  du panneau tiennent sur une ligne : préférez « Avg » à « Average speed ».
- **Ne se traduisent pas** : les noms de compagnies, de gares et d'opérateurs mobiles, et tout ce
  qui vient des portails embarqués (cause d'un retard, carte du bar).

Le séparateur décimal suit la région réglée dans macOS, pas la langue de l'app : une interface en
anglais sur un Mac réglé pour la France affiche « 1,4 GB ».

## Ajouter un texte dans le code

Écrivez-le en français dans `L("…")`, puis ajoutez la ligne correspondante dans chaque
`Localizable.strings` autre que le français. Pas d'interpolation dans une clé (`L("\(n) arrêts")`
ne se retrouve dans aucun fichier) : passez les valeurs en arguments.
