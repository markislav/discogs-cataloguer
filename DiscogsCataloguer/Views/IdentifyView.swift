import SwiftUI
import CatalogCore

struct IdentifyView: View {
    @Bindable var model: IdentifyViewModel
    var onFinished: () -> Void
    @State private var showDetailsForm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                stageView
                CostFooter(helpedBy: model.helpedBy, cost: model.aiCost, error: model.helperError)
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Find it")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.isWorking { Button("Stop") { model.cancel() } }
        }
        .sheet(item: $model.selected) { summary in
            AddToCollectionSheet(model: model, summary: summary)
        }
    }

    @ViewBuilder private var stageView: some View {
        switch model.stage {
        case .working(let message):
            HStack(spacing: 12) {
                ProgressView()
                Text(message).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding()

        case .needDetails:
            DetailsForm(intro: model.noMatchFor.map { "No Discogs match for “\($0)”. Add the title or a catalogue number, or try another spelling." }
                        ?? (model.coverGuess.artist.isEmpty
                        ? "Couldn't find this from the photos. Type what's printed on the sleeve or spine."
                        : "Couldn't find this on Discogs. Check what the phone read, fix anything wrong, and search again."),
                        initial: model.coverGuess) { a, t, c in
                model.submitDetails(artist: a, title: t, catno: c)
            }

        case let .candidates(ranked, confident, question):
            if showDetailsForm {
                DetailsForm(intro: "Add what's printed on the item to search again.") { a, t, c in
                    showDetailsForm = false
                    model.submitDetails(artist: a, title: t, catno: c)
                }
            } else {
                CandidatesView(ranked: ranked, confident: confident, question: question, model: model,
                               onNoneOfThese: { showDetailsForm = true })
            }

        case .added(let summary, let folder):
            VStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 48)).foregroundStyle(Theme.owned)
                Text("In the crate!").font(.title3.bold())
                Text("\(DisplayName.clean(summary.artists)) – \(summary.title)\nFolder: \(folder)")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Link("View on Discogs", destination: summary.webURL)
                Button("Add another", action: onFinished).buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding()

        case .failed(let message):
            VStack(alignment: .leading, spacing: 12) {
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Button("Start over", action: onFinished).buttonStyle(.bordered)
            }
        }
    }
}

// MARK: - Candidates

struct CandidatesView: View {
    let ranked: [Candidate]
    let confident: Bool
    let question: Question?
    let model: IdentifyViewModel
    var onNoneOfThese: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if confident, let top = ranked.first {
                Label("Found it", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(Theme.owned)
                CandidateRow(candidate: top, prominent: true) { Task { await model.select(top) } }
                Button {
                    Task { await model.select(top) }
                } label: {
                    Label(model.isPicking ? "Use this one" : "Add to collection",
                          systemImage: model.isPicking ? "checkmark.circle.fill" : "plus.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if ranked.count > 1 {
                    DisclosureGroup("Other pressings (\(ranked.count - 1))") {
                        list(Array(ranked.dropFirst()))
                    }
                }
            } else {
                Text(ranked.count == 1 ? "This might be it" : "A few pressings match")
                    .font(.headline)
                if let question { QuestionCard(question: question, model: model) }
                Text("Or tap the one that matches your copy").font(.subheadline).foregroundStyle(.secondary)
                list(ranked)
            }
            Button("Not here? Type it in", action: onNoneOfThese).font(.footnote)
        }
    }

    private func list(_ items: [Candidate]) -> some View {
        let diff = items.count > 1 ? Candidate.differences(items, basics: false) : [:]
        return VStack(spacing: 8) {
            ForEach(items) { c in
                CandidateRow(candidate: c, prominent: false, difference: diff[c.id]) { Task { await model.select(c) } }
            }
        }
    }
}

