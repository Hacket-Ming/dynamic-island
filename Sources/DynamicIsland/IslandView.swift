import SwiftUI
import AppKit

// The SwiftUI subtree the panel hosts. Switches between four visual states
// driven by IslandState.display. Uses .fixedSize() so NSHostingController
// (with .preferredContentSize sizingOption) sees a real intrinsic size and
// can drive the NSPanel's content size.

struct IslandView: View {
    @ObservedObject var state: IslandState

    private let cornerRadius: CGFloat = 18
    private let horizontalPadding: CGFloat = 14
    private let verticalPadding: CGFloat = 8

    var body: some View {
        Group {
            switch state.display {
            case .idle:
                idleView
            case .working(let source, let message):
                workingView(source: source, message: message)
            case .notification(let n):
                notificationView(n)
            case .prompt(let p):
                promptView(p)
            }
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.black.opacity(0.92))
        )
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.35), radius: 12, x: 0, y: 6)
        .fixedSize()
        .animation(.spring(response: 0.35, dampingFraction: 0.78),
                   value: stateID)
    }

    // A discriminator that changes whenever the display changes, so the
    // implicit animation modifier knows to interpolate.
    private var stateID: String {
        switch state.display {
        case .idle:                          return "idle"
        case .working(let s, let m):         return "working:\(s):\(m ?? "")"
        case .notification(let n):           return "notif:\(n.id)"
        case .prompt(let p):                 return "prompt:\(p.id)"
        }
    }

    // MARK: - Subviews

    private var idleView: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(Color.white.opacity(0.35))
                .frame(width: 6, height: 6)
            Text("idle")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundColor(.white.opacity(0.5))
        }
        .frame(minWidth: 60)
    }

    private func workingView(source: String, message: String?) -> some View {
        HStack(spacing: 8) {
            sourceBadge(source)
            ProgressView()
                .progressViewStyle(.circular)
                .controlSize(.small)
                .tint(.white)
                .scaleEffect(0.65)
                .frame(width: 14, height: 14)
            Text(message ?? "working…")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundColor(.white)
                .lineLimit(1)
                .frame(maxWidth: 280, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func notificationView(_ n: IslandState.Notification) -> some View {
        HStack(alignment: .top, spacing: 10) {
            sourceBadge(n.source)
            VStack(alignment: .leading, spacing: 2) {
                Text(n.title)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(1)
                if let body = n.body, !body.isEmpty {
                    Text(body)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(.white.opacity(0.75))
                        .lineLimit(2)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            .fixedSize(horizontal: true, vertical: true)
        }
    }

    private func promptView(_ p: IslandState.ActivePrompt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                sourceBadge(p.source)
                Text(p.title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: 340, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: true)
            }
            HStack(spacing: 6) {
                ForEach(p.options, id: \.id) { option in
                    Button {
                        state.answer(promptId: p.id, choice: option.id)
                    } label: {
                        Text(option.label)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(Color.white.opacity(0.16))
                            )
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
                Button {
                    state.cancelActivePrompt()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white.opacity(0.55))
                        .padding(5)
                        .background(Circle().fill(Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
        }
    }

    private func sourceBadge(_ source: String) -> some View {
        Text(SourceBadge.initial(for: source))
            .font(.system(size: 9, weight: .heavy, design: .rounded))
            .foregroundColor(.black.opacity(0.85))
            .frame(width: 16, height: 16)
            .background(
                Circle().fill(SourceBadge.color(for: source))
            )
    }
}
