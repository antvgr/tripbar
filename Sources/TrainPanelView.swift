import AppKit
import SwiftUI
import Combine

/// Largeur fixe du panneau (style Centre de contrôle).
private let panelWidth: CGFloat = 300

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255.0,
                  green: Double((hex >> 8) & 0xFF) / 255.0,
                  blue: Double(hex & 0xFF) / 255.0)
    }
}

extension TrainProviderDescriptor {
    /// Couleur d'accent du panneau. Portée par le descripteur : aucune vue ne connaît le réseau.
    /// Les teintes de marque sont sombres (carmillon, bleu nuit) et s'éteignent sur fond sombre :
    /// en mode sombre on garde la teinte mais on l'éclaircit.
    var accent: Color {
        let base = NSColor(srgbRed: CGFloat((accentHex >> 16) & 0xFF) / 255,
                           green: CGFloat((accentHex >> 8) & 0xFF) / 255,
                           blue: CGFloat(accentHex & 0xFF) / 255,
                           alpha: 1)
        return Color(NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? TrainProviderDescriptor.lightened(base) : base
        })
    }

    static func lightened(_ color: NSColor) -> NSColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return NSColor(hue: hue, saturation: min(saturation, 0.5), brightness: max(brightness, 0.92), alpha: alpha)
    }

    /// Logo de marque déposé dans `Resources/Logos/` : `logo-<id>.png` (+ `@2x`), et
    /// `logo-<id>-dark.png` pour une variante sombre facultative. Les logos étant des marques
    /// déposées, leur absence est le cas normal : l'en-tête retombe sur l'icône générique.
    func logo(dark: Bool) -> NSImage? {
        if dark, let variant = NSImage(named: "logo-\(id)-dark") { return variant }
        return NSImage(named: "logo-\(id)")
    }
}

// MARK: - Vue racine

struct TrainPanelView: View {
    @EnvironmentObject var store: TrainStore

    var body: some View {
        VStack(spacing: 0) {
            switch store.route {
            case .menu:
                OnboardMenuView(tint: connectedState?.provider.accent ?? .secondary)
            case .main:
                switch store.state {
                case .loading:
                    LoadingView()
                case .notConnected(let demoMode):
                    NotConnectedView(demoMode: demoMode)
                case .connected(let state):
                    ConnectedView(state: state)
                }
            }
            Divider()
            FooterView()
        }
        .frame(width: panelWidth)
    }

    private var connectedState: TrainViewState? {
        if case let .connected(state) = store.state { return state }
        return nil
    }
}

// MARK: - États simples

/// La barre de trajet de l'icône, sans position : aucun trajet en cours.
private struct IdleRouteMark: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(Color.secondary).frame(width: 12, height: 12)
            Capsule().fill(Color.secondary.opacity(0.35)).frame(width: 46, height: 4)
            Circle().strokeBorder(Color.secondary, lineWidth: 2.5).frame(width: 12, height: 12)
        }
        .accessibilityHidden(true)
    }
}

private struct LoadingView: View {
    var body: some View {
        VStack(spacing: 12) {
            IdleRouteMark()
            Text(L("Recherche du réseau embarqué…"))
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
    }
}

private struct NotConnectedView: View {
    @EnvironmentObject var store: TrainStore
    let demoMode: Bool

    private let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                IdleRouteMark()
                Text(demoMode ? L("Serveur démo indisponible") : L("Aucun trajet en cours"))
                    .font(.system(size: 18, weight: .semibold))
                Text(demoMode
                     ? L("Démarrez-le avec ./start_demo_server.sh")
                     : L("Connectez-vous au WiFi à bord : le trajet s'affiche tout seul."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if demoMode {
                PanelButton(title: L("Ouvrir le panneau démo")) { store.onOpenDemoPanel() }
            } else {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Réseaux pris en charge"))
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 7) {
                        ForEach(TrainProviders.all, id: \.descriptor.id) { source in
                            HStack(spacing: 6) {
                                Image(systemName: source.descriptor.symbolName)
                                    .foregroundColor(source.descriptor.accent)
                                    .frame(width: 16)
                                Text(source.descriptor.displayName)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 12, weight: .medium))
                        }
                    }
                }
                PanelButton(title: L("Réessayer")) { store.onRefresh() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }
}

private struct PanelButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.secondary.opacity(0.14)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - Contenu train connecté

private struct ConnectedView: View {
    @EnvironmentObject var store: TrainStore
    let state: TrainViewState