struct CandidateRow: View {
    let candidate: Candidate
    let prominent: Bool
    /// What sets this one apart from the others in the list ("Moody Ver."), shown first.
    var difference: String? = nil
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                CoverImage(url: candidate.thumbURL, title: candidate.displayTitle, size: prominent ? 84 : 52)

                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.displayTitle).font(prominent ? .headline : .subheadline).lineLimit(2)
                    if let difference, !difference.isEmpty {
                        Text(difference).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).lineLimit(2)
                    }
                    Text([candidate.labels.first, candidate.catnos.first].compactMap { $0 }.joined(separator: " – "))
                        .font(.caption)
                    Text([candidate.country, candidate.year].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    Text(candidate.formatLine).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                    let against = candidate.reasons.filter { $0.hasPrefix("Different") }
                    let for_ = candidate.reasons.filter { !$0.hasPrefix("Different") }
                    if !for_.isEmpty {
                        Label(for_.joined(separator: " · "), systemImage: "checkmark")
                            .font(.caption2).foregroundStyle(Theme.owned)
                    }
                    if !against.isEmpty {
                        Label(against.joined(separator: " · "), systemImage: "xmark")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Question

struct QuestionCard: View {
    let question: Question
    let model: IdentifyViewModel
    @State private var runout = ""
    @State private var photos: [CapturedPhoto] = []
    @State private var captureRequest: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Quick question", systemImage: "questionmark.bubble.fill").font(.caption.bold()).foregroundStyle(Theme.accent)
            Text(question.text).font(.headline)
            Text(question.reason).font(.subheadline).foregroundStyle(.secondary)

            switch question.kind {
            case let .choose(attribute, options):
                FlowLayout(spacing: 8) {
                    ForEach(options, id: \.self) { option in
                        Button(option) { model.answer(attribute, option) }.buttonStyle(.bordered)
                    }
                    Button("Not sure") { model.answer(attribute, nil) }.buttonStyle(.borderless)
                }
            case .runout:
                TextField("e.g. SHDW 411 A-3U", text: $runout)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                if !photos.isEmpty { PhotoStrip(photos: $photos) }
                HStack {
                    Button { captureRequest = "Runout close-up" } label: { Label("Photo instead", systemImage: "camera") }
                    Spacer()
                    Button("Can't read it") { model.answerRunout("", photos: []) }.buttonStyle(.borderless)
                    Button("Check") { model.answerRunout(runout, photos: photos) }
                        .buttonStyle(.borderedProminent)
                        .disabled(runout.trimmingCharacters(in: .whitespaces).isEmpty && photos.isEmpty)
                }
            }
        }
        .padding()
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
        .photoSourcePicker(request: $captureRequest) { photos.append($0) }
    }
}

// MARK: - Manual details

struct DetailsForm: View {
    let intro: String
    var initial: (artist: String, title: String, catno: String) = ("", "", "")
    var onSubmit: (String, String, String) -> Void
    @State private var artist = ""
    @State private var title = ""
    @State private var catno = ""
    @State private var prefilled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(intro).font(.subheadline)
            TextField("Artist", text: $artist).textFieldStyle(.roundedBorder)
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            TextField("Catalogue number (spine, back or label)", text: $catno)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
            Button("Search") {
                onSubmit(artist.trimmingCharacters(in: .whitespaces), title.trimmingCharacters(in: .whitespaces),
                         catno.trimmingCharacters(in: .whitespaces))
            }
            .buttonStyle(.borderedProminent)
            .disabled(title.isEmpty && catno.isEmpty && artist.isEmpty)
        }
        .onAppear {
            guard !prefilled else { return }
            prefilled = true
            artist = initial.artist; title = initial.title; catno = initial.catno
        }
    }
}

struct CostFooter: View {
    let helpedBy: [String]
    let cost: Double
    var error: String?

    var body: some View {
        Group {
            if !helpedBy.isEmpty {
                Text("Helped by \(helpedBy.joined(separator: " and ")) · "
                     + (cost > 0 ? String(format: "$%.4f", cost) : "free"))
            } else if let error {
                Text(error)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

// MARK: - Shared pieces

struct ReleaseHeader: View {
    let release: ReleaseSummary

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            AsyncImage(url: release.coverURL ?? release.thumbURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary)
                    .overlay(Image(systemName: "opticaldisc").foregroundStyle(.secondary))
            }
            .frame(width: 110, height: 110)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                Text(release.title).font(.headline)
                Text(DisplayName.clean(release.artists)).font(.subheadline)
                Text([release.country, release.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(release.labels, id: \.self) { Text($0).font(.caption) }
                ForEach(release.formats, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Wrapping layout for answer chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0,
                      height: rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].indices.isEmpty && rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows.removeLast()
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows.append(row)
        }
        return rows
    }
}
