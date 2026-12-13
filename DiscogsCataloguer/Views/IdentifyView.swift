import SwiftUI
import CatalogCore

struct IdentifyView: View {
    @Bindable var model: IdentifyViewModel
    var onFinished: () -> Void
    @State private var showAddSheet = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ActivityLog(lines: model.log)
                    stageView
                        .id("stage")
                }
                .padding()
            }
            .onChange(of: model.log.count) { withAnimation { proxy.scrollTo("stage", anchor: .bottom) } }
        }
        .navigationTitle("Identifying")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.isWorking {
                Button("Stop") { model.cancel() }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            if case .result(let ident, let summary) = model.stage {
                AddToCollectionSheet(model: model, summary: summary, confidence: ident.confidence.rawValue)
            }
        }
    }

    @ViewBuilder private var stageView: some View {
        switch model.stage {
        case .working:
            HStack(spacing: 12) {
                ProgressView()
                Text("Working…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding()

        case .question(let q):
            QuestionCard(question: q) { text, photos in model.answer(text, photos: photos) }

        case .result(let ident, let summary):
            ResultCard(identification: ident, release: summary, ownedCopies: model.ownedCopies,
                       alternatives: model.alternativeSummaries,
                       onAdd: { showAddSheet = true },
                       onReject: { feedback, photos in model.reject(feedback, photos: photos) },
                       onChoose: { model.choose(alternative: $0) })

        case .added(let summary, let folder):
            VStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 48)).foregroundStyle(.green)
                Text("Added to your Discogs collection").font(.headline)
                Text("\(summary.artists) – \(summary.title)\nFolder: \(folder)")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Link("View on Discogs", destination: summary.webURL)
                Button("Catalogue another item", action: onFinished)
                    .buttonStyle(.borderedProminent)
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

// MARK: - Activity log

struct ActivityLog: View {
    let lines: [IdentifyViewModel.LogLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: icon(line.kind)).foregroundStyle(color(line.kind)).frame(width: 18)
                    Text(line.text)
                        .font(line.kind == .lookup ? .caption.monospaced() : .callout)
                        .foregroundStyle(line.kind == .lookup ? .secondary : .primary)
                }
            }
        }
    }

    private func icon(_ k: IdentifyViewModel.LogLine.Kind) -> String {
        switch k {
        case .note: return "sparkles"
        case .lookup: return "magnifyingglass"
        case .warning: return "exclamationmark.triangle"
        case .user: return "person.fill"
        }
    }

    private func color(_ k: IdentifyViewModel.LogLine.Kind) -> Color {
        switch k {
        case .note: return .purple
        case .lookup: return .secondary
        case .warning: return .orange
        case .user: return .blue
        }
    }
}

// MARK: - Follow-up question

struct QuestionCard: View {
    let question: FollowUpQuestion
    var onSend: (String, [CapturedPhoto]) -> Void

    @State private var text = ""
    @State private var photos: [CapturedPhoto] = []
    @State private var captureRequest: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Question", systemImage: "questionmark.bubble.fill").font(.caption.bold()).foregroundStyle(.blue)
            Text(question.question).font(.headline)
            if !question.reason.isEmpty {
                Text(question.reason).font(.subheadline).foregroundStyle(.secondary)
            }

            if !question.suggestedAnswers.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(question.suggestedAnswers, id: \.self) { answer in
                        Button(answer) { onSend(answer, photos) }
                            .buttonStyle(.bordered)
                    }
                }
            }

            if question.wantsPhoto {
                Button {
                    captureRequest = question.photoHint ?? "Requested photo"
                } label: {
                    Label(question.photoHint ?? "Add a photo", systemImage: "camera")
                }
                .buttonStyle(.borderedProminent)
            }
            if !photos.isEmpty { PhotoStrip(photos: $photos) }

            HStack {
                TextField("Type an answer", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                if !question.wantsPhoto {
                    Button { captureRequest = "Extra photo" } label: { Image(systemName: "camera") }
                        .accessibilityLabel("Attach photo")
                }
                Button {
                    onSend(text.trimmingCharacters(in: .whitespacesAndNewlines), photos)
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2)
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty && photos.isEmpty)
                .accessibilityLabel("Send answer")
            }
            Button("I don't know") { onSend("I don't know / can't tell.", photos) }
                .font(.footnote)
        }
        .padding()
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
        .photoSourcePicker(request: $captureRequest) { photos.append($0) }
    }
}