    @AppStorage("panelShowsStops") private var showsStops = false

    private var tint: Color { state.provider.accent }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HeaderView(state: state)
                HeroView(state: state)

                if state.stops.count > 1 {
                    RouteBarView(stops: state.stops, progress: state.globalProgress, tint: tint)
                }

                ChipsView(state: state)

                if !state.metrics.isEmpty {
                    Divider()
                    MetricsView(rows: state.metrics, tint: tint)
                }

                // À deux arrêts (un vol), la barre de trajet dit déjà tout.
                if state.stops.count > 2 {
                    Divider()
                    stopsDisclosure
                    if showsStops {
                        TimelineView(stops: state.stops, tint: tint)
                    }
                }

                RefreshStatusView()
                    .padding(.top, 2)
            }
            .padding(16)
        }
        .frame(maxHeight: 560)
    }

    private var toggleTitle: String {
        let count = state.stops.count
        let stops = count > 1 ? L("%d arrêts", count) : L("%d arrêt", count)
        return stops + " · " + (showsStops ? L("masquer la desserte") : L("voir la desserte"))
    }

    private var stopsDisclosure: some View {
        Button {
            showsStops.toggle()
            // Le popover ne suit pas seul la nouvelle hauteur du contenu.
            store.onLayoutChanged()
        } label: {
            HStack {
                Text(toggleTitle)
                Spacer()
                Image(systemName: showsStops ? "chevron.up" : "chevron.down")
            }
            .font(.system(size: 12))
            .foregroundColor(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

// MARK: - En-tête

private struct HeaderView: View {
    let state: TrainViewState

    @Environment(\.colorScheme) private var colorScheme

    /// Hauteur de rendu du logo, calée sur celle de l'icône qu'il remplace.
    private let logoHeight: CGFloat = 18

    private var logo: NSImage? {
        state.provider.logo(dark: colorScheme == .dark)
    }

    /// Quand le logo porte déjà l'identité de la compagnie, seul le numéro de train subsiste —
    /// et Eurostar n'en expose aucun, l'en-tête se réduit alors au logo.
    private var title: String? {
        let number = state.trainNumber.flatMap { $0.isEmpty ? nil : $0 }
        guard logo == nil else { return number.map { L("n° %@", $0) } }
        let name = state.provider.displayName
        return number.map { "\(name) \($0)" } ?? name
    }

    var body: some View {
        HStack(alignment: .center, spacing: 7) {
            if let logo = logo {
                Image(nsImage: logo)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: logoHeight)
                    // Le nom disparaît du texte : on le conserve pour VoiceOver.
                    .accessibilityLabel(state.provider.displayName)
            } else {
                Image(systemName: state.provider.symbolName)
                    .font(.system(size: 14))
                    .foregroundColor(state.provider.accent)
            }
            if let title = title {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if state.delayMin > 0 {
                Chip(symbol: "clock", text: L("+%d min", state.delayMin), foreground: .orange,
                     background: Color.orange.opacity(0.16))
            }
        }
    }
}

// MARK: - Bloc principal : compte à rebours

/// Ce qu'on regarde en premier : le temps restant avant le prochain arrêt. Sans desserte
/// (Eurostar, Vy), la vitesse prend sa place.
private struct HeroView: View {
    let state: TrainViewState

    private var nextStop: StopRow? {
        state.stops.first { $0.status == .current } ?? state.stops.first { $0.status == .upcoming }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let stop = nextStop {
                Text(stop.id == state.stops.last?.id ? L("Arrivée à") : L("Prochain arrêt"))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                Text(stop.label)
                    .font(.system(size: 18, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(HeroView.countdown(to: stop.arrivalDate) ?? stop.realTime)
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .foregroundColor(state.provider.accent)
                    arrivalDetail(stop)
                }
            } else {
                if let subtitle = state.headerSubtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(state.speedKmh > 0 ? "\(state.speedKmh)" : L("À l'arrêt"))
                        .font(.system(size: 32, weight: .semibold, design: .rounded))
                        .foregroundColor(state.provider.accent)
                    if state.speedKmh > 0 {
                        Text(L("km/h"))
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                }
            }

            if state.delayMin > 0, !state.delayCause.isEmpty {
                Text(state.delayCause)
                    .font(.system(size: 11))
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
    }

    @ViewBuilder
    private func arrivalDetail(_ stop: StopRow) -> some View {
        // Sans compte à rebours, l'heure est déjà le gros chiffre : ne pas la répéter.
        let showsTime = HeroView.countdown(to: stop.arrivalDate) != nil && !stop.realTime.isEmpty
        HStack(spacing: 4) {
            if showsTime {
                Text(L("arrivée %@", stop.realTime))
                if stop.delayMin > 0, !stop.theoricTime.isEmpty, stop.theoricTime != stop.realTime {
                    Text(stop.theoricTime).strikethrough()
                }
            }
            if let platform = stop.platform, !platform.isEmpty {
                Text((showsTime ? "· " : "") + L("voie %@", platform))
                    .foregroundColor(stop.platformChanged ? .orange : .secondary)
            }
        }
        .font(.system(size: 12))
        .foregroundColor(.secondary)
        .lineLimit(1)
    }

    /// « 42 min », « 1 h 05 », « À quai » ; `nil` quand la source ne date pas l'arrivée.
    static func countdown(to date: Date?, now: Date = Date()) -> String? {
        guard let date else { return nil }
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return L("À quai") }
        if minutes < 60 { return L("%d min", minutes) }
        return L("%1$d h %2$02d", minutes / 60, minutes % 60)
    }
}

// MARK: - Barre de trajet

/// Le motif de l'icône de l'app : départ plein, position, arrivée en anneau.
private struct RouteBarView: View {
    let stops: [StopRow]
    let progress: Double
    let tint: Color

    private let dot: CGFloat = 10
    private let marker: CGFloat = 14

    var body: some View {
        VStack(spacing: 5) {
            GeometryReader { proxy in
                let span = max(0, proxy.size.width - dot)
                let x = span * CGFloat(min(max(progress, 0), 1))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.25))
                        .frame(height: 4).padding(.horizontal, dot / 2)
                    Capsule().fill(tint)
                        .frame(width: x, height: 4).padding(.leading, dot / 2)
                    Circle().fill(tint).frame(width: dot, height: dot)
                    Circle().strokeBorder(Color.secondary, lineWidth: 2)
                        .background(Circle().fill(Color(NSColor.windowBackgroundColor)))
                        .frame(width: dot, height: dot)
                        .offset(x: span)
                    Circle().strokeBorder(tint, lineWidth: 4)
                        .background(Circle().fill(Color.white))
                        .frame(width: marker, height: marker)
                        .offset(x: x - (marker - dot) / 2)
                }
                .frame(height: marker)
            }
            .frame(height: marker)

            HStack {
                endpoint(stops.first)
                Spacer(minLength: 8)
                endpoint(stops.last)
            }
            .font(.system(size: 11))
            .foregroundColor(.secondary)
        }
    }

    /// L'heure reste toujours lisible : c'est le nom de la gare qui est tronqué.
    private func endpoint(_ stop: StopRow?) -> some View {
        HStack(spacing: 4) {
            Text(stop?.label ?? "")
                .lineLimit(1)
                .truncationMode(.tail)
            if let time = stop?.realTime, !time.isEmpty {
                Text(time).fixedSize()
            }
        }
    }
}

// MARK: - Pastilles

private struct Chip: View {
    let symbol: String
    let text: String
    var foreground: Color = .primary
    var background: Color = Color.secondary.opacity(0.14)

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text(text)
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(foreground)
        // Trois pastilles doivent tenir sur la largeur fixe du panneau : le texte rétrécit
        // plutôt que de pousser le contenu hors du popover.
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(background))
    }
}

