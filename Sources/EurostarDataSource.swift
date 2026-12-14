import CoreLocation
import Foundation

/// WiFi Eurostar (transmanche et continental ex-Thalys) : portail Icomera « Internet Ombord ».
/// Aucune donnée de trajet : l'API PIS du portail répond `journey not found` là où elle a été
/// testée, donc ni desserte, ni retard, ni ETA — d'où un bloc position / réseau à la place.
///
/// La même plateforme Icomera équipe d'autres opérateurs (Vy) : ils réutilisent cette classe avec
/// leur propre descripteur (voir `vy`).
final class EurostarDataSource: TrainDataSource {

    static let eurostar = TrainProviderDescriptor(
        id: "eurostar",
        displayName: "Eurostar",
        ssids: ["eurostarwifi", "eurostar wifi", "eurostar", "eurostartrainswifi", "_eurostar_wifi", "thalysnet", "_thalysnet"],
        accentHex: 0x173D85,
        features: [.speed, .position, .uplink, .dataQuota, .onlineTimetable],
        apiHost: "www.ombord.info",
        requiresPrivateAPIHost: true
    )

    /// Trains Vy (ex-NSB), ligne de Bergen notamment : portail Icomera, même API qu'Eurostar.
    /// Pas de contrôle d'hôte privé : le comportement DNS à bord n'a pas été mesuré.
    static let vy = TrainProviderDescriptor(
        id: "vy",
        displayName: "Vy",
        ssids: ["vy-wifi", "vy wifi", "vywifi", "nsb_interaktiv", "nsb interaktiv", "nsb-wifi"],
        accentHex: 0x00704A,
        features: [.speed, .position, .uplink, .dataQuota],
        apiHost: "www.ombord.info",
        requiresPrivateAPIHost: false
    )

    /// Tout Eurostar passe par Paris-Nord ou Bruxelles-Midi : ces deux gares suffisent à
    /// retrouver un train dont on ne connaît que la position.
    static let eurostarFleet = TransitousClient.Fleet(
        agency: "Eurostar",
        hubs: [CLLocationCoordinate2D(latitude: 48.8809, longitude: 2.3553),
               CLLocationCoordinate2D(latitude: 50.8357, longitude: 4.3353)],
        modes: "HIGHSPEED_RAIL"
    )

    let descriptor: TrainProviderDescriptor
    private let probesPortal: Bool
    private let fleet: TransitousClient.Fleet?
    private let client = EurostarAPIClient()
    private let transitous = TransitousClient()

    /// `probesPortal: false` : le réseau n'est reconnu que par son SSID. Deux opérateurs partagent
    /// le même portail, donc une sonde positive ne dirait pas lequel des deux est à bord.
    /// `fleet: nil` : pas de recherche de desserte en ligne pour cet opérateur.
    init(descriptor: TrainProviderDescriptor = EurostarDataSource.eurostar, probesPortal: Bool = true,
         fleet: TransitousClient.Fleet? = EurostarDataSource.eurostarFleet) {
        self.descriptor = descriptor
        self.probesPortal = probesPortal
        self.fleet = fleet
    }

    func probe(completion: @escaping (Bool) -> Void) {
        guard probesPortal else { return completion(false) }
        client.probe(completion: completion)
    }

    func fetch(completion: @escaping (TrainSnapshot?) -> Void) {
        client.fetchAll { [weak self] snapshot in
            guard let self, let snapshot else {
                completion(nil)
                return
            }
            self.findTrip(for: snapshot) { completion(self.makeSnapshot(snapshot, trip: $0)) }
        }
    }

    /// Le portail Icomera ne donne ni numéro ni desserte : le train est retrouvé chez Transitous
    /// par sa position, puis écarté si celle-ci s'éloigne de son trajet.
    private func findTrip(for snap: EurostarSnapshot, completion: @escaping (TransitousTrip?) -> Void) {
        guard TransitousClient.isEnabled, let fleet,
              let latitude = snap.latitude, let longitude = snap.longitude
        else { return completion(nil) }

        transitous.trip(number: nil,
                        anchor: .position(latitude: latitude, longitude: longitude,
                                          speedKmh: snap.speedKmh, heading: snap.headingDeg,
                                          fleet: fleet)) { [weak self] trip in
            guard let trip else { return completion(nil) }
            let here = CLLocation(latitude: latitude, longitude: longitude)
            guard trip.distanceFromRoute(here) < 40_000 else {
                self?.transitous.forget()
                return completion(nil)
            }
            completion(trip)
        }
    }

