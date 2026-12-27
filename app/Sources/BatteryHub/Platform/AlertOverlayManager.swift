import AppKit
import SwiftUI

/// Juicy-inspired floating screen-edge alert overlay with subtle colored glow
/// and optional persistent dismiss button.
@MainActor
final class AlertOverlayManager {
    private var panel: NSPanel?

    func show(title: String, subtitle: String, tint: Color, persistent: Bool) {
        dismiss()

        guard let screen = NSScreen.main else { return }
        let width: CGFloat = 340
        let height: CGFloat = 86
        let rect = NSRect(
            x: screen.visibleFrame.maxX - width - 18,
            y: screen.visibleFrame.maxY - height - 18,
            width: width,
            height: height
        )

        let p = NSPanel(
            contentRect: rect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        p.isFloatingPanel = true
        p.level = .statusBar
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let view = AlertOverlayView(title: title, subtitle: subtitle, tint: tint) { [weak self] in
            self?.dismiss()
        }
        p.contentView = NSHostingView(rootView: view)
        p.orderFrontRegardless()
        self.panel = p

        if !persistent {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
                if self?.panel === p {
                    self?.dismiss()
                }
            }
        }
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct AlertOverlayView: View {
    let title: String
    let subtitle: String
    let tint: Color
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(tint.opacity(0.22))
                    .frame(width: 40, height: 40)
                Image(systemName: "bolt.batteryblock.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(tint.opacity(0.65), lineWidth: 1.5)
        )
        .shadow(color: tint.opacity(0.35), radius: 14, y: 4)
    }
}