/// Vitesse, WiFi et données : ce qui tient en une ligne, sous la barre de trajet.
private struct ChipsView: View {
    let state: TrainViewState

    private var dataText: String? {
        guard let consumed = state.dataConsumedMB, let total = state.dataTotalMB else { return nil }
        return "\(DataVolume.compactLabel(consumed)) / \(DataVolume.compactLabel(total))"
    }

    /// Ce qui ne tient pas dans une pastille : appareils connectés, remise à zéro du quota.
    private var footnote: String? {
        var parts: [String] = []
        if let devices = state.wifiDevices {
            parts.append(devices > 1 ? L("%d appareils sur le WiFi", devices) : L("%d appareil sur le WiFi", devices))
        }
        if let reset = state.dataResetTime, dataText != nil { parts.append(L("quota remis à zéro à %@", reset)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        let showsSpeed = !state.stops.isEmpty && state.speedKmh > 0
        if showsSpeed || state.wifiQuality != nil || dataText != nil {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if showsSpeed {
                        Chip(symbol: "speedometer", text: L("%d km/h", state.speedKmh))
                    }
                    if let quality = state.wifiQuality {
                        Chip(symbol: quality >= 3 ? "wifi" : "wifi.exclamationmark",
                             text: "\(quality)/5",
                             foreground: quality < 3 ? .orange : .primary)
                    }
                    if let text = dataText {
                        Chip(symbol: "arrow.up.arrow.down", text: text,
                             foreground: (state.dataRatio ?? 0) > 0.85 ? .red : .primary)
                    }
                }
                if let note = footnote {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundColor(Color.secondary.opacity(0.8))
                }
            }
        }
    }
}