    func makeSnapshot(_ snap: EurostarSnapshot, trip: TransitousTrip? = nil, now: Date = Date()) -> TrainSnapshot {
        var state = TrainViewState(
            provider: descriptor,
            // La plateforme Icomera n'expose aucun numéro commercial, seulement la rame.
            trainNumber: nil,
            headerSubtitle: snap.rameNumber.map { L("Rame %@", $0) } ?? snap.systemName,
            speedKmh: snap.speedKmh
        )

        if let used = snap.dataUsedMB, let limit = snap.dataLimitMB, limit > 0 {
            state.dataConsumedMB = used
            state.dataTotalMB = limit
            state.dataRemainingMB = max(0, limit - used)
            state.dataRatio = max(0, min(1, used / limit))
        }

        state.metrics = metrics(for: snap, hasTrip: trip != nil)
        guard let trip else {
            return TrainSnapshot(viewState: state, badge: badge(for: snap), rawPayloads: snap.raw)
        }

        // À l'arrêt près d'une gare du trajet : le train y est, quoi que disent les horaires.
        var stoppedIndex: Int?
        if snap.speedKmh < 5, let latitude = snap.latitude, let longitude = snap.longitude {
            let here = CLLocation(latitude: latitude, longitude: longitude)
            stoppedIndex = trip.stops.firstIndex { here.distance(from: $0.location) < 1500 }
        }
        let nextStopIndex = stoppedIndex
            ?? trip.stops.firstIndex { ($0.arrivalOrDeparture ?? .distantPast) > now }
            ?? trip.stops.count - 1
        let stops = trip.stopRows(nextStopIndex: nextStopIndex)

        var arrivalIndex = stops.count - 1
        if let savedId = UserDefaults.standard.string(forKey: "arrivalStationId"),
           let index = stops.firstIndex(where: { $0.id == savedId || $0.label == savedId }),
           index >= nextStopIndex {
            arrivalIndex = index
        }
        let arrivalStop = stops[arrivalIndex]
        let delayMin = max(0, arrivalStop.delayMin)
        let progress = trip.progress(now: now)

        state.provider = descriptor.adding(.journey)
        state.trainNumber = trip.number.isEmpty ? nil : trip.number
        state.headerSubtitle = "→ \(arrivalStop.label)"
        state.stops = stops
        state.globalProgress = progress
        state.delayMin = delayMin
        state.arrivalOptions = stops.map { ArrivalOption(id: $0.id, label: $0.label) }
        state.selectedArrivalId = arrivalStop.id

        var raw = snap.raw
        raw["transitous"] = ["train": trip.number, "tripId": trip.tripId, "realTime": trip.isRealTime,
                             "stops": trip.stops.map(\.name)]

        let short = LyriaDataSource.shortStationName(arrivalStop.label)
        let badge = StatusBadge(
            text: short,
            destination: short,
            arrivalDate: arrivalStop.arrivalDate,
            stoppedStation: stoppedIndex.map { LyriaDataSource.shortStationName(stops[$0].label) },
            progress: progress,
            delayMin: delayMin
        )
        let journey = JourneyContext(nextStopIndex: nextStopIndex,
                                     selectedArrivalIndex: arrivalIndex,
                                     isStoppedAtStation: stoppedIndex != nil)
        return TrainSnapshot(viewState: state, badge: badge, rawPayloads: raw, journey: journey)
    }

    private func badge(for snap: EurostarSnapshot) -> StatusBadge {
        let text = snap.speedKmh > 0
            ? "\(descriptor.displayName) · \(L("%d km/h", snap.speedKmh))"
            : "\(descriptor.displayName) · \(L("à l'arrêt"))"
        return StatusBadge(text: text, progress: nil)
    }

