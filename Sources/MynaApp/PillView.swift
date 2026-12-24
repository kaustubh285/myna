import DictationCore
import SwiftUI

/// The floating pill. It draws on a fixed transparent canvas, so SwiftUI can animate the card's
/// size and entrance (a window cannot be resized smoothly), and the card is pure black like the notch.
struct PillView: View {
    static let canvas = CGSize(width: 480, height: 200)

    let presenter: PillPresenter
    let controller: DictationController
    let hotkeyName: () -> String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if presenter.phase != .hidden {
                card
                    .transition(reduceMotion
                        ? .opacity
                        : .scale(scale: 0.78, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(width: Self.canvas.width, height: Self.canvas.height, alignment: .top)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.42, bounce: 0.2), value: presenter.phase)
        .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.12), value: cardWidth)
        .environment(\.colorScheme, .dark)
    }

    private var card: some View {
        content
            .padding(.horizontal, isTick ? 13 : 18)
            .padding(.vertical, 13)
            .frame(width: cardWidth, alignment: .leading)
            .background(Color.black, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.white.opacity(0.13), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
            .padding(.top, 4)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var isTick: Bool { presenter.phase == .delivered }
    private var cornerRadius: CGFloat { isTick ? 26 : 24 } // the tick card is a circle

    // MARK: Size

    private var spokenLength: Int { controller.confirmedText.count + controller.unconfirmedText.count }

    /// Grows with what has been said. nil means "as wide as the content".
    private var cardWidth: CGFloat? {
        switch presenter.phase {
        case .listening(let handsFree):
            let base: CGFloat = spokenLength == 0 ? 208 : spokenLength < 28 ? 280 : spokenLength < 70 ? 360 : 440
            return handsFree ? max(base, 360) : base
        case .transcribing: return spokenLength < 28 ? 280 : spokenLength < 70 ? 360 : 440
        case .copyOnly: return 420
        case .delivered: return 52
        default: return nil
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch presenter.phase {
        case .hidden:
            EmptyView()

        case .preparing(let progress):
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(progress.map { "Downloading speech model \(Int($0 * 100))%" } ?? "Getting ready")
                    .font(.system(size: 14, weight: .medium))
            }

        case .listening(let handsFree):
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 12) {
                    Waveform(level: controller.level)
                    liveText(placeholder: "Listening…")
                }
                if handsFree { handsFreeHint }
            }

        case .transcribing:
            HStack(alignment: .center, spacing: 12) {
                PulsingDots()
                liveText(placeholder: "Transcribing…")
            }

        case .delivered:
            CheckBadge()
                .frame(maxWidth: .infinity)

        case .notice(let text):
            HStack(spacing: 8) {
                Image(systemName: text == "Copied" ? "checkmark.circle.fill" : "ear")
                    .foregroundStyle(text == "Copied" ? Color.green : Color.secondary)
                Text(text).font(.system(size: 14, weight: .medium))
            }

        case .failed(let text):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text(text).font(.system(size: 14, weight: .medium))
            }

        case .copyOnly(let text, let reason):
            VStack(alignment: .leading, spacing: 10) {
                Label(PillPresenter.copyOnlyExplanation(reason), systemImage: "doc.on.clipboard")
                    .font(.caption).foregroundStyle(.secondary)
                Text(PillPresenter.tail(text, limit: 200))
                    .font(.system(size: 15))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 14) {
                    Spacer()
                    Button("Dismiss") { presenter.dismiss() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                    Button { presenter.copyTapped() } label: {
                        Text("Copy")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16).padding(.vertical, 6)
                            .background(.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var handsFreeHint: some View {
        HStack(spacing: 6) {
            Image(systemName: "hand.raised.slash").imageScale(.small)
            Text("Hands-free. Tap \(hotkeyName()) to finish, Esc to cancel.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    /// Confirmed words at full strength, still-changing words dimmed. Shows only the latest lines.
    private func liveText(placeholder: String) -> some View {
        let full = controller.confirmedText + (controller.unconfirmedText.isEmpty ? "" : " " + controller.unconfirmedText)
        let tail = PillPresenter.tail(full)
        // The unconfirmed part is always at the end, so count it from there.
        let unconfirmedLength = min(full.count - controller.confirmedText.count, tail.count)
        let split = tail.index(tail.endIndex, offsetBy: -unconfirmedLength)
        return Group {
            if full.isEmpty {
                Text(placeholder).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text(dimmed(String(tail[..<split]), String(tail[split...])))
            }
        }
        .font(.system(size: 15))
        .lineLimit(3)
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(nil, value: full) // words appear instantly, only the card moves
    }
}

/// Confirmed words as they are, still-changing words dimmed.
private func dimmed(_ confirmed: String, _ unconfirmed: String) -> AttributedString {
    var tail = AttributedString(unconfirmed)
    tail.foregroundColor = Color.white.opacity(0.42)
    var head = AttributedString(confirmed)
    head.foregroundColor = Color.white.opacity(0.96)
    return head + tail
}

// MARK: Pieces

/// A scrolling waveform of the last second or so of input level.
struct Waveform: View {
    let level: Float
    private static let barCount = 12

    @State private var samples: [CGFloat]
    private let timer = Timer.publish(every: 0.06, on: .main, in: .common).autoconnect()

    init(level: Float) {
        self.level = level
        // Start with a shape that matches the current level, so it never begins as a flat line.
        _samples = State(initialValue: (0..<Self.barCount).map { i in
            CGFloat(level) * (0.45 + 0.55 * abs(sin(Double(i) * 0.9)))
        })
    }

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(samples.indices, id: \.self) { i in
                Capsule()
                    .fill(.white.opacity(0.35 + 0.6 * Double(i) / Double(samples.count - 1)))
                    .frame(width: 2.5, height: 3 + 19 * min(samples[i], 1))
            }
        }
        .frame(height: 22)
        .onReceive(timer) { _ in
            let next = CGFloat(min(max(level, 0), 1))
            samples.removeFirst()
            samples.append(next)
        }
        .animation(.easeOut(duration: 0.06), value: samples)
        .accessibilityLabel("Microphone level")
    }
}

/// Three dots that breathe in turn, for "working on it".
struct PulsingDots: View {
    @State private var phase = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(.white.opacity(phase ? 0.95 : 0.3))
                    .frame(width: 5, height: 5)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.15), value: phase)
            }
        }
        .frame(height: 22)
        .onAppear { phase = true }
        .accessibilityLabel("Transcribing")
    }
}

/// The green tick that pops in when text has landed.
struct CheckBadge: View {
    @State private var shown = false

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(.black)
            .frame(width: 26, height: 26)
            .background(Color.green, in: Circle())
            .scaleEffect(shown ? 1 : 0.4)
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.35, bounce: 0.5)) { shown = true } }
            .accessibilityLabel("Done")
    }
}
