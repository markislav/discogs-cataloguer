import SwiftUI
import Charts
import CatalogCore

/// The top of My crate: what's on the turntable, or ways to put something on.
struct ListeningSection: View {
    @Environment(PlayLogStore.self) private var playLog
    @Environment(LibraryStore.self) private var library
    @State private var showListening = false

    var body: some View {
        Section {
            if let now = playLog.nowPlaying, let item = library.ownedItem(now.releaseId) {
                Button { showListening = true } label: { NowPlayingRow(item: item, now: now) }
                    .buttonStyle(.plain)
                if playLog.isOverdue(), let next = playLog.nextSide {
                    SideCatchUp(next: next)
                }
            } else {
                Button { showListening = true } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "record.circle").font(.system(size: 30)).foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Put a record on").font(.headline)
                            Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .sheet(isPresented: $showListening) { ListeningView() }
        .onAppear { playLog.settleOverdue() }
    }

    private var subtitle: String {
        let minutes = playLog.plays.filter { Calendar.current.isDate($0.started, equalTo: .now, toGranularity: .month) }
            .map(\.seconds).reduce(0, +) / 60
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min of records this month"
             : minutes > 0 ? "\(minutes) min of records this month"
             : "Let Crate pick one, or listen and log it"
    }
}

/// The side ended a while ago and nobody said: ask, rather than guess, whether the next side got a spin.
struct SideCatchUp: View {
    let next: Side
    @Environment(PlayLogStore.self) private var playLog

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Did \(next.label.isEmpty ? "the next side" : next.label) get a spin too?").font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                Button("Yes") { withAnimation { playLog.playedNextSide() } }
                    .buttonStyle(.borderedProminent)
                Button("No, that was it") { withAnimation { playLog.stop() } }
                    .buttonStyle(.bordered)
            }
            .controlSize(.small)
        }
        .tint(Theme.accent)
        .padding(.vertical, 4)
    }
}