// MARK: - Métriques du réseau

/// Rend les `MetricRow` fournies par la source : un réseau expose ses spécificités
/// (position, cap, opérateurs mobiles…) sans qu'aucune vue ne le connaisse.
private struct MetricsView: View {
    let rows: [MetricRow]
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups) { group in
                if group.isFootnote {
                    Text(group.rows.map { $0.text }.joined(separator: " · "))
                        .font(.system(size: 10))
                        .foregroundColor(Color.secondary.opacity(0.8))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 16) {
                        ForEach(group.rows) { row in
                            MetricPill(symbol: row.symbol, text: row.text, tint: tint)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    private struct Group: Identifiable {
        let id: String
        let rows: [MetricRow]
        var isFootnote: Bool { rows.first?.isFootnote ?? false }
    }

    /// Deux métriques `.half` consécutives partagent une ligne.
    private var groups: [Group] {
        var groups: [Group] = []
        var pending: [MetricRow] = []

        func flush() {
            guard !pending.isEmpty else { return }
            groups.append(Group(id: pending[0].id, rows: pending))
            pending = []
        }

        for row in rows {
            if row.span == .half, !row.isFootnote {
                pending.append(row)
                if pending.count == 2 { flush() }
            } else {
                flush()
                groups.append(Group(id: row.id, rows: [row]))
            }
        }
        flush()
        return groups
    }
}

// MARK: - Timeline des arrêts

private struct TimelineView: View {
    let stops: [StopRow]
    let tint: Color

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(stops.enumerated()), id: \.element.id) { index, stop in
                StopRowView(stop: stop,
                            tint: tint,
                            isFirst: index == 0,
                            isLast: index == stops.count - 1)
            }
        }
    }
}

private struct StopRowView: View {
    let stop: StopRow
    let tint: Color
    let isFirst: Bool
    let isLast: Bool

    private var dotColor: Color {
        stop.status == .upcoming ? .secondary : tint
    }

    private var symbol: String {
        switch stop.status {
        case .passed:   return "checkmark.circle.fill"
        case .current:  return "record.circle.fill"
        case .upcoming: return "circle"
        }
    }

    /// Voie annoncée. En cas de changement, la voie prévue est barrée et la nouvelle passe en
    /// orange — même traitement que les horaires retardés juste à côté.
    @ViewBuilder
    private var platformLabel: some View {
        if let platform = stop.platform, !platform.isEmpty {
            if stop.platformChanged, let scheduled = stop.scheduledPlatform {
                HStack(spacing: 3) {
                    Text(L("voie"))
                        .foregroundColor(.secondary)
                    Text(scheduled)
                        .strikethrough()
                        .foregroundColor(.secondary)
                    Text(platform)
                        .foregroundColor(.orange)
                }
                .font(.system(size: 11, weight: .medium))
                .fixedSize()
            } else {
                Text(L("voie %@", platform))
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize()
            }
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack(alignment: .top) {
                Rectangle()
                    .fill(Color.secondary.opacity(0.35))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
                    .padding(.top, isFirst ? 9 : 0)
                    .padding(.bottom, isLast ? 9 : 0)
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundColor(dotColor)
            }
            .frame(width: 18)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(stop.label)
                    .font(.system(size: 12, weight: stop.status == .current ? .semibold : .regular))
                    .foregroundColor(stop.status == .upcoming ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                if stop.delayMin > 0 && !stop.theoricTime.isEmpty && stop.theoricTime != stop.realTime {
                    Text(stop.theoricTime)
                        .strikethrough()
                        .foregroundColor(.secondary)
                    Text(stop.realTime)
                        .foregroundColor(.orange)
                } else if !stop.realTime.isEmpty {
                    Text(stop.realTime)
                        .foregroundColor(.secondary)
                }
                platformLabel
            }
            .font(.system(size: 12))
            .padding(.bottom, isLast ? 0 : 12)
        }
    }
}

