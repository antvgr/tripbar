import Foundation

/// WiFi des TER / trains régionaux équipés par Nomad Digital (vu à bord d'un REMI Express,
/// Centre-Val de Loire). Le portail partage l'hôte `wifi.sncf` avec les TGV mais pas son API :
/// seul `/api/v1/connection/data-usage` répond en JSON, sans trajet ni position.
/// La desserte vient donc de Transitous, à partir d'un numéro de train et d'une gare du trajet
/// saisis par l'utilisateur. La qualité du signal passe par MQTT (`nde1.nomadrail.com:9001`),
/// injoignable depuis le train.
final class NomadDataSource: TrainDataSource {

    static let trainNumberKey = "nomadTrainNumber"
    /// Une gare du trajet : Transitous ne sait pas chercher un train par son seul numéro.
    static let stationKey = "nomadStation"

    let descriptor = TrainProviderDescriptor(
        id: "nomad",
        displayName: "WiFi Nomad",
        ssids: ["wifi_remi"],
        accentHex: 0x0F6E6E,
        features: [.journey, .dataQuota, .manualTrainNumber, .onlineTimetable],
        apiHost: "wifi.sncf",
        requiresPrivateAPIHost: true
    )

    private let usageURL = URL(string: "https://wifi.sncf/api/v1/connection/data-usage")!
    private let timeout: TimeInterval = 5
    private let transitous = TransitousClient()

    func probe(completion: @escaping (Bool) -> Void) {
        APIBody.fetch(url: usageURL, timeout: timeout) { json in
            completion(NomadDataSource.looksLikeUsage(json))
        }
    }

    func fetch(completion: @escaping (TrainSnapshot?) -> Void) {
        let defaults = UserDefaults.standard
        let number = defaults.string(forKey: NomadDataSource.trainNumberKey)
        let station = defaults.string(forKey: NomadDataSource.stationKey)
        let group = DispatchGroup()
        var usage: [String: Any]?
        var trip: TransitousTrip?

        group.enter()
        APIBody.fetch(url: usageURL, timeout: timeout) { usage = $0; group.leave() }

        if TransitousClient.isEnabled, let number, let station {
            group.enter()
            transitous.trip(number: number, anchor: .station(station)) { trip = $0; group.leave() }
        }

        group.notify(queue: .global(qos: .utility)) { [weak self] in
            guard let self, let usage, NomadDataSource.looksLikeUsage(usage) else {
                completion(nil)
                return
            }
            completion(self.makeSnapshot(usage: usage, trip: trip,
                                         requestedNumber: number, station: station))
        }
    }

    /// Le portail SNCF sert une page HTML pour tout chemin inconnu : seul le contenu tranche.
    static func looksLikeUsage(_ json: [String: Any]?) -> Bool {
        guard let json else { return false }
        return json["consumed_data"] != nil && json["quota"] != nil
    }

    // MARK: - Instantané

    func makeSnapshot(usage: [String: Any], trip: TransitousTrip?, requestedNumber: String?,
                      station: String?, now: Date = Date()) -> TrainSnapshot {
        let used = APIValue.double(usage["consumed_data"]) ?? 0
        let quota = APIValue.double(usage["quota"]) ?? 0
        let remaining = APIValue.double(usage["remaining_data"]) ?? max(0, quota - used)

        var state = TrainViewState(provider: descriptor, trainNumber: requestedNumber, headerSubtitle: nil)
        if quota > 0 {
            state.dataConsumedMB = used
            state.dataTotalMB = quota
            state.dataRemainingMB = remaining
            state.dataRatio = max(0, min(1, used / quota))
        }

        var raw: [String: Any] = ["data-usage": usage]
        guard let trip else {
            state.metrics = [.footnote(NomadDataSource.missingTripNote(number: requestedNumber,
                                                                       station: station))]
            let text = quota > 0
                ? "\(descriptor.displayName) · \(L("%@ restants", DataVolume.label(remaining)))"
                : descriptor.displayName
            return TrainSnapshot(viewState: state,
                                 badge: StatusBadge(text: text, progress: nil),
                                 rawPayloads: raw)
        }
        raw["trip"] = ["train": trip.number, "tripId": trip.tripId, "realTime": trip.isRealTime,
                       "stops": trip.stops.map(\.name)]

        let stoppedIndex = trip.stops.firstIndex { stop in
            guard let arrival = stop.arrival, let departure = stop.departure else { return false }
            return arrival <= now && now <= departure && departure > arrival
        }
        let nextStopIndex = stoppedIndex
            ?? trip.stops.firstIndex { ($0.arrivalOrDeparture ?? .distantPast) > now }
            ?? trip.stops.count - 1
        let progress = NomadDataSource.progress(trip, now: now)

        let stops = trip.stops.enumerated().map { index, stop -> StopRow in
            StopRow(
                id: stop.id,
                label: stop.name,
                theoricTime: stop.scheduled.map(APIValue.time) ?? "",
                realTime: stop.arrivalOrDeparture.map(APIValue.time) ?? "",
                arrivalDate: stop.arrivalOrDeparture,
                delayMin: trip.isRealTime ? stop.delayMin : 0,
                status: index < nextStopIndex ? .passed : (index == nextStopIndex ? .current : .upcoming),
                platform: stop.track,
                scheduledPlatform: stop.scheduledTrack
            )
        }

        var arrivalIndex = stops.count - 1
        if let savedId = UserDefaults.standard.string(forKey: "arrivalStationId"),
           let index = stops.firstIndex(where: { $0.id == savedId || $0.label == savedId }),
           index >= nextStopIndex {
            arrivalIndex = index
        }
        let arrivalStop = stops[arrivalIndex]
        let delayMin = max(0, arrivalStop.delayMin)

        state.stops = stops
        state.globalProgress = progress
        state.delayMin = delayMin
        state.headerSubtitle = "→ \(arrivalStop.label)"
        state.arrivalOptions = stops.map { ArrivalOption(id: $0.id, label: $0.label) }
        state.selectedArrivalId = arrivalStop.id
        state.metrics = [.footnote(trip.isRealTime
            ? L("Horaires et retard en direct : Transitous")
            : L("Horaires théoriques (Transitous) : pas de retard en direct pour ce train."))]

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

    private static func missingTripNote(number: String?, station: String?) -> String {
        guard TransitousClient.isEnabled else {
            return L("Desserte en ligne désactivée dans les réglages.")
        }
        guard let number, let station else {
            return L("Saisis le numéro de train et une gare du trajet (réglages) pour afficher la desserte.")
        }
        return L("Train %1$@ introuvable à %2$@.", number, station)
    }

    /// Avancement 0…1 dans le temps de parcours : sans tracé ni position, c'est la seule mesure
    /// disponible, et elle épouse mieux la voie qu'une distance à vol d'oiseau entre gares.
    private static func progress(_ trip: TransitousTrip, now: Date) -> Double {
        guard let start = trip.stops.first?.departure ?? trip.stops.first?.arrival,
              let end = trip.stops.last?.arrival ?? trip.stops.last?.departure,
              end > start else { return 0 }
        return max(0, min(1, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }
}
