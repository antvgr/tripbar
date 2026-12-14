<p align="center">
  <img src="img/hero.jpg" alt="TripBar : votre trajet en direct, dans la barre de menus du Mac" />
</p>

<p align="center">
  <a href="https://github.com/antvgr/tripbar/actions/workflows/build.yml"><img src="https://github.com/antvgr/tripbar/actions/workflows/build.yml/badge.svg" alt="Build" /></a>
  <a href="https://github.com/antvgr/tripbar/releases/latest"><img src="https://img.shields.io/github/v/release/antvgr/tripbar" alt="Dernière release" /></a>
  <img src="https://img.shields.io/badge/macOS-11%2B-6e7781" alt="macOS 11 ou plus récent" />
  <img src="https://img.shields.io/badge/Apple_Silicon-Intel-6e7781" alt="Apple Silicon et Intel" />
  <a href="https://github.com/nuclearrockstone/coding-with-ai-badge"><img src="https://img.shields.io/badge/Coding_with-AI-blue?style=flat" alt="Coding with AI" /></a>
</p>

<p align="center">
  <b><a href="#installation">Installation</a></b> ·
  <b><a href="#réseaux-pris-en-charge">Réseaux pris en charge</a></b> ·
  <b><a href="#documentation">Documentation</a></b> ·
  <b><a href="#contribuer">Contribuer</a></b>
</p>

TripBar lit l'API locale du WiFi embarqué et affiche votre trajet en temps réel dans la barre de
menus : prochain arrêt, temps restant, retard, vitesse, qualité du WiFi. En lecture seule, sans
compte ni authentification.

<table>
  <tr>
    <td width="33%" valign="top"><b>Compte à rebours</b><br />Le temps restant avant le prochain arrêt, l'heure d'arrivée et la voie quand le réseau la publie.</td>
    <td width="33%" valign="top"><b>Retards et notifications</b><br />Le retard et sa cause, une alerte 5, 10 ou 15 minutes avant l'arrivée, et en cas de changement de voie.</td>
    <td width="33%" valign="top"><b>Détection automatique</b><br />TripBar reconnaît le WiFi du train ou de l'avion et se met à jour toutes les 30 secondes.</td>
  </tr>
  <tr>
    <td valign="top"><b>Desserte complète</b><br />Tous les arrêts, avec les horaires théoriques barrés quand le train est en retard.</td>
    <td valign="top"><b>Connexion et données</b><br />Qualité du WiFi, consommation du quota, position, altitude et cap selon le réseau.</td>
    <td valign="top"><b>Carte du bar</b><br />Les articles, les prix et les ruptures de stock, sur les trains qui publient leur carte.</td>
  </tr>
</table>

## Réseaux pris en charge

<p align="center">
  <img src="img/reseaux.png" alt="Le panneau sur Eurostar, ICE, Air France, et la carte du bar-restaurant" />
</p>
<p align="center"><sub>Eurostar · ICE avec la desserte dépliée · Air France · carte du bar-restaurant ICE</sub></p>

Plusieurs compagnies partagent le même équipementier : les réseaux sont regroupés par plateforme,
puisque c'est elle qui décide de ce qui peut s'afficher.

| Plateforme | Réseaux | Ce qui s'affiche |
|---|---|---|
| **Portail SNCF**<br /><sub>`wifi.sncf`</sub> | TGV INOUI, Intercités | Desserte, retard et sa cause, temps restant, vitesse, qualité du WiFi, données consommées |
| **Icomera**<br /><sub>`ombord.info`</sub> | Eurostar (transmanche et continental), Vy | Vitesse, position, altitude, cap, liens montants, opérateurs mobiles, données. Desserte et retard en ligne sur Eurostar |
| **ICE Portal**<br /><sub>`iceportal.de`</sub> | ICE (Deutsche Bahn) | Desserte avec voie par arrêt, retard, connectivité et sa prévision, distance restante, carte du bar-restaurant |
| **Moment / 21Net**<br /><sub>`wifi.tgv-lyria.com`</sub> | TGV Lyria | Desserte, temps restant, vitesse, altitude, qualité du WiFi ; retard et voie en ligne |
| **Nomad Digital**<br /><sub>`wifi.sncf`</sub> | TER REMI Express | Données consommées ; desserte en ligne à partir du numéro de train et d'une gare saisis |
| **Starlink**<br /><sub>`wifi.airfrance.com`</sub> | Air France | Vol, départ et arrivée, retard, progression, vitesse, position, altitude, cap |