// MARK: - Métrique

private struct MetricPill: View {
    let symbol: String
    let text: String
    var tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).foregroundColor(tint)
            Text(text).foregroundColor(.primary)
        }
        .font(.system(size: 12, weight: .medium))
    }
}

// MARK: - Indicateur discret d'actualisation

private struct RefreshStatusView: View {
    @EnvironmentObject var store: TrainStore
    @State private var now = Date()
    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.timeZone = .current
        return formatter
    }()

    var body: some View {
        HStack {
            Spacer()
            if let text = statusText {
                Text(text)
                    .font(.system(size: 10))
                    .foregroundColor(Color.secondary.opacity(0.7))
            }
            Spacer()
        }
        .onReceive(ticker) { now = $0 }
    }

    private var statusText: String? {
        guard let last = store.lastRefreshDate else { return nil }
        let elapsed = now.timeIntervalSince(last)
        let remaining = max(0, Int((store.refreshInterval - elapsed).rounded()))
        return L("Actualisé à %1$@ · prochaine dans %2$d s", RefreshStatusView.timeFormatter.string(from: last), remaining)
    }
}

// MARK: - Carte du bar-restaurant

/// Second écran du popover. La carte n'est chargée qu'à l'ouverture, jamais dans le cycle de
/// rafraîchissement : elle pèse ~90 Ko et ne change pas d'une minute à l'autre.
private struct OnboardMenuView: View {
    @EnvironmentObject var store: TrainStore
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            content
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Button {
                store.onCloseMenu()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .help(L("Retour"))

            Text(L("Bar-restaurant"))
                .font(.system(size: 13, weight: .semibold))
            Spacer(minLength: 4)
            if case let .loaded(menu) = store.menu {
                Chip(symbol: "checkmark", text: L("%1$d sur %2$d", menu.availableCount, menu.itemCount))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var content: some View {
        switch store.menu {
        case .idle, .loading:
            VStack(spacing: 10) {
                ProgressView()
                Text(L("Chargement de la carte…"))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 34)

        case .unavailable:
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 20))
                    .foregroundColor(.secondary)
                Text(L("Carte indisponible"))
                    .font(.system(size: 18, weight: .semibold))
                Text(L("Le service de commande à bord n'est pas actif sur ce train."))
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)

        case .loaded(let menu):
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Libellés en allemand : c'est la seule langue que l'API expose.
                    ForEach(menu.categories) { category in
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(category.name)
                                    .font(.system(size: 15, weight: .semibold))
                                Spacer()
                                Text(L("%1$d sur %2$d", category.availableCount, category.items.count))
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                            .padding(.bottom, 6)
                            ForEach(Array(category.items.enumerated()), id: \.element.id) { index, item in
                                if index > 0 { Divider() }
                                itemRow(item)
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .frame(maxHeight: 420)
        }
    }

    private func itemRow(_ item: OnboardMenu.Item) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 12))
                    .foregroundColor(item.available ? .primary : .secondary)
                    .strikethrough(!item.available)
                if let detail = item.detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundColor(Color.secondary.opacity(0.8))
                }
            }
            Spacer(minLength: 4)
            if item.available {
                if let price = item.price {
                    Text(price)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(tint)
                        .fixedSize()
                }
            } else {
                Text(L("Épuisé"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
                    .fixedSize()
            }
        }
    }
}

// MARK: - Pied de page (actions + réglages + debug)

private struct FooterView: View {
    @EnvironmentObject var store: TrainStore

    @AppStorage("notifyBeforeArrivalEnabled") private var notifyEnabled = true
    @AppStorage("notifyBeforeArrivalMinutes") private var notifyMinutes = 10
    @AppStorage("notifyBeforeArrivalTarget") private var notifyTarget = "selectedArrival"
    @AppStorage("notifyPlatformChangeEnabled") private var notifyPlatform = true
    @AppStorage(TransitousClient.enabledKey) private var onlineTimetable = true
    @AppStorage("isDemoMode") private var demoMode = false
    @AppStorage("demoOperator") private var demoProvider = "sncf"

    private let leadTimes = [5, 10, 15]

