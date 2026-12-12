import SwiftUI
import TanninCore

/// The two lines at the foot of the sidebar: whether Steam Play is on, and what it is running on.
struct SidebarStatus: View {
    @Environment(AppModel.self) private var model
    @Environment(Updates.self) private var updates

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            mark
            VStack(alignment: .leading, spacing: 1) {
                Text(model.steamPlayTitle)
                    .font(.caption.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var mark: some View {
        if model.health == .checking {
            ProgressView().controlSize(.mini)
        } else if model.steamPlayWarning {
            StatusSymbol.warning.image.font(.caption)
        } else {
            Image(systemName: "circle.fill")
                .font(.system(size: 7))
                .foregroundStyle(model.health == .ready ? Color.green : Color.secondary)
                .accessibilityHidden(true)
        }
    }

    private var detail: String {
        guard let status = model.status else { return " " }
        if let problem = model.problem { return problem.detail(unsupported: updates.unsupportedAction) }
        if case let .attention(reason) = model.health { return reason }
        if model.health == .waiting { return status.steamRunning ? "Checking the Steam bridge…" : "Open Steam to finish setup." }
        return status.stackSummary
    }
}
