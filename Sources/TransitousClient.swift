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

    let number: String
    let tripId: String
    /// Faux quand la source n'alimente pas ce train en temps réel (TER) : les horaires « réels »
    /// ne sont alors que les horaires théoriques.
    let isRealTime: Bool
    let stops: [Stop]
    let fetchedAt: Date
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
    func trip(number: String, anchor: Anchor, completion: @escaping (TransitousTrip?) -> Void) {
        let now = Date()
        let requestKey = "\(number)|\(TransitousClient.describe(anchor))"

        lock.lock()
        if key != requestKey {
            key = requestKey
            trip = nil
            lastAttempt = .distantPast
        }
        let cached = trip
        let wait = cached.map { TransitousClient.refreshInterval(for: $0, now: now) } ?? 120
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
            loadTrip(id: cached.tripId, number: number, completion: finish)
        } else {
            findTripId(number: number, anchor: anchor) { [weak self] id in
                guard let self, let id else { return finish(nil) }
                self.loadTrip(id: id, number: number, completion: finish)
            }
        }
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
        case let .station(name):
            geocode(name) { [weak self] place in
                guard let self, let place else { return completion(nil) }
                self.stopTimes(latitude: place.latitude, longitude: place.longitude,
                               from: Date().addingTimeInterval(-4 * 3600), window: 8 * 3600,
                               number: number, completion: completion)
            }
        }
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
        }
    }
}
