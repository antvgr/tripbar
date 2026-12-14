import CoreLocation
import Foundation

/// Desserte d'un train vue par Transitous (`api.transitous.org`, moteur MOTIS).
struct TransitousTrip {

    struct Stop {
        let id: String
        let name: String
        let latitude: Double
        let longitude: Double
        let scheduledArrival: Date?
        let arrival: Date?
        let scheduledDeparture: Date?
        let departure: Date?
        let track: String?
        let scheduledTrack: String?

        /// L'origine n'a pas d'arrivée et le terminus pas de départ.
        var arrivalOrDeparture: Date? { arrival ?? departure }
        var scheduled: Date? { scheduledArrival ?? scheduledDeparture }

        var delayMin: Int {
            guard let real = arrival ?? departure, let planned = scheduled else { return 0 }
            return Int((real.timeIntervalSince(planned) / 60).rounded())
        }
    }

    /// Numéro commercial, vide si la source n'en donne pas.
    let number: String
    let tripId: String
    /// Faux quand la source n'alimente pas ce train en temps réel (TER) : les horaires « réels »
    /// ne sont alors que les horaires théoriques.
    let isRealTime: Bool
    let stops: [Stop]
    let fetchedAt: Date

    /// Avancement 0…1 dans le temps de parcours : sans tracé, c'est la mesure qui épouse le
    /// mieux la voie, là où la distance à vol d'oiseau entre gares ignore ses détours.
    func progress(now: Date) -> Double {
        guard let start = stops.first?.departure ?? stops.first?.arrival,
              let end = stops.last?.arrival ?? stops.last?.departure,
              end > start else { return 0 }
        return max(0, min(1, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }

    func stopRows(nextStopIndex: Int) -> [StopRow] {
        stops.enumerated().map { index, stop in
            StopRow(
                id: stop.id,
                label: stop.name,
                theoricTime: stop.scheduled.map(APIValue.time) ?? "",
                realTime: stop.arrivalOrDeparture.map(APIValue.time) ?? "",
                arrivalDate: stop.arrivalOrDeparture,
                delayMin: isRealTime ? stop.delayMin : 0,
                status: index < nextStopIndex ? .passed : (index == nextStopIndex ? .current : .upcoming),
                platform: stop.track,
                scheduledPlatform: stop.scheduledTrack
            )
        }
    }

    /// Où le train devrait se trouver d'après ses horaires, en ligne droite entre deux gares.
    func expectedLocation(now: Date) -> CLLocation? {
        guard let first = stops.first, let last = stops.last else { return nil }
        if let start = first.departure ?? first.arrival, now <= start { return first.location }
        for (from, to) in zip(stops, stops.dropFirst()) {
            guard let leave = from.departure ?? from.arrival, let reach = to.arrival ?? to.departure
            else { continue }
            if now <= leave { return from.location }
            guard now < reach, reach > leave else { continue }
            let ratio = now.timeIntervalSince(leave) / reach.timeIntervalSince(leave)
            return CLLocation(latitude: from.latitude + (to.latitude - from.latitude) * ratio,
                              longitude: from.longitude + (to.longitude - from.longitude) * ratio)
        }
        return last.location
    }

    /// Cap du tronçon en cours d'après les horaires, `nil` si le train n'est pas censé rouler
    /// (pas encore parti, déjà arrivé, ou à quai).
    func expectedBearing(now: Date) -> Double? {
        for (from, to) in zip(stops, stops.dropFirst()) {
            guard let leave = from.departure ?? from.arrival, let reach = to.arrival ?? to.departure,
                  now > leave, now < reach else { continue }
            let lat1 = from.latitude * .pi / 180, lat2 = to.latitude * .pi / 180
            let delta = (to.longitude - from.longitude) * .pi / 180
            let y = sin(delta) * cos(lat2)
            let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(delta)
            return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
        }
        return nil
    }

    /// Écart entre un point et la ligne brisée des gares, en mètres.
    func distanceFromRoute(_ point: CLLocation) -> CLLocationDistance {
        zip(stops, stops.dropFirst()).map { from, to in
            TransitousTrip.distance(from: point, toSegment: from.location, to.location)
        }.min() ?? .greatestFiniteMagnitude
    }

    static func distance(from point: CLLocation, toSegment start: CLLocation, _ end: CLLocation) -> CLLocationDistance {
        // Plan local équirectangulaire : suffisant à l'échelle d'un segment entre deux gares.
        let scale = cos(start.coordinate.latitude * .pi / 180)
        let ax = (end.coordinate.longitude - start.coordinate.longitude) * scale
        let ay = end.coordinate.latitude - start.coordinate.latitude
        let bx = (point.coordinate.longitude - start.coordinate.longitude) * scale
        let by = point.coordinate.latitude - start.coordinate.latitude
        let squared = ax * ax + ay * ay
        let ratio = squared > 0 ? max(0, min(1, (ax * bx + ay * by) / squared)) : 0
        let nearest = CLLocation(
            latitude: start.coordinate.latitude + (end.coordinate.latitude - start.coordinate.latitude) * ratio,
            longitude: start.coordinate.longitude + (end.coordinate.longitude - start.coordinate.longitude) * ratio)
        return point.distance(from: nearest)
    }
}

extension TransitousTrip.Stop {
    var location: CLLocation { CLLocation(latitude: latitude, longitude: longitude) }
}

/// Complément en ligne pour les réseaux dont le portail embarqué ne publie pas la desserte ou le
/// retard. Service associatif : on y envoie peu de requêtes, et le forfait du train est compté.
final class TransitousClient {

    static let enabledKey = "transitousEnabled"
    static let sourcesURL = URL(string: "https://transitous.org/sources/")!

    /// Activé par défaut : la clé n'existe que si l'utilisateur a tranché.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Où chercher le train, faute de recherche par numéro dans l'API.
    enum Anchor {
        /// Une gare du trajet et l'heure à laquelle le train y est attendu.
        case coordinate(latitude: Double, longitude: Double, around: Date)
        /// Un nom de gare saisi à la main : le train peut y être passé ou y arriver plus tard.
        case station(String)
        /// Ni numéro ni gare, seulement la position du train : on le cherche parmi ceux de la
        /// compagnie qui passent par ses gares pivots.
        /// Vitesse et cap départagent deux trains au même endroit : celui qui attend à quai et
        /// celui qui passe, ou deux trains qui se croisent.
        case position(latitude: Double, longitude: Double, speedKmh: Int, heading: Double?, fleet: Fleet)
    }

    /// De quoi retrouver un train par sa seule position. Les `hubs` doivent être choisis pour
    /// que tout train de la compagnie passe par l'un d'eux.
    struct Fleet {
        let agency: String
        let hubs: [CLLocationCoordinate2D]
        let modes: String
    }

    private static let base = "https://api.transitous.org/api"
    private static let railModes = "HIGHSPEED_RAIL,LONG_DISTANCE,NIGHT_RAIL,REGIONAL_FAST_RAIL,REGIONAL_RAIL"
    private let timeout: TimeInterval = 8

    private let lock = NSLock()
    private var trip: TransitousTrip?
    private var key: String?
    private var lastAttempt = Date.distantPast

    /// Rend la desserte en cache tant qu'elle est assez fraîche, sinon la rafraîchit. En cas
    /// d'échec, la dernière desserte connue reste servie : mieux vaut un horaire daté que rien.
    func trip(number: String?, anchor: Anchor, completion: @escaping (TransitousTrip?) -> Void) {
        let now = Date()
        let requestKey = "\(number ?? "")|\(TransitousClient.describe(anchor))"
        var byPosition = false
        var moving = true
        if case let .position(_, _, speedKmh, _, _) = anchor {
            byPosition = true
            moving = speedKmh > 50
        }

        lock.lock()
        if key != requestKey {
            key = requestKey
            trip = nil
            lastAttempt = .distantPast
        }
        // Un train identifié par sa position ne l'est que pour ce trajet : la même rame repart
        // ensuite sous un autre numéro.
        if byPosition, let end = trip?.stops.last?.arrivalOrDeparture, now.timeIntervalSince(end) > 1200 {
            trip = nil
        }
        let cached = trip
        // À l'arrêt, plusieurs rames occupent la même gare et rien ne les départage : on attend
        // que le train roule, sans entamer le délai entre deux tentatives.
        if byPosition, cached == nil, !moving {
            lock.unlock()
            return completion(nil)
        }
        // La recherche par position interroge plusieurs gares : on la retente moins souvent.
        let wait = cached.map { TransitousClient.refreshInterval(for: $0, now: now) }
            ?? (byPosition ? 600 : 120)
        let reference = max(cached?.fetchedAt ?? .distantPast, lastAttempt)
        let due = now.timeIntervalSince(reference) >= wait
        if due { lastAttempt = now }
        lock.unlock()

        guard due else { return completion(cached) }

        let finish: (TransitousTrip?) -> Void = { [weak self] fresh in
            guard let self else { return completion(fresh ?? cached) }
            self.lock.lock()
            if let fresh, self.key == requestKey { self.trip = fresh }
            let current = self.key == requestKey ? self.trip : fresh
            self.lock.unlock()
            completion(current)
        }

        if let cached {
            loadTrip(id: cached.tripId, number: cached.number, completion: finish)
        } else if case let .position(latitude, longitude, speedKmh, heading, fleet) = anchor {
            findTrip(at: CLLocation(latitude: latitude, longitude: longitude),
                     speedKmh: speedKmh, heading: heading, fleet: fleet, completion: finish)
        } else if let number {
            findTripId(number: number, anchor: anchor) { [weak self] id in
                guard let self, let id else { return finish(nil) }
                self.loadTrip(id: id, number: number, completion: finish)
            }
        } else {
            finish(nil)
        }
    }

    /// À appeler quand la position contredit le train retenu : la recherche repart de zéro.
    func forget() {
        lock.lock()
        trip = nil
        lock.unlock()
    }

    /// Cadence des rafraîchissements. Un train sans temps réel ne change pas d'horaire : on ne le
    /// relit que de loin en loin, au cas où le temps réel apparaîtrait. Sinon 5 min, resserré à
    /// 2 min dans les 10 min qui précèdent un arrêt, là où le retard compte.
    static func refreshInterval(for trip: TransitousTrip, now: Date) -> TimeInterval {
        guard trip.isRealTime else { return 1800 }
        let next = trip.stops.compactMap(\.arrivalOrDeparture).first { $0 > now }
        if let next, next.timeIntervalSince(now) < 600 { return 120 }
        return 300
    }

    // MARK: - Recherche du train

    private func findTripId(number: String, anchor: Anchor, completion: @escaping (String?) -> Void) {
        switch anchor {
        case let .coordinate(latitude, longitude, around):
            // Fenêtre courte : une grande gare aligne plus de cent trains en deux heures.
            stopTimes(latitude: latitude, longitude: longitude,
                      from: around.addingTimeInterval(-1800), window: 3600,
                      number: number, completion: completion)
        case .position:
            completion(nil)
        case let .station(name):
            geocode(name) { [weak self] place in
                guard let self, let place else { return completion(nil) }
                self.stopTimes(latitude: place.latitude, longitude: place.longitude,
                               from: Date().addingTimeInterval(-4 * 3600), window: 8 * 3600,
                               number: number, completion: completion)
            }
        }
    }

    // MARK: - Recherche par position

    struct Candidate {
        let tripId: String
        let number: String
        let realTime: Bool
        let score: Double
    }

    /// Deux temps : les trains de la compagnie aux gares pivots, triés par vraisemblance, puis
    /// la desserte des meilleurs candidats, comparée à la position réelle.
    private func findTrip(at here: CLLocation, speedKmh: Int, heading: Double?, fleet: Fleet,
                          completion: @escaping (TransitousTrip?) -> Void) {
        let now = Date()
        let group = DispatchGroup()
        let collect = NSLock()
        var candidates: [Candidate] = []

        for hub in fleet.hubs {
            group.enter()
            // ±3 h 30 : assez pour le plus long trajet passant par une gare pivot.
            get("/v6/stoptimes", [
                ("center", "\(hub.latitude),\(hub.longitude)"), ("radius", "500"),
                ("time", TransitousClient.iso.string(from: now.addingTimeInterval(-12600))),
                ("window", "25200"), ("both", "true"), ("n", "1"),
                ("mode", fleet.modes), ("withAlerts", "false"),
            ]) { json in
                let events = (json as? [String: Any])?["stopTimes"] as? [[String: Any]] ?? []
                let found = events.compactMap {
                    TransitousClient.candidate(from: $0, hub: hub, here: here, fleet: fleet, now: now)
                }
                collect.lock()
                candidates += found
                collect.unlock()
                group.leave()
            }
        }

        group.notify(queue: .global(qos: .utility)) { [weak self] in
            guard let self else { return completion(nil) }
            let shortlist = TransitousClient.shortlist(candidates, limit: 4)
            guard !shortlist.isEmpty else { return completion(nil) }

            let trips = DispatchGroup()
            var loaded: [TransitousTrip] = []
            for candidate in shortlist {
                trips.enter()
                self.loadTrip(id: candidate.tripId, number: candidate.number) { trip in
                    collect.lock()
                    if let trip { loaded.append(trip) }
                    collect.unlock()
                    trips.leave()
                }
            }
            trips.notify(queue: .global(qos: .utility)) {
                completion(TransitousClient.bestMatch(loaded, here: here, speedKmh: speedKmh,
                                                      heading: heading, now: now))
            }
        }
    }

    /// Un passage à une gare pivot devient candidat si le train peut physiquement se trouver à
    /// la position donnée : du bon côté de la gare, à une distance compatible avec l'heure.
    static func candidate(from event: [String: Any], hub: CLLocationCoordinate2D, here: CLLocation,
                          fleet: Fleet, now: Date) -> Candidate? {
        guard let tripId = event["tripId"] as? String,
              let place = event["place"] as? [String: Any],
              (event["agencyName"] as? String)?.localizedCaseInsensitiveContains(fleet.agency) == true,
              APIValue.bool(event["tripCancelled"]) != true
        else { return nil }

        let before = APIValue.date(place["departure"] as? String) ?? APIValue.date(place["arrival"] as? String)
        let after = APIValue.date(place["arrival"] as? String) ?? APIValue.date(place["departure"] as? String)
        guard let leaves = before, let reaches = after else { return nil }

        // Avant le passage, le train vient de son origine ; après, il va vers son terminus.
        let approaching = now < reaches
        guard let far = TransitousClient.location(event[approaching ? "tripFrom" : "tripTo"]) else { return nil }
        let hubLocation = CLLocation(latitude: hub.latitude, longitude: hub.longitude)
        // Une gare pivot qui est aussi l'extrémité du trajet ne laisse rien de ce côté-là.
        guard far.distance(from: hubLocation) > 5000,
              TransitousTrip.distance(from: here, toSegment: hubLocation, far) < 80_000
        else { return nil }

        let hours = abs(now.timeIntervalSince(approaching ? reaches : leaves)) / 3600
        let km = here.distance(from: hubLocation) / 1000
        guard hours >= km / 320 - 0.25, hours <= km / 90 + 0.5 else { return nil }

        return Candidate(tripId: tripId,
                         number: event["tripShortName"] as? String ?? "",
                         realTime: APIValue.bool(event["realTime"]) == true,
                         score: abs(hours - km / 220))
    }

    /// Un même train vient de plusieurs jeux de données : on n'en garde qu'un par numéro, suivi
    /// en temps réel de préférence.
    private static func shortlist(_ candidates: [Candidate], limit: Int) -> [Candidate] {
        var byNumber: [String: Candidate] = [:]
        for candidate in candidates {
            let id = candidate.number.isEmpty ? candidate.tripId : candidate.number
            if let kept = byNumber[id] {
                let keptIsBetter = kept.realTime != candidate.realTime
                    ? kept.realTime
                    : kept.score <= candidate.score
                if keptIsBetter { continue }
            }
            byNumber[id] = candidate
        }
        return Array(byNumber.values.sorted { $0.score < $1.score }.prefix(limit))
    }

    /// Retient le train dont la position attendue est la plus proche, à condition que le point
    /// soit bien sur son trajet : mieux vaut aucune desserte qu'une desserte fausse.
    static func bestMatch(_ trips: [TransitousTrip], here: CLLocation, speedKmh: Int,
                          heading: Double?, now: Date) -> TransitousTrip? {
        let plausible = trips.compactMap { trip -> (trip: TransitousTrip, gap: CLLocationDistance)? in
            guard trip.distanceFromRoute(here) < 30_000,
                  let expected = trip.expectedLocation(now: now) else { return nil }
            if speedKmh > 50 {
                // Un train lancé n'est ni celui qui attend son départ, ni celui d'en face.
                guard let bearing = trip.expectedBearing(now: now) else { return nil }
                if let heading {
                    let turn = abs((heading - bearing + 540).truncatingRemainder(dividingBy: 360) - 180)
                    guard turn < 100 else { return nil }
                }
            }
            let gap = here.distance(from: expected)
            return gap < 80_000 ? (trip, gap) : nil
        }
        guard let nearest = plausible.map(\.gap).min() else { return nil }
        // Deux rames couplées circulent sous deux numéros aux mêmes horaires : à égalité, on
        // garde le train suivi en temps réel, puis celui dont la desserte est la plus longue.
        return plausible
            .filter { $0.gap < nearest + 3000 }
            .max { ($0.trip.isRealTime ? 1 : 0, $0.trip.stops.count) < ($1.trip.isRealTime ? 1 : 0, $1.trip.stops.count) }?
            .trip
    }

    private static func location(_ place: Any?) -> CLLocation? {
        guard let place = place as? [String: Any],
              let lat = APIValue.double(place["lat"]), let lon = APIValue.double(place["lon"])
        else { return nil }
        return CLLocation(latitude: lat, longitude: lon)
    }

    private func geocode(_ name: String, completion: @escaping (CLLocationCoordinate2D?) -> Void) {
        get("/v1/geocode", [
            ("text", name), ("type", "STOP"), ("numResults", "5"),
            ("mode", TransitousClient.railModes),
        ]) { json in
            let places = json as? [[String: Any]] ?? []
            // « Orléans » existe aussi à Palerme : on préfère une gare d'Europe de l'Ouest.
            let coordinates = places.compactMap { place -> CLLocationCoordinate2D? in
                guard let lat = APIValue.double(place["lat"]), let lon = APIValue.double(place["lon"])
                else { return nil }
                return CLLocationCoordinate2D(latitude: lat, longitude: lon)
            }
            let nearby = coordinates.first { (41...52).contains($0.latitude) && (-6...10).contains($0.longitude) }
            completion(nearby ?? coordinates.first)
        }
    }

    private func stopTimes(latitude: Double, longitude: Double, from: Date, window: Int,
                           number: String, completion: @escaping (String?) -> Void) {
        get("/v6/stoptimes", [
            ("center", "\(latitude),\(longitude)"), ("radius", "500"),
            ("time", TransitousClient.iso.string(from: from)), ("window", String(window)),
            ("both", "true"), ("n", "1"),
            ("mode", TransitousClient.railModes), ("withAlerts", "false"),
        ]) { json in
            let events = (json as? [String: Any])?["stopTimes"] as? [[String: Any]] ?? []
            completion(TransitousClient.matchingTripId(in: events, number: number))
        }
    }

    /// Un même train figure dans plusieurs jeux de données (SNCF, CFF…) : on prend celui qui est
    /// suivi en temps réel.
    static func matchingTripId(in events: [[String: Any]], number: String) -> String? {
        let matches = events.filter { event in
            if event["tripShortName"] as? String == number { return true }
            return (event["displayName"] as? String)?.hasSuffix(" \(number)") ?? false
        }
        let best = matches.first { APIValue.bool($0["realTime"]) == true } ?? matches.first
        return best?["tripId"] as? String
    }

    // MARK: - Desserte

    private func loadTrip(id: String, number: String, completion: @escaping (TransitousTrip?) -> Void) {
        // Sans `detailedLegs=false`, la réponse embarque le tracé : 36 Ko au lieu de 2.
        get("/v6/trip", [("tripId", id), ("detailedLegs", "false")]) { json in
            completion(TransitousClient.parseTrip(json, id: id, number: number, now: Date()))
        }
    }

    static func parseTrip(_ json: Any?, id: String, number: String, now: Date) -> TransitousTrip? {
        guard let legs = (json as? [String: Any])?["legs"] as? [[String: Any]], !legs.isEmpty
        else { return nil }

        var stops: [TransitousTrip.Stop] = []
        for leg in legs {
            let places = [leg["from"] as? [String: Any]].compactMap { $0 }
                + (leg["intermediateStops"] as? [[String: Any]] ?? [])
                + [leg["to"] as? [String: Any]].compactMap { $0 }
            for place in places {
                guard let stop = parseStop(place) else { continue }
                // Deux tronçons enchaînés répètent la gare de jonction.
                if stops.last?.id == stop.id { stops.removeLast() }
                stops.append(stop)
            }
        }
        guard stops.count > 1 else { return nil }
        let realTime = legs.contains { APIValue.bool($0["realTime"]) == true }
        let number = number.isEmpty ? (legs[0]["tripShortName"] as? String ?? "") : number
        return TransitousTrip(number: number, tripId: id, isRealTime: realTime,
                              stops: stops, fetchedAt: now)
    }

    private static func parseStop(_ place: [String: Any]) -> TransitousTrip.Stop? {
        guard APIValue.bool(place["cancelled"]) != true,
              let name = place["name"] as? String,
              let lat = APIValue.double(place["lat"]), let lon = APIValue.double(place["lon"])
        else { return nil }
        func date(_ field: String) -> Date? { APIValue.date(place[field] as? String) }
        return TransitousTrip.Stop(
            id: place["stopId"] as? String ?? name,
            name: name,
            latitude: lat,
            longitude: lon,
            scheduledArrival: date("scheduledArrival"),
            arrival: date("arrival"),
            scheduledDeparture: date("scheduledDeparture"),
            departure: date("departure"),
            track: place["track"] as? String,
            scheduledTrack: place["scheduledTrack"] as? String
        )
    }

    // MARK: - HTTP

    private func get(_ path: String, _ query: [(String, String)], completion: @escaping (Any?) -> Void) {
        var components = URLComponents(string: TransitousClient.base + path)
        components?.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        // URLComponents n'encode pas « + », que le serveur lirait comme une espace.
        let encoded = components?.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        components?.percentEncodedQuery = encoded
        guard let url = components?.url else { return completion(nil) }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        // Exigé par les conditions d'usage : nom, version et moyen de contact.
        request.setValue(TransitousClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode == 200 else {
                return completion(nil)
            }
            completion(try? JSONSerialization.jsonObject(with: data))
        }.resume()
    }

    private static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return "TripBar/\(version ?? "dev") (+https://github.com/antvgr/tripbar)"
    }()

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func describe(_ anchor: Anchor) -> String {
        switch anchor {
        // La gare d'ancrage peut changer en cours de route sans que le train change.
        case .coordinate: return "gps"
        case let .station(name): return name.lowercased()
        case .position: return "position"
        }
    }
}
