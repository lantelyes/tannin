import SwiftUI
import TanninCore
import UniformTypeIdentifiers

/// Adding D3DMetal, the one renderer that is not downloaded by Tannin: where to get Apple's toolkit, then
/// the disk image. The sheet stays up while Tannin checks it, closes once D3DMetal is added, and says in
/// place what went wrong when it was not. Replacing a version uses the same sheet.
struct AddD3DMetalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var isChoosing = false
    @State private var pickerTicket: UUID?
    @State private var isDropTarget = false

    static let applePage = URL(string: "https://developer.apple.com/download/all/?q=game%20porting%20toolkit")!

    private var canChoose: Bool { checking == nil && model.canChooseD3DMetal }
    private var present: String? { model.status?.d3dMetalVersion }
    private var checking: String? {
        if case let .checking(name) = model.d3dMetalAdd { return name }
        return nil
    }
    private var problem: String? {
        if case let .failed(reason) = model.d3dMetalAdd { return reason }
        return nil
    }

    var body: some View {
        // Retain the ticket from this presentation, including in a delayed drop callback.
        let ticket = model.rendererSelection.ticket
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ComponentTile(kind: .renderer, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(present == nil ? "Add D3DMetal" : "Replace D3DMetal")
                        .font(.headline)
                    Text(present.map { "D3DMetal \($0) is installed. Choose another Game Porting Toolkit disk image to replace it." }
                        ?? "D3DMetal is part of Apple’s Game Porting Toolkit, a free download with an Apple Account.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: 0) {
                step(1, "Download the toolkit", "Get the latest disk image from Apple.") {
                    Button("Open Apple’s Page", systemImage: "arrow.up.right") { openURL(Self.applePage) }
                        .labelStyle(.titleAndIcon)
                }
                Divider().padding(.leading, 42)
                if let checking {
                    step(2, model.rendererReview == nil ? "Verifying Apple’s signature…" : "Installing D3DMetal…", checking, isFileName: true) {
                        ProgressView().controlSize(.small)
                    }
                } else if let review = model.rendererReview {
                    step(2, "Apple signature verified", review.source.lastPathComponent, isFileName: true) {
                        Button("Choose Another…") { choose() }
                            .disabled(!canChoose)
                    }
                } else {
                    step(2, "Choose the disk image", "Or drag it into this window.") {
                        Button(problem == nil ? "Choose Disk Image…" : "Choose Another…") { choose() }
                            .disabled(!canChoose)
                            .buttonStyle(.borderedProminent)
                            .tint(Color.duskControl)
                            .keyboardShortcut(.defaultAction)
                    }
                }
            }
            .background(.quaternary.opacity(isDropTarget && canChoose ? 1 : 0.5), in: .rect(cornerRadius: 10))

            if let problem, model.hasRendererEngine {
                NoticeRow(symbol: .warning, text: problem, standalone: true)
            }

            if !model.hasRendererEngine {
                Text("D3DMetal requires Wine. Finish setting up Wine first.")
            } else if model.waitingForGames {
                Text(model.gameWaitDescription + ".")
            } else if let review = model.rendererReview {
                let destinations = ListFormatter.localizedString(byJoining: review.engines.map(\.title))
                Text(review.installed.map { "Replace D3DMetal \($0) with \(review.proposed) in \(destinations)." }
                     ?? "Add D3DMetal \(review.proposed) to \(destinations).")
                    .fixedSize(horizontal: false, vertical: true)
            } else if problem == nil {
                Text("You’ll review the changes before installing.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    pickerTicket = nil
                    if model.waitingForGames { model.waitCancelled = true }
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(checking != nil)
                if let review = model.rendererReview {
                    Button(review.installed == nil ? "Add D3DMetal" : "Replace D3DMetal",
                           role: review.installed == nil ? nil : .destructive) {
                        Task { await model.installD3DMetal(review) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.duskControl)
                    .disabled(!canChoose || isChoosing)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .interactiveDismissDisabled(checking != nil || model.waitingForGames)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.diskImage, .folder]) { result in
            guard pickerTicket == ticket else { return }
            defer { pickerTicket = nil }
            guard canChoose, case let .success(url) = result else { return }
            _ = model.checkD3DMetal(from: url, ticket: ticket)
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard canChoose, !isChoosing, urls.count == 1, let url = urls.first else { return false }
            return model.checkD3DMetal(from: url, ticket: ticket)
        } isTargeted: { isDropTarget = $0 && canChoose && !isChoosing }
        .onChange(of: canChoose) { _, allowed in
            if !allowed {
                isDropTarget = false
                pickerTicket = nil
            }
        }
    }

    private func choose() {
        guard canChoose, !isChoosing else { return }
        pickerTicket = model.rendererSelection.ticket
        isChoosing = true
    }

    private func step<Trailing: View>(_ number: Int, _ title: String, _ detail: String, isFileName: Bool = false,
                                      @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Text(number, format: .number)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .frame(width: 20, height: 20)
                .background(.quaternary, in: .circle)
                .accessibilityLabel("Step \(number)")
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    // A long file name is cut in the middle; a sentence wraps.
                    .lineLimit(isFileName ? 1 : nil)
                    .truncationMode(.middle)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            trailing()
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