/// Cover, side and the time left on it.
struct NowPlayingRow: View {
    let item: DiscogsItem
    let now: NowPlaying
    @Environment(PlayLogStore.self) private var playLog

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let side = playLog.currentSide
            let elapsed = Int(context.date.timeIntervalSince(now.sideStarted))
            HStack(spacing: 12) {
                CoverImage(url: item.largeCover.flatMap(URL.init(string:)), title: item.displayTitle, size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Now playing\(side.map { $0.label.isEmpty ? "" : " · \($0.label)" } ?? "")")
                        .font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                    Text(DisplayName.clean(item.title)).font(.headline).lineLimit(1)
                    Text(item.displayArtist).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if let total = side?.seconds {
                    let left = max(0, total - elapsed)
                    Text(left == 0 ? "Flip" : Self.clock(left))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(left == 0 ? Theme.accent : .primary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    static func clock(_ s: Int) -> String { String(format: "%d:%02d", s / 60, s % 60) }
}

/// Everything about listening: now playing with the side's tracks, pick me a record, listen
/// with the microphone, and what the log shows.
struct ListeningView: View {
    @Environment(PlayLogStore.self) private var playLog
    @Environment(LibraryStore.self) private var library
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var listener = SongListener()
    @State private var pick: Pick?
    @State private var skipped: Set<Int> = []
    @State private var openRelease: ReleaseRef?
    @State private var stats: ListeningStats?
    @State private var searching = false
    @State private var canListen = !SongListener.unavailable

    var body: some View {
        NavigationStack {
            List {
                if let now = playLog.nowPlaying, let item = library.ownedItem(now.releaseId) {
                    nowPlaying(item, now)
                } else {
                    putOn
                }
                if let stats { log(stats) }
            }
            .crateBackground()
            .navigationTitle("Listening")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $openRelease) { ReleaseSheet(ref: $0) }
            .sheet(isPresented: $searching) { ShelfSearch() }
            .task(id: playLog.plays.count) { refreshStats() }
            .onDisappear { listener.cancel() }
        }
    }

    private func refreshStats() {
        let plays = playLog.plays, items = library.library.items, cleaned = playLog.stylusCleaned
        Task {
            stats = await Task.detached(priority: .userInitiated) {
                ListeningStats(plays: plays, items: items, stylusCleaned: cleaned)
            }.value
        }
    }

    // MARK: Now playing

    @ViewBuilder private func nowPlaying(_ item: DiscogsItem, _ now: NowPlaying) -> some View {
        Section {
            VStack(spacing: 12) {
                Button { openRelease = ReleaseRef(releaseId: item.releaseId) } label: {
                    CoverImage(url: item.largeCover.flatMap(URL.init(string:)), title: item.displayTitle, size: 200, cornerRadius: 10)
                        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                VStack(spacing: 2) {
                    Text(DisplayName.clean(item.title)).font(.title3.bold()).multilineTextAlignment(.center)
                    Text(item.displayArtist).foregroundStyle(.secondary)
                    if now.heard { Text("Heard through the microphone").jCard().padding(.top, 2) }
                }
                sidePicker(now)
            }
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)

            if playLog.isOverdue(), let next = playLog.nextSide {
                SideCatchUp(next: next)
            }
            if let side = playLog.currentSide {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let elapsed = Int(context.date.timeIntervalSince(now.sideStarted))
                    let playing = side.track(at: elapsed)?.index
                    VStack(alignment: .leading, spacing: 0) {
                        if let total = side.seconds {
                            let left = max(0, total - elapsed)
                            HStack {
                                Text(left == 0 ? "Time to flip" : "\(NowPlayingRow.clock(left)) left on \(side.label.isEmpty ? "this one" : side.label)")
                                    .font(.headline).foregroundStyle(left == 0 ? Theme.accent : .primary)
                                Spacer()
                            }
                            ProgressView(value: Double(min(elapsed, total)), total: Double(total)).tint(Theme.accent)
                                .padding(.vertical, 8)
                        } else {
                            Text("No countdown: Discogs is missing some track lengths.")
                                .font(.footnote).foregroundStyle(.secondary).padding(.bottom, 8)
                        }
                        ForEach(Array(side.tracks.enumerated()), id: \.offset) { i, track in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(track.position).font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
                                Text(track.title).fontWeight(i == playing ? .semibold : .regular)
                                    .foregroundStyle(i == playing ? Theme.accent : .primary)
                                Spacer()
                                if let s = track.seconds { Text(NowPlayingRow.clock(s)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            }
                            .padding(.vertical, 5)
                        }
                    }
                }
            } else if playLog.sides(of: now.releaseId).isEmpty {
                Text("Fetching the tracklist…").foregroundStyle(.secondary)
                    .task { await playLog.loadTracks(now.releaseId, settings: settings) }
            }

            HStack(spacing: 12) {
                Button { playLog.flip() } label: {
                    Label("Flip", systemImage: "arrow.triangle.2.circlepath").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(playLog.sides(of: now.releaseId).count < 2)
                Button(role: .destructive) { playLog.stop() } label: {
                    Label("Finished", systemImage: "stop.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            // Changed her mind, or started the wrong record: finish this one and find the other.
            Button("Something else is on") { playLog.stop(); searching = true }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
        }
        .tint(Theme.accent)
    }

    @ViewBuilder private func sidePicker(_ now: NowPlaying) -> some View {
        let sides = playLog.sides(of: now.releaseId).map(\.name)
        if sides.count > 1 {
            Picker("Side", selection: Binding(get: { now.side }, set: { playLog.flip(to: $0) })) {
                ForEach(sides, id: \.self) { Text($0.hasPrefix("Disc") ? $0 : "Side \($0)").tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    // MARK: Putting a record on

    @ViewBuilder private var putOn: some View {
        Section {
            Button { searching = true } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Theme.accent.opacity(0.15)).frame(width: 48, height: 48)
                        Image(systemName: "magnifyingglass").font(.title2).foregroundStyle(Theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("What's on?").font(.headline)
                        Text("Find it on your shelf and start the log").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)
            if canListen { listenButton }
            switch listener.state {
            case .failed(let message):
                Text(message).font(.footnote).foregroundStyle(.secondary)
                    .onAppear { if SongListener.unavailable { withAnimation { canListen = false } } }
            case .choose(let song, let options):
                VStack(alignment: .leading, spacing: 8) {
                    Text("\"\(song)\" is on more than one of your records. Which is on?").font(.subheadline)
                    ForEach(options, id: \.self) { id in
                        if let item = library.ownedItem(id) {
                            Button {
                                Task { await listener.chose(id, song: song, playLog: playLog, settings: settings) }
                            } label: { recordRow(item, note: CrateStats.format(of: item.formats)) }
                            .buttonStyle(.plain)
                        }
                    }
                }
            default: EmptyView()
            }
        } footer: {
            Text(canListen ? "Listen hears a few seconds and finds the record on your shelf. Nothing is recorded or kept."
                           : "You can also tap Playing it now on any of your records.")
        }

        Section {
            Picker("Lean towards", selection: Bindable(playLog).lean) {
                ForEach(PickLean.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            if let pick {
                VStack(spacing: 12) {
                    Button { openRelease = ReleaseRef(releaseId: pick.item.releaseId) } label: {
                        HStack(spacing: 14) {
                            CoverImage(url: pick.item.largeCover.flatMap(URL.init(string:)), title: pick.item.displayTitle,
                                       size: 96, cornerRadius: 8)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(DisplayName.clean(pick.item.title)).font(.headline).lineLimit(2)
                                Text(pick.item.displayArtist).font(.subheadline).foregroundStyle(.secondary)
                                Text(pick.reason).font(.subheadline).foregroundStyle(Theme.accent)
                                Text([CrateStats.format(of: pick.item.formats), pick.item.year.map(String.init)]
                                        .compactMap { $0 }.joined(separator: " · ")).jCard()
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                    HStack(spacing: 12) {
                        Button {
                            Task { await playLog.start(pick.item.releaseId, settings: settings) }
                        } label: { Label("Put it on", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        Button {
                            skipped.insert(pick.item.releaseId)
                            choose()
                        } label: { Label("Another", systemImage: "shuffle").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.large)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                Button { choose() } label: {
                    Label("Pick me a record", systemImage: "die.face.5").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        } header: {
            Text("Pick me a record")
        } footer: {
            Text("Chosen from your shelf, never the same artist twice in a row or something you played today. Shake your phone for another.")
        }
        .tint(Theme.accent)
        .onShake { choose() }
        .onChange(of: playLog.lean) { _, _ in skipped = []; choose() }
    }

    private var listenButton: some View {
        Button {
            if listener.state == .listening { listener.cancel(); return }
            Task { _ = await listener.identify(library: library, playLog: playLog, settings: settings) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.15)).frame(width: 48, height: 48)
                    Image(systemName: listener.state == .listening ? "waveform" : "ear")
                        .font(.title2).foregroundStyle(Theme.accent)
                        .symbolEffect(.variableColor.iterative, isActive: listener.state == .listening)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(listenTitle).font(.headline)
                    Text(listener.state == .listening ? "Tap to stop" : "Find what's on the turntable")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
        .buttonStyle(.plain)
        .disabled(listener.state == .finding)
    }

    private var listenTitle: String {
        switch listener.state {
        case .listening: "Listening…"
        case .finding: "Finding it on your shelf…"
        default: "Listen"
        }
    }

    private func choose() {
        let last = playLog.recentRelease().flatMap { library.ownedItem($0) }
        withAnimation(.snappy) {
            pick = PlayPicker.pick(from: library.library.items, plays: playLog.plays, after: last, lean: playLog.lean,
                                   exclude: skipped, logStarted: playLog.logStarted)
        }
        if pick == nil, !skipped.isEmpty {
            skipped = []
            pick = PlayPicker.pick(from: library.library.items, plays: playLog.plays, after: last, lean: playLog.lean,
                                   logStarted: playLog.logStarted)
        }
    }

    // MARK: The log

    @ViewBuilder private func log(_ s: ListeningStats) -> some View {
        if playLog.plays.isEmpty {
            Section("Your listening") {
                Label {
                    Text("Put a record on and Crate starts counting: time at the turntable, most played, records still waiting for a spin, and when the stylus wants a clean.")
                        .font(.subheadline).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "chart.bar.xaxis").foregroundStyle(Theme.accent)
                }
                .padding(.vertical, 4)
            }
        } else {
            logDetails(s)
        }
    }

    /// Days since Crate started counting.
    private var logDays: Int {
        Calendar.current.dateComponents([.day], from: playLog.logStarted, to: .now).day ?? 0
    }

    @ViewBuilder private func logDetails(_ s: ListeningStats) -> some View {
        Section("Your listening") {
            HStack(spacing: 0) {
                number(Self.hours(s.minutesThisMonth), "this month")
                number(Self.hours(s.minutesThisYear), "this year")
                number("\(s.spinsThisMonth)", s.spinsThisMonth == 1 ? "spin this month" : "spins this month")
            }
            .padding(.vertical, 4)
            // One bar on day one looks broken: the chart waits for a few days of listening.
            if s.lastThirtyDays.filter({ $0 > 0 }).count >= 3 {
                Chart(Array(s.lastThirtyDays.enumerated()), id: \.offset) { day, minutes in
                    BarMark(x: .value("Day", day), y: .value("Minutes", minutes))
                        .foregroundStyle(Theme.accent.gradient)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 60)
                .accessibilityLabel("Minutes played on each of the last 30 days")
            }
        }

        if !s.mostPlayed.isEmpty {
            Section("Most played") {
                ForEach(s.mostPlayed.prefix(5)) { c in
                    Button { openRelease = ReleaseRef(releaseId: c.item.releaseId) } label: {
                        recordRow(c.item, note: c.plays == 1 ? "Once" : "\(c.plays) times")
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        // "Still waiting · 1,188" on day one is just her whole shelf: wait two weeks.
        if !s.neverPlayed.isEmpty, logDays >= 14 {
            Section {
                ForEach(s.neverPlayed.prefix(5), id: \.releaseId) { item in
                    Button { openRelease = ReleaseRef(releaseId: item.releaseId) } label: {
                        recordRow(item, note: item.added.map { "Added \(String($0.prefix(4)))" } ?? "")
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Still waiting for a spin · \(s.neverPlayed.count)")
            } footer: {
                Text("Records you haven't put on since Crate started counting, longest owned first.")
            }
        }

        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stylus: about \(Self.hours(s.stylusMinutes))").font(.subheadline)
                    Text(playLog.stylusCleaned.map { "since you cleaned it \($0.formatted(.relative(presentation: .named)))" }
                         ?? "of vinyl logged so far").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cleaned it") { playLog.cleanedStylus(); refreshStats() }.buttonStyle(.bordered)
            }
        } footer: {
            Text(s.stylusMinutes >= 15 * 60 ? "Time for a clean: a stylus brush every 10 to 15 hours keeps the sound clear."
                                            : "A quick brush every 10 to 15 hours of play keeps the sound clear.")
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.bold()).foregroundStyle(Theme.accent).minimumScaleFactor(0.7).lineLimit(1)
            Text(label).jCard()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recordRow(_ item: DiscogsItem, note: String) -> some View {
        HStack(spacing: 12) {
            CoverImage(url: item.thumb.flatMap(URL.init(string:)), title: item.displayTitle, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(DisplayName.clean(item.title)).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(item.displayArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(note).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
    }

    static func hours(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) m" : "\(minutes) min"
    }
}

// MARK: Shake

extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake { NotificationCenter.default.post(name: .crateShake, object: nil) }
        super.motionEnded(motion, with: event)
    }
}

extension Notification.Name { static let crateShake = Notification.Name("crateShake") }

extension View {
    func onShake(_ action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: .crateShake)) { _ in action() }
    }
}

/// "What's on?": type a few letters, tap the record, and it's playing. Works offline.
struct ShelfSearch: View {
    @Environment(LibraryStore.self) private var library
    @Environment(PlayLogStore.self) private var playLog
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var hits: [DiscogsItem] {
        library.index.search(query, limit: 60).filter { $0.kind == .collection && ListeningStats.playable($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Type an artist or title.").foregroundStyle(.secondary)
                } else if hits.isEmpty {
                    Text("Nothing on your shelf matches that.").foregroundStyle(.secondary)
                }
                ForEach(hits, id: \.releaseId) { item in
                    Button {
                        Task { await playLog.start(item.releaseId, settings: settings) }
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            CoverImage(url: item.thumb.flatMap(URL.init(string:)), title: item.displayTitle, size: 48)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(DisplayName.clean(item.title)).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(item.displayArtist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Text([CrateStats.format(of: item.formats), item.year.map(String.init)].compactMap { $0 }
                                        .joined(separator: " · ")).jCard()
                            }
                            Spacer()
                            Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .crateBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Artist or title")
            .navigationTitle("What's on?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