// MARK: - Result

struct ResultCard: View {
    let identification: Identification
    let release: ReleaseSummary
    let ownedCopies: Int
    let alternatives: [Int: ReleaseSummary]
    var onAdd: () -> Void
    var onReject: (String, [CapturedPhoto]) -> Void
    var onChoose: (Int) -> Void

    @State private var rejecting = false
    @State private var feedback = ""
    @State private var photos: [CapturedPhoto] = []
    @State private var captureRequest: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ReleaseHeader(release: release)
            ConfidenceBadge(confidence: identification.confidence)
            if !identification.summary.isEmpty { Text(identification.summary) }

            if !identification.matchedEvidence.isEmpty {
                BulletList(title: "Matched", items: identification.matchedEvidence, icon: "checkmark", tint: .green)
            }
            if !identification.unresolved.isEmpty {
                BulletList(title: "Not confirmed", items: identification.unresolved, icon: "questionmark", tint: .orange)
            }
            if !release.identifiers.isEmpty {
                DisclosureGroup("Discogs identifiers for this release") {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(release.identifiers, id: \.self) { Text($0).font(.caption.monospaced()) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if ownedCopies > 0 {
                Label("You already have \(ownedCopies) cop\(ownedCopies == 1 ? "y" : "ies") of this release.",
                      systemImage: "exclamationmark.circle")
                    .foregroundStyle(.orange)
            }

            Button(action: onAdd) {
                Label("Add to Discogs", systemImage: "plus.circle.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Link("Open release on Discogs", destination: release.webURL).font(.footnote)

            if !identification.alternatives.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Other candidates").font(.subheadline.bold())
                    ForEach(identification.alternatives) { alt in
                        Button { onChoose(alt.releaseId) } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 2) {
                                    if let s = alternatives[alt.releaseId] {
                                        Text("\(s.labels.first ?? "") · \(s.country ?? "?") · \(s.year.map(String.init) ?? "?")")
                                            .font(.callout)
                                    } else {
                                        Text("Release \(alt.releaseId)").font(.callout)
                                    }
                                    Text(alt.reason).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(alternatives[alt.releaseId] == nil)
                    }
                }
            }

            Divider()
            if rejecting {
                VStack(alignment: .leading, spacing: 8) {
                    Text("What's different?").font(.subheadline.bold())
                    TextField("e.g. my copy says Made in Germany, runout ends -2", text: $feedback, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                    if !photos.isEmpty { PhotoStrip(photos: $photos) }
                    HStack {
                        Button { captureRequest = "Extra photo" } label: { Label("Add photo", systemImage: "camera") }
                        Spacer()
                        Button("Keep looking") { onReject(feedback, photos) }.buttonStyle(.bordered)
                    }
                }
            } else {
                Button("Not this pressing…") { rejecting = true }
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
        .photoSourcePicker(request: $captureRequest) { photos.append($0) }
    }
}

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
                Text(release.artists).font(.subheadline)
                Text([release.country, release.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(release.labels, id: \.self) { Text($0).font(.caption) }
                ForEach(release.formats, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

struct ConfidenceBadge: View {
    let confidence: Identification.Confidence

    var body: some View {
        let (text, color): (String, Color) = switch confidence {
        case .high: ("High confidence", .green)
        case .medium: ("Medium confidence", .orange)
        case .low: ("Low confidence – check before adding", .red)
        }
        Text(text)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }
}

struct BulletList: View {
    let title: String
    let items: [String]
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.bold())
            ForEach(items, id: \.self) { item in
                Label { Text(item).font(.callout) } icon: { Image(systemName: icon).foregroundStyle(tint) }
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
