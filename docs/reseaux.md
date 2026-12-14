# Réseaux pris en charge

Ce document décrit, pour chaque réseau, les endpoints interrogés, les unités, les particularités
du portail et ses limites. Toutes les requêtes sont des `GET` sans authentification.

Les captures du panneau sont des rendus du widget avec des données d'exemple ; celles de la
barre de menus ont été prises à bord.

- [Vue d'ensemble](#vue-densemble)
- [Détection du réseau](#détection-du-réseau)
- [WiFi SNCF](#wifi-sncf)
- [WiFi Eurostar](#wifi-eurostar)
- [WIFIonICE](#wifionice)
- [WiFi TGV Lyria](#wifi-tgv-lyria)
- [WiFi Nomad](#wifi-nomad)
- [WiFi Air France](#wifi-air-france)
- [Limites connues](#limites-connues)

## Vue d'ensemble

| Réseau | Portail | SSID reconnus | Desserte et ETA | Retard | Voie | Vitesse | Position affichée | Données | Signal | Carte du bar |
|---|---|---|---|---|---|---|---|---|---|---|
| WiFi SNCF | `wifi.sncf` | `_SNCF_WIFI_INOUI`, `OUIFI`, `SNCF_WIFI_INTERCITES`, `WIFI_SNCF` | Oui | Oui, avec cause | Non | Oui | Non | Oui | Qualité WiFi 0 à 5 | Non |
| WiFi Eurostar | `www.ombord.info` (Icomera) | `EurostarWiFi`, `Eurostar WiFi`, `Eurostar`, `EurostarTrainsWifi`, `_EUROSTAR_WIFI`, `THALYSNET`, `_THALYSNET` | Via Transitous | Via Transitous | Non | Oui | Oui | Oui | Liens montants | Non |
| WIFIonICE | `iceportal.de` | `WIFIonICE` | Oui | Oui, sans cause | Oui | Oui | Non | Non | État et prévision | Oui |
| WiFi TGV Lyria | `wifi.tgv-lyria.com` (Moment/21Net) | `_WIFI_LYRIA` | Oui | Via Transitous | Via Transitous | Oui | Non | Non | Qualité WiFi 0 à 5 | Non |
| WiFi Nomad | `wifi.sncf` (Nomad Digital) et Transitous | `WIFI_REMI` | Oui, théorique | Non | Non | Non | Non | Oui | Non | Non |
| WiFi Air France | `wifi.airfrance.com` et `freewifi.airfrance.com` | Aucun, détection par sonde | Départ et arrivée | Oui | Non | Oui, déduite | Oui | Non | Non | Non |

La comparaison des SSID ne tient pas compte de la casse.

## Détection du réseau

À chaque actualisation (toutes les 30 secondes), le réseau est déterminé dans cet ordre :

1. **SSID connu.** Si le SSID figure dans la liste d'un réseau, ou s'il a déjà été identifié par
   une sonde, l'API de ce réseau est appelée directement.
2. **SSID inconnu.** Tous les réseaux sont sondés en parallèle, un appel chacun. Le premier réseau
   qui répond est mémorisé pour ce SSID. Après deux sondes sans réponse, le SSID est écarté pendant
   5 minutes : aucun appel n'est émis durant ce délai. Le bouton **Actualiser** vide ce cache.
3. **SSID illisible** (autorisation Localisation refusée, réseau masqué). Le dernier réseau
   détecté est réutilisé ; à défaut, tous les réseaux sont sondés à chaque actualisation.

Aucun réseau n'est privilégié : l'ordre de déclaration ne sert qu'à départager deux réponses
simultanées. Rien n'est conservé d'un lancement à l'autre.

**Contrôle d'hôte privé.** Un réseau peut exiger que l'hôte de son API résolve vers une adresse
privée (RFC 1918 ou CGNAT) avant d'être sondé. À bord, l'hôte du portail pointe sur le routeur du
train ; sans ce contrôle, une API également joignable depuis Internet ferait apparaître un train
alors que vous n'êtes pas à bord. Le contrôle est actif pour Eurostar, ICE, Lyria et Nomad. Il ne
l'est pas pour SNCF, faute de mesure à bord, ni pour Air France, dont l'hôte résout vers une
adresse publique : la sonde valide alors le contenu de la réponse.

**Tolérance aux coupures.** Le widget ne passe à l'état « non connecté » qu'après deux échecs
consécutifs, pour ne pas clignoter à chaque perte de signal.

## WiFi SNCF

TGV INOUI et Intercités. Base : `https://wifi.sncf/router/api`.

| Endpoint | Contenu utilisé |
|---|---|
| `/train/gps` | Vitesse (en m/s), latitude, longitude |
| `/train/progress` ou `/train/details` | Numéro de train, arrêts, horaires théoriques et réels, retard et cause |
| `/connection/statistics` | Qualité WiFi (0 à 5), appareils connectés |
| `/connection/status` | Données consommées et restantes, heure de la prochaine remise à zéro |
| `/bar/attendance` | Affluence au bar : lue, non affichée |

Particularités :

- La vitesse est en **m/s** ; elle est convertie en km/h.
- L'API n'annonce pas l'arrêt en gare. Il est déduit d'une vitesse faible combinée à la proximité
  GPS d'une gare (moins de 1,5 km).
- La position GPS ne sert qu'à cette détection ; elle n'est pas affichée.
- Dans la liste des arrêts, le champ `progress` de l'arrêt *i* décrit le segment qui part de cet
  arrêt.

## WiFi Eurostar

Liaisons transmanche et continentales (ex-Thalys). Le portail est la plateforme Icomera
« Internet Ombord ». Base : `https://www.ombord.info/api/jsonp`.

<p align="center">
  <img src="../img/eurostar-panel.png" width="42%" alt="Panneau en mode Eurostar" />
  &nbsp;&nbsp;
  <img src="../img/eurostar-menubar.png" width="30%" alt="Pastille en mode Eurostar" />
</p>

| Endpoint | Contenu utilisé |
|---|---|
| `/position/` | Latitude, longitude, altitude, vitesse (en m/s), `cmg` (cap), satellites |
| `/user/` | Quota de l'appareil (`data_total_used`, `data_total_limit`, en octets), débit maximal, temps de session restant |
| `/users/` | Appareils connectés (`online`, `total`) |
| `/connectivity/` | Liens montants : technologie, RSSI, `operator_id` (PLMN) |
| `/system/` | `system_name` (par exemple `eurostar-4342-2i`), dont est extrait le numéro de rame |

Particularités :

- Les réponses sont du **JSONP même sans paramètre `callback`** (`({ … });`) : le corps est
  décapsulé avant d'être décodé. Tous les nombres sont transmis sous forme de chaînes.
- La vitesse est en **m/s**.
- Le RSSI de `/connectivity/` est celui des modems 4G du toit, pas celui du WiFi de la voiture. Il
  est donc présenté comme « lien montant » (`4G · 5/5 liens · -35 dBm`) et non comme une qualité
  WiFi.
- Les identifiants PLMN sont traduits en noms d'opérateurs pour la France, la Belgique, les
  Pays-Bas, l'Allemagne et le Royaume-Uni (`Orange BE ×2 · Proximus ×2 · BASE`). Un PLMN absent de
  la table est affiché sous la forme `MCC-MNC`.
- Le portail ne fournit **ni desserte, ni horaires, ni retard**. Sur Eurostar, ils viennent de
  [Transitous](#horaires-en-ligne-transitous) une fois le train reconnu à sa position. Sinon, et
  sur Vy, la pastille affiche la vitesse (`Eurostar · 278 km/h`), sans jauge, et les réglages de
  notification sont masqués.

## WiFi Vy

Trains Vy (ex-NSB), dont la ligne de Bergen : le WiFi repose sur la plateforme Icomera, la même
qu'Eurostar. Le widget réutilise donc le client Eurostar (`https://www.ombord.info/api/jsonp/...`)
avec son propre descripteur.

- SSID reconnus : `Vy-WiFi`, `NSB_INTERAKTIV` (comparaison insensible à la casse).
- Affichage : vitesse, position, altitude, cap, liens montants et opérateurs mobiles (Telenor,
  Telia, Ice). Pas de desserte ni de retard : l'API Icomera n'en expose pas.
- Détection par SSID uniquement : Eurostar et Vy partagent le même portail, une sonde ne
  distinguerait pas les deux.
- Support non validé à bord : le SSID et le portail sont déduits de la documentation publique de
  Vy et d'Icomera, pas d'une mesure dans un train.

## WIFIonICE

Trains ICE de la Deutsche Bahn. Base : `https://iceportal.de`.

<p align="center">
  <img src="../img/ice-panel-top.png" width="38%" alt="Panneau ICE : prochain arrêt, connectivité et rame" />
  &nbsp;&nbsp;
  <img src="../img/ice-panel-bottom.png" width="38%" alt="Panneau ICE : desserte dépliée avec les voies" />
</p>
<p align="center">
  <img src="../img/ice-menubar.png" width="26%" alt="Pastille en mode ICE" />
</p>

| Endpoint | Contenu utilisé |
|---|---|
| `/api1/rs/status` | Vitesse (en km/h), position, `vzn` (numéro de train), `tzn` (rame), `series` (modèle), classe, `connectivity` (état courant et prévision) |
| `/api1/rs/tripInfo/trip` | Arrêts, horaires prévus et réels, retards, voie prévue et réelle, distances (`actualPosition`, `distanceFromLastStop`, `totalDistance`) |
| `/bap/api/bap-service-status` | Service de commande actif ou non |
| `/bap/api/products` | Carte du bar-restaurant : catégories, prix, disponibilité |

Particularités :

- La vitesse est en **km/h**, contrairement aux autres réseaux ferroviaires.
- `actualPosition` n'est pas la position du train mais la distance du dernier arrêt passé. La
  position réelle vaut `actualPosition + distanceFromLastStop`. La progression est ainsi calculée
  sur les distances réelles, et non estimée à partir des horaires.
- La voie est une chaîne libre : `4`, mais aussi `3/4` ou `Fern 5`. Une voie modifiée est signalée
  dans la desserte et, pour la gare d'arrivée, par une notification.
- La connectivité est annoncée avec une prévision
  (`Internet instable · signal faible prévu dans 20 min`).
- Le panneau affiche aussi la distance restante, la vitesse moyenne depuis le départ et l'identité
  de la rame (le modèle est déduit de la série : 401 pour un ICE 1, 408 pour un ICE 3neo).
- L'API donne la durée du retard, pas sa cause. Elle n'expose aucun compteur de données.
- Seul le SSID `WIFIonICE` est reconnu : `WIFI@DB` couvre aussi les gares et les trains régionaux,
  où cette API n'existe pas.

### Carte du bar-restaurant

L'icône couverts du pied de page n'apparaît que sur ce réseau. Elle ouvre un second écran qui
liste les articles avec prix, grammages et descriptions ; les articles épuisés sont barrés et
chaque catégorie affiche son compteur de disponibilité.

<p align="center">
  <img src="../img/ice-menu.png" width="38%" alt="Carte du bar-restaurant" />
</p>

- La carte pèse près de 90 Ko : elle est chargée à l'ouverture de cet écran, jamais à chaque
  actualisation.
- Elle n'est servie que si la rame déclare son service de commande actif ; sinon l'écran indique
  « Carte indisponible ».
- Elle n'existe qu'**en allemand** : l'en-tête `Accept-Language` et les paramètres d'URL de langue
  sont ignorés par l'API.
- Les prix sont donnés en EUR et en CHF ; le widget retient l'euro.

## WiFi TGV Lyria

TGV Lyria entre Paris et la Suisse. Ces rames n'utilisent pas l'API `wifi.sncf` mais un portail
Moment/21Net qui leur est propre. Base : `https://wifi.tgv-lyria.com`.

| Endpoint | Contenu utilisé |
|---|---|
| `/api/travel/` | Numéro de train, arrêts (code UIC, libellé, coordonnées), horaires théoriques et réels |
| `/api/train/gps/position/` | Vitesse (en m/s), latitude, longitude, altitude |
| `/api/wifi/status/` | Qualité WiFi (0 à 5), appareils connectés |
| `/api/transport/current/` | Numéro de rame, sous la forme d'une chaîne JSON nue (`"4729"`) |

Deux autres routes existent et ne sont pas consommées : `/api/travel/position/` (mêmes
coordonnées) et `/api/travel/path/` (tracé GeoJSON du parcours, environ 55 Ko, trop lourd pour une
actualisation toutes les 30 secondes).

Particularités :

- La vitesse est en **m/s**.
- **Les horaires sont suffixés `Z` mais expriment l'heure locale**, celle du fuseau donné par
  `departureTimezone` et `arrivalTimezone`. Lus comme de l'UTC, ils décalent la desserte de une à
  deux heures.
- **L'API ne publie pas de temps réel.** Sur le trajet observé, `realArrivalDate` est resté égal à
  `initialArrivalDate` et `delay` à 0 de bout en bout, alors que le train avait 39 minutes
  d'avance à un arrêt. Le retard et la voie viennent donc de [Transitous](#horaires-en-ligne-transitous),
  quand il suit le train en temps réel ; sinon le retard affiché reste nul.
- En conséquence, **le prochain arrêt et la jauge de progression sont déduits de la position GPS**
  et non des horaires : la position est projetée sur la ligne brisée reliant les gares, dont les
  segments sont pondérés par leur durée théorique. L'arrêt en gare est détecté comme pour le WiFi
  SNCF.
- Le portail répond **200 avec sa page d'accueil pour tout chemin inconnu** : un code HTTP ne
  prouve rien, chaque réponse est validée sur son contenu. Chaque chemin exige son **slash
  final**, faute de quoi le serveur répond 308.

## WiFi Nomad

Trains régionaux équipés par Nomad Digital, relevé à bord d'un REMI Express (Centre-Val de
Loire). Le portail partage l'hôte `wifi.sncf` avec les TGV, mais pas son API.

| Endpoint | Contenu utilisé |
|---|---|
| `https://wifi.sncf/api/v1/connection/data-usage` | `consumed_data`, `quota`, `remaining_data` |
| [Transitous](#horaires-en-ligne-transitous) | Arrêts et horaires du train saisi |

Particularités :

- Le portail embarqué ne fournit que la consommation de données : ni trajet, ni position, ni
  vitesse. Sans numéro de train, le widget affiche uniquement les données restantes.
- La desserte vient de [Transitous](#horaires-en-ligne-transitous). Il faut saisir le numéro du
  train **et une gare de son trajet** dans **Réglages → Numéro de train…** (un numéro vide efface
  tout) : Transitous cherche un train parmi ceux d'une gare, pas par son seul numéro. Les deux
  valeurs sont conservées d'un trajet à l'autre et doivent être mises à jour à chaque train.
- Le train est cherché dans les quatre heures avant et après l'instant présent à la gare saisie.
- Sur les TER observés, Transitous n'a **pas de temps réel** : les horaires sont théoriques et
  aucun retard n'est affiché. La progression suit le temps de parcours, et l'arrêt en gare est
  déduit des horaires.
- Comme sur les autres portails, une page HTML est servie pour un chemin inconnu : la réponse est
  validée sur la présence de `consumed_data` et de `quota`.
- La qualité du signal n'est pas disponible : le portail la diffuse par MQTT
  (`nde1.nomadrail.com:9001`), injoignable depuis le train.

## WiFi Air France

Avions Air France équipés d'une liaison Starlink. Deux services sont lus : le routeur de bord,
joignable uniquement dans l'avion, et le portail, hébergé sur Internet.

<p align="center">
  <img src="../img/airfrance-panel.png" width="42%" alt="Panneau en mode Air France" />
  &nbsp;&nbsp;
  <img src="../img/airfrance-menubar.png" width="22%" alt="Pastille en mode Air France" />
</p>

| Endpoint | Contenu utilisé |
|---|---|
| `https://wifi.airfrance.com/starlinkrouter/diagnostics` | Position GPS (latitude, longitude, altitude en mètres), état de l'antenne |
| `https://wifi.airfrance.com/starlinkrouter/sandbox-client` | `clientId` et `routerId` de l'appareil, exigés par le portail |
| `https://freewifi.airfrance.com/ach/api/flightdata?cb=1&clientId=…&routerId=…` | Numéro de vol, phase (`AIRBORNE`…), départ et arrivée estimés (UTC, en millisecondes) |
| `https://freewifi.airfrance.com/ach/api/payload/flightstatusdetails?…` | Aéroports, horaires prévus et estimés (heure locale), avancement en %, appareil et immatriculation |

Particularités :

- Le SSID n'a pas été relevé : le réseau est reconnu par la sonde, qui valide la forme de la
  réponse de `diagnostics`.
- Sans `clientId` et `routerId`, le portail répond **200 mais à vide** (numéro de vol vide,
  `PAYLOAD_NOT_FOUND`) : `sandbox-client` est donc appelé en premier.
- La desserte compte deux étapes, le départ et l'arrivée, avec retard, ETA et notification avant
  l'arrivée. Le retard est l'écart entre l'heure d'arrivée estimée et l'heure prévue ;
  l'avancement vient de `completionPercentage`.
- L'API ne publie pas la vitesse (`horizontalVelocity` reste à 0) : elle est calculée entre deux
  positions successives, et n'est donc disponible qu'à partir de la deuxième actualisation. Le cap
  est déduit de la même façon.
- Quand le portail est injoignable ou qu'aucun vol n'est identifié, le widget se limite à la
  position et à l'altitude données par le routeur.
- Le portail est protégé par un filtre d'empreinte TLS qui rejette `curl` (reset du flux HTTP/2),
  alors que `URLSession` passe. Pour explorer ces endpoints à la main, utilisez un navigateur ou
  un script Swift.

## Horaires en ligne (Transitous)

[Transitous](https://transitous.org) est un service associatif de données de transport, bâti sur
le moteur MOTIS. TripBar s'en sert quand le portail embarqué ne publie pas la desserte ou le
retard : aujourd'hui Eurostar (desserte et retard), TGV Lyria (retard et voie) et WiFi Nomad
(desserte).

| Appel | Rôle | Poids transféré |
|---|---|---|
| `/api/v1/geocode` | Situer une gare saisie à la main (Nomad) | ~1 Ko |
| `/api/v6/stoptimes` | Trouver le train par son numéro parmi ceux d'une gare, une fois par trajet | 2 à 20 Ko selon la gare |
| `/api/v6/trip?detailedLegs=false` | Arrêts, horaires prévus et réels, voies | ~2 Ko |

- **L'API ne cherche pas un train par son numéro.** Il faut une gare : le terminus donné par le
  portail (Lyria) ou une gare saisie (Nomad).
- **Eurostar : le train est reconnu à sa position**, le portail ne donnant ni numéro ni gare.
  Tous les Eurostar passent par Paris-Nord ou Bruxelles-Midi : les trains de la compagnie à ces
  deux gares (environ 8 Ko chacune) sont triés selon qu'ils peuvent se trouver là à cette heure,
  puis la desserte des quatre meilleurs est comparée à la position, à la vitesse et au cap. Le
  train n'est cherché qu'**en mouvement** (plus de 50 km/h) : à quai, plusieurs rames occupent le
  même endroit. Il est abandonné si la position s'écarte de plus de 40 km de son trajet, et une
  recherche infructueuse n'est retentée qu'après dix minutes.
- Deux rames couplées circulent sous deux numéros aux mêmes horaires : le numéro affiché peut
  être celui de l'autre rame, la desserte restant la bonne jusqu'à la gare de séparation.
- **Cadence** : le train est identifié une fois, puis relu toutes les 5 minutes, toutes les
  2 minutes dans les 10 minutes qui précèdent un arrêt, et toutes les 30 minutes s'il n'a pas de
  temps réel. Entre deux lectures, compte à rebours et jauge avancent par calcul local. Le
  portail embarqué, lui, reste lu toutes les 30 secondes : il ne consomme pas le forfait.
- **Sans `detailedLegs=false`**, la réponse embarque le tracé et pèse 36 Ko. L'appel
  `/api/v6/map/trips` (trains d'une zone) dépasse 2 Mo : ne pas s'en servir.
- Un même train figure dans plusieurs jeux de données (SNCF, CFF) : celui qui est suivi en temps
  réel est préféré.
- Les gares de Transitous et celles du portail Lyria n'ont pas d'identifiant commun : elles sont
  rapprochées par la position, à 3 km près.
- En cas d'échec, la dernière desserte connue reste affichée et la tentative suivante attend
  deux minutes.
- [Conditions d'usage](https://transitous.org/api/) : projet libre et non commercial, `User-Agent`
  portant le nom, la version et un contact, lien visible vers les
  [sources](https://transitous.org/sources/) (**Réglages → Sources des horaires…**). Le réglage
  **Horaires en ligne (Transitous)** coupe tout appel.

## Limites connues

**WiFi Eurostar**

- Le support n'est pas validé sur toute la flotte. Sur une rame au SSID `EurostarTrainsWifi`,
  `www.ombord.info` ne se résolvait pas via le DNS embarqué : l'API Icomera n'y était pas
  joignable et le widget reste « non connecté ». Le portail réellement servi sur ces rames n'est
  pas identifié ; un relevé fait à bord (nom d'hôte, endpoints) est bienvenu.
- Les endpoints ont été relevés sur une rame continentale. La flotte transmanche est censée
  utiliser la même plateforme ; **Réglages → Développement → Copier le JSON** permet de vérifier les réponses.
- Une API de trajet existe (`onboard.eurostar.com/services/pis/v1/journey`, `/route`, `/stations`,
  `/vehicle`) mais répond `{"error":"journey not found"}` sur les rames testées. Desserte, retard,
  ETA et notifications viennent donc de [Transitous](#horaires-en-ligne-transitous), qui retrouve
  le train par sa position ; ils n'apparaissent qu'une fois le train lancé. La reconnaissance a
  été vérifiée en simulant la position de trains réels, pas à bord.

**WiFi SNCF**

- L'affluence au bar (`/bar/attendance`) est lue mais non affichée : la signification de ses
  valeurs n'est pas établie.
- La position GPS n'est pas affichée.
- Le contrôle d'hôte privé n'est pas activé, l'adresse vers laquelle résout `wifi.sncf` à bord
  n'ayant pas été mesurée.
- Le SSID `OUIFI` est dirigé vers cette API ; son fonctionnement à bord n'est pas confirmé.

**WiFi TGV Lyria**

- Retard et voie dépendent de Transitous : sans connexion à Internet ou sans temps réel pour ce
  train, le retard affiché reste nul. Fusion non vérifiée à bord.

**WiFi Nomad**

- Un seul SSID est reconnu (`WIFI_REMI`). Les autres réseaux régionaux équipés du même portail
  devraient être trouvés par la sonde, sans que cela ait été vérifié.
- Horaires théoriques sur les TER observés, et dépendance à un service tiers pour la desserte.
  Chaîne complète non vérifiée à bord.

**WiFi Air France**

- SSID non relevé ; pas de vitesse à la première actualisation.

**Mode démo**

- Le serveur local ne rejoue que les API SNCF et Eurostar. Les autres réseaux ne se testent qu'à
  bord.

**Réseaux non pris en charge**

- Trenitalia (`portalefrecce.it`), NS et Renfe ont été repérés mais ne sont pas intégrés.