> Le support Vy et celui de certaines rames Eurostar ne sont pas encore validés à bord : voir les
> [limites connues](docs/reseaux.md#limites-connues). Sur le WiFi Nomad, saisissez le numéro du
> train et une gare de son trajet dans **Réglages → Numéro de train…**.

Quand le portail embarqué ne publie pas la desserte ou le retard (Eurostar, TGV Lyria, WiFi Nomad), TripBar
les demande à [Transitous](https://transitous.org), un service associatif et libre, toutes les
2 à 5 minutes au plus pour ménager le forfait du train. Le réglage **Horaires en ligne
(Transitous)** le désactive ; les données viennent des [sources listées par
Transitous](https://transitous.org/sources/).

Si le nom du réseau WiFi est inconnu ou illisible, TripBar sonde les portails pris en charge pour
savoir si vous êtes à bord. Le détail de la détection, les endpoints et les unités de chaque
plateforme sont dans [docs/reseaux.md](docs/reseaux.md).

## Installation

macOS 11 (Big Sur) ou plus récent, Apple Silicon ou Intel.

```bash
brew tap antvgr/tripbar https://github.com/antvgr/tripbar
brew install --cask tripbar
```

Ou téléchargez `TripBar.zip` depuis la
[dernière release](https://github.com/antvgr/tripbar/releases/latest) et glissez `TripBar.app`
dans Applications. Le cask ne porte pas de numéro de version : pour mettre à jour, utilisez
`brew reinstall --cask tripbar`.

Au premier lancement :

- **Ouverture.** L'app n'est pas signée par un certificat Apple Developer : faites un clic droit
  sur `TripBar.app` puis **Ouvrir**, ou exécutez
  `xattr -dr com.apple.quarantine /Applications/TripBar.app`.
- **Localisation.** macOS ne laisse lire le nom du réseau WiFi qu'aux apps autorisées à accéder à
  la localisation : c'est ce qui permet de reconnaître le WiFi du train. En cas de refus, TripBar
  fonctionne quand même, en sondant les portails à chaque actualisation.
- **Notifications.** Elles servent aux alertes d'arrivée et de changement de voie, réglables
  depuis l'engrenage du panneau.
- **Lancement au démarrage.** Ajoutez `TripBar.app` dans
  `Réglages Système > Général > Éléments de connexion`.

## Langues

TripBar est disponible en **français** et en **anglais**, et suit la langue de macOS. Ajouter une
langue ne demande aucune ligne de code : un dossier `Resources/<code>.lproj` avec les textes
traduits suffit. La marche à suivre est dans [docs/traduire.md](docs/traduire.md).

## Documentation

| | |
|---|---|
| [Réseaux](docs/reseaux.md) | Endpoints, unités, particularités et limites de chaque plateforme |
| [Ajouter un réseau](docs/ajouter-un-reseau.md) | Le contrat à implémenter, en un seul fichier |
| [Traduire](docs/traduire.md) | Ajouter ou corriger une langue |
| [Compilation](docs/compilation.md) | Compiler depuis les sources avec `./build.sh`, signature, releases |
| [Mode démo](docs/mode-demo.md) | Essayer le widget sans être dans un train |

## Contribuer

Les relevés faits à bord sont les contributions les plus utiles : un réseau inconnu, un portail
qui a changé, une rame où rien ne s'affiche. **Réglages → Développement → Copier le JSON** copie
les réponses brutes du portail, à joindre à une issue.

<sub>Projet indépendant, sans lien avec les compagnies citées, dont les noms et marques
appartiennent à leurs propriétaires. Développé en grande partie avec l'aide d'une intelligence
artificielle.</sub>
