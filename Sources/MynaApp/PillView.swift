import DictationCore
import SwiftUI

/// The floating pill's content. Dark, compact, readable on any background.
struct PillView: View {
    let presenter: PillPresenter
    let controller: DictationController
    let hotkeyName: () -> String

    var body: some View {
        content
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(width: wide ? 380 : nil, alignment: .leading)
            .background(.black.opacity(0.88), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.10)))
            .environment(\.colorScheme, .dark)
            .padding(6) // room for the window shadow
            .fixedSize(horizontal: false, vertical: true)
    }

    private var wide: Bool {
        switch presenter.phase {
        case .listening, .transcribing, .copyOnly: true
        default: false
        }
    }

    @ViewBuilder private var content: some View {
        switch presenter.phase {
        case .hidden:
            EmptyView()

        case .preparing(let progress):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(progress.map { "Downloading speech model \(Int($0 * 100))%" } ?? "Getting ready")
            }

        case .listening(let handsFree):
            let empty = controller.confirmedText.isEmpty && controller.unconfirmedText.isEmpty
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    LevelMeter(level: controller.level)
                    if empty { Text("Listening…").foregroundStyle(.secondary) }
                    if handsFree {
                        Text("Hands-free. Tap \(hotkeyName()) to finish, Esc to cancel.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !empty { liveText(placeholder: "") }
            }

        case .transcribing:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Transcribing…").font(.caption).foregroundStyle(.secondary)
                }
                liveText(placeholder: "")
            }

        case .delivered:
            Image(systemName: "checkmark.circle.fill")
                .font(.title3)
                .foregroundStyle(.green)
                .accessibilityLabel("Done")

        case .notice(let text):
            Label(text, systemImage: text == "Copied" ? "checkmark.circle.fill" : "ear.trianglebadge.exclamationmark")

        case .failed(let text):
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)

        case .copyOnly(let text, let reason):
            VStack(alignment: .leading, spacing: 8) {
                Text(PillPresenter.copyOnlyExplanation(reason))
                    .font(.caption).foregroundStyle(.secondary)
                Text(PillPresenter.tail(text, limit: 200))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Spacer()
                    Button("Dismiss") { presenter.dismiss() }.buttonStyle(.plain).foregroundStyle(.secondary)
                    Button("Copy") { presenter.copyTapped() }.buttonStyle(.borderedProminent)
                }
            }
        }
    }

    /// Confirmed words in full strength, still-changing words dimmed.
    private func liveText(placeholder: String) -> some View {
        let full = controller.confirmedText + (controller.unconfirmedText.isEmpty ? "" : " " + controller.unconfirmedText)
        let tail = PillPresenter.tail(full)
        // The unconfirmed part is always at the end, so count it from there.
        let unconfirmedLength = min(full.count - controller.confirmedText.count, tail.count)
        let split = tail.index(tail.endIndex, offsetBy: -unconfirmedLength)
        return Group {
            if full.isEmpty {
                Text(placeholder).foregroundStyle(.secondary)
            } else {
                Text(dimmed(String(tail[..<split]), String(tail[split...])))
            }
        }
        .lineLimit(3)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Confirmed words as they are, still-changing words dimmed.
private func dimmed(_ confirmed: String, _ unconfirmed: String) -> AttributedString {
    var tail = AttributedString(unconfirmed)
    tail.foregroundColor = Color.secondary
    return AttributedString(confirmed) + tail
}

struct LevelMeter: View {
    let level: Float
    private let weights: [CGFloat] = [0.5, 0.8, 1.0, 0.8, 0.5]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(weights.indices, id: \.self) { i in
                Capsule()
                    .fill(.white.opacity(0.9))
                    .frame(width: 3, height: 4 + 14 * CGFloat(level) * weights[i])
            }
        }
        .frame(height: 18)
        .animation(.easeOut(duration: 0.08), value: level)
        .accessibilityLabel("Microphone level")
    }
}