    var body: some View {
        HStack(spacing: 4) {
            footerButton("arrow.2.circlepath", help: L("Actualiser")) { store.onRefresh() }

            if showsMenuButton {
                footerButton("fork.knife", help: L("Bar-restaurant")) { store.onOpenMenu() }
            }

            settingsMenu

            Spacer()

            footerButton("info.circle", help: L("À propos")) { store.onOpenAbout() }
            footerButton("power", help: L("Quitter")) { store.onQuit() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var connectedState: TrainViewState? {
        if case let .connected(state) = store.state { return state }
        return nil
    }

    /// L'icône n'apparaît que sur un réseau qui expose une carte.
    private var showsMenuButton: Bool {
        connectedState?.provider.features.contains(.onboardMenu) ?? false
    }

    /// Réglages d'arrivée inutiles sur un réseau sans desserte (Eurostar) : on les masque
    /// plutôt que d'afficher des options sans effet.
    private var showsArrivalSettings: Bool {
        connectedState?.provider.features.contains(.journey) ?? true
    }

    private var arrival: (options: [ArrivalOption], selectedId: String?)? {
        guard let state = connectedState, !state.arrivalOptions.isEmpty else { return nil }
        return (state.arrivalOptions, state.selectedArrivalId)
    }

    private var settingsMenu: some View {
        Menu {
            if let arrival = arrival {
                Menu(L("Gare d'arrivée")) {
                    ForEach(arrival.options) { option in
                        Button {
                            store.onSelectArrival(option.id)
                        } label: {
                            checkLabel(option.label, on: option.id == arrival.selectedId)
                        }
                    }
                }
                Divider()
            }

            if connectedState?.provider.features.contains(.manualTrainNumber) == true {
                Button(L("Numéro de train…")) { store.onPromptTrainNumber() }
                Divider()
            }

            if connectedState?.provider.features.contains(.onlineTimetable) == true {
                Button {
                    onlineTimetable.toggle()
                    store.onSettingsChanged()
                } label: {
                    checkLabel(L("Horaires en ligne (Transitous)"), on: onlineTimetable)
                }
                // Lien exigé par les conditions d'usage de Transitous.
                Button(L("Sources des horaires…")) { NSWorkspace.shared.open(TransitousClient.sourcesURL) }
                Divider()
            }

            if showsArrivalSettings {
                Button {
                    notifyEnabled.toggle()
                    store.onSettingsChanged()
                } label: {
                    checkLabel(L("Notification avant arrivée"), on: notifyEnabled)
                }

                Menu(L("Délai de notification")) {
                    ForEach(leadTimes, id: \.self) { minutes in
                        Button {
                            notifyMinutes = minutes
                            store.onSettingsChanged()
                        } label: {
                            checkLabel(L("%d min", minutes), on: notifyMinutes == minutes)
                        }
                    }
                }

                Menu(L("Type de notification")) {
                    Button {
                        notifyTarget = "selectedArrival"
                        store.onSettingsChanged()
                    } label: {
                        checkLabel(L("Gare d'arrivée sélectionnée"), on: notifyTarget == "selectedArrival")
                    }
                    Button {
                        notifyTarget = "nextStop"
                        store.onSettingsChanged()
                    } label: {
                        checkLabel(L("Prochaine gare"), on: notifyTarget == "nextStop")
                    }
                }

                Button {
                    notifyPlatform.toggle()
                    store.onSettingsChanged()
                } label: {
                    checkLabel(L("Notifier un changement de voie"), on: notifyPlatform)
                }
            }

            Divider()
            debugMenu
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(BorderlessButtonMenuStyle())
        .fixedSize()
        .help(L("Réglages"))
    }

    /// Sous-menu des réglages : un pictogramme de débogage n'a pas sa place dans le pied de page.
    private var debugMenu: some View {
        Menu(L("Développement")) {
            Button {
                store.onToggleDemo()
            } label: {
                checkLabel(L("Mode Démo (serveur local)"), on: demoMode)
            }
            if demoMode {
                Menu(L("Réseau simulé")) {
                    ForEach(TrainProviders.all, id: \.descriptor.id) { source in
                        Button {
                            store.onSetDemoOperator(source.descriptor.id)
                        } label: {
                            checkLabel(source.descriptor.displayName, on: source.descriptor.id == demoProvider)
                        }
                    }
                }
            }
            Button(L("Ouvrir le panneau démo")) { store.onOpenDemoPanel() }
            Divider()
            Button {
                store.onCopyJSON()
            } label: {
                Label(L("Copier le JSON"), systemImage: "doc.on.doc")
            }
        }
    }

    @ViewBuilder
    private func checkLabel(_ title: String, on: Bool) -> some View {
        if on {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func footerButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(.secondary)
                .frame(width: 26, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
        .help(help)
    }
}