    private func metrics(for snap: EurostarSnapshot, hasTrip: Bool) -> [MetricRow] {
        var rows: [MetricRow] = []

        if let latitude = snap.latitude, let longitude = snap.longitude {
            let text = String(format: "%.4f° %@ · %.4f° %@",
                              abs(latitude), latitude >= 0 ? L("N") : L("S"),
                              abs(longitude), longitude >= 0 ? L("E") : L("O"))
            rows.append(MetricRow(id: "position", symbol: "location.fill", text: text))
        }
        if let altitude = snap.altitudeM {
            rows.append(MetricRow(id: "altitude",
                                  symbol: "arrow.up",
                                  text: L("%d m d'altitude", Int(altitude.rounded())),
                                  span: .half))
        }
        // Le cap n'a pas de sens à l'arrêt : le GPS dérive.
        if let heading = snap.headingDeg, snap.speedKmh > 0 {
            rows.append(MetricRow(id: "heading",
                                  symbol: "location.north.fill",
                                  text: L("Cap %1$@ (%2$d°)", EurostarDataSource.cardinal(heading), Int(heading.rounded())),
                                  span: .half))
        }
        if let uplink = uplinkText(snap) {
            rows.append(MetricRow(id: "uplink",
                                  symbol: "antenna.radiowaves.left.and.right",
                                  text: uplink))
        }
        if !snap.operators.isEmpty {
            let text = snap.operators
                .map { $0.links > 1 ? "\($0.name) ×\($0.links)" : $0.name }
                .joined(separator: " · ")
            rows.append(MetricRow(id: "operators", symbol: "simcard", text: text))
        }
        if let online = snap.devicesOnline {
            let text: String
            if let total = snap.devicesTotal, total > online {
                text = online > 1
                    ? L("%1$d appareils en ligne sur %2$d", online, total)
                    : L("%1$d appareil en ligne sur %2$d", online, total)
            } else {
                text = online > 1 ? L("%d appareils en ligne", online) : L("%d appareil en ligne", online)
            }
            rows.append(MetricRow(id: "devices", symbol: "person.2.fill", text: text))
        }
        // Sans quota annoncé, la jauge de données n'est pas affichable : on montre la conso brute.
        if snap.dataLimitMB == nil, let used = snap.dataUsedMB {
            rows.append(MetricRow(id: "data",
                                  symbol: "arrow.up.arrow.down.circle",
                                  text: L("%@ utilisés", DataVolume.label(used))))
        }
        if let mbps = snap.bandwidthDownMbps {
            rows.append(MetricRow(id: "bandwidth",
                                  symbol: "speedometer",
                                  text: L("Débit max %.0f Mbit/s", mbps),
                                  span: .half))
        }
        if let text = EurostarDataSource.sessionLeftText(snap.sessionSecondsLeft) {
            rows.append(MetricRow(id: "session", symbol: "hourglass", text: text, span: .half))
        }

        // Le train n'est pas annoncé par le portail : dire d'où vient la desserte, et qu'elle
        // repose sur un rapprochement.
        guard !hasTrip else {
            rows.append(.footnote(L("Train reconnu à sa position · horaires : Transitous")))
            return rows
        }

        let network = descriptor.displayName
        var footnote = L("Desserte et horaires non fournis par le WiFi %@.", network)
        if let satellites = snap.satellites {
            footnote = satellites > 1
                ? L("%1$d satellites · desserte et horaires non fournis par le WiFi %2$@.", satellites, network)
                : L("%1$d satellite · desserte et horaires non fournis par le WiFi %2$@.", satellites, network)
        }
        rows.append(.footnote(footnote))

        return rows
    }

    /// « Reste 1 h 20 » / « Reste 45 min ». `nil` quand la plateforme n'impose aucune durée.
    private static func sessionLeftText(_ seconds: Int?) -> String? {
        guard let seconds, seconds > 0 else { return nil }
        let minutes = seconds / 60
        guard minutes >= 60 else { return L("Reste %d min", max(1, minutes)) }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest > 0 ? L("Reste %1$d h %2$d", hours, rest) : L("Reste %d h", hours)
    }

    /// « 4G · 5/5 liens · -35 dBm », ou « Hors ligne » si le routeur n'a plus de lien montant.
    private func uplinkText(_ snap: EurostarSnapshot) -> String? {
        if snap.isOnline == false && snap.uplinkLinksUp == 0 { return L("Hors ligne") }

        var parts: [String] = []
        if let technology = snap.technologyLabel { parts.append(technology) }
        if snap.uplinkLinksTotal > 0 { parts.append(L("%1$d/%2$d liens", snap.uplinkLinksUp, snap.uplinkLinksTotal)) }
        if let rssi = snap.uplinkRSSI { parts.append(L("%d dBm", rssi)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Cap en degrés → point cardinal (16 secteurs). Les clés sont françaises, « O » pour ouest.
    private static func cardinal(_ degrees: Double) -> String {
        let names = [L("N"), L("NNE"), L("NE"), L("ENE"), L("E"), L("ESE"), L("SE"), L("SSE"),
                     L("S"), L("SSO"), L("SO"), L("OSO"), L("O"), L("ONO"), L("NO"), L("NNO")]
        let normalized = degrees.truncatingRemainder(dividingBy: 360)
        let positive = normalized < 0 ? normalized + 360 : normalized
        return names[Int((positive / 22.5).rounded()) % names.count]
    }
}
