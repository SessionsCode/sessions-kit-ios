#if canImport(UIKit)
import SwiftUI
import UIKit
import SessionsDesignSystem

/// "Scan gift card": the camera in a rounded frame with corner brackets to
/// line the card's QR code up in, the help line under it, and the X to go
/// back to typing. A gift card link or a bare code hands its code back
/// (``GiftCardScan``) and closes the sheet; anything else says "That QR code
/// isn't a gift card." over the bottom of the frame and keeps scanning. With
/// the camera turned off, or none at all (the simulator), an empty state
/// takes the card's place — on its accent wash, sized to its words — with
/// "Type the code instead" back to the field, and the help line goes, as
/// there's nothing to point. Opened by the Scan pill of a gift card's code
/// field.
struct GiftCardScanSheet: View {
    /// The code a scan read, normalized.
    let onCode: (String) -> Void
    /// "Type the code instead": the field takes focus once this is down.
    let onTypeInstead: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.brandTheme) private var brand
    @State private var refused = false
    @State private var lastRefused: String?
    @State private var hideRefusal: Task<Void, Never>?
    @State private var done = false
    @State private var height: CGFloat = 520
    @State private var access: QRCameraAccess = .unknown

    /// The camera can't scan here: the stage holds why instead.
    private var blocked: Bool { access == .denied || access == .unavailable }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: SessionsSpacing.md) {
                camera
                if !blocked {
                    Text(L10n.string("codes.scan.help", table: .codes))
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, SessionsSpacing.xs)
                }
            }
            .padding(.horizontal, SessionsSpacing.lg)
            .padding(.top, SessionsSpacing.xs)
            .padding(.bottom, SessionsSpacing.lg)
            // Its own height, not the sheet's: measured inside the sheet's
            // proposal, the square camera shrinks to fit the detent this
            // height sets, and the two close in on each other until the
            // camera is gone.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .background(brand.surfaceSecondaryBackground)
            .navigationTitle(L10n.string("codes.scan.title", table: .codes))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SessionsCloseToolbarItem() }
        }
        .presentationDetents([.height(height + 64)])
        .presentationDragIndicator(.visible)
        .presentationBackground(brand.surfaceSecondaryBackground)
        .onDisappear { hideRefusal?.cancel() }
    }

    private var camera: some View {
        let frame = RoundedRectangle(cornerRadius: brand.radii.lg, style: .continuous)
        return SquareWhileScanning(square: !blocked) {
            QRScannerStage(
                copy: .init(
                    deniedTitle: L10n.string("codes.scan.denied.title", table: .codes),
                    deniedMessage: L10n.string("codes.scan.denied.message", table: .codes),
                    openSettings: L10n.string("codes.scan.openSettings", table: .codes),
                    unavailableTitle: L10n.string("codes.scan.unavailable.title", table: .codes),
                    unavailableMessage: L10n.string("codes.scan.unavailable", table: .codes),
                    typeInstead: L10n.string("codes.scan.typeInstead", table: .codes)
                ),
                fullBleed: false,
                onCode: read,
                onTypeInstead: {
                    onTypeInstead()
                    dismiss()
                },
                onAccessChange: { access = $0 }
            ) {
                QRViewfinderCorners()
            }
        }
        // The camera is square; the state standing in for it is as tall as
        // its words, on the card's accent wash.
        .background {
            if blocked {
                ZStack {
                    brand.surfacePrimaryBackground
                    brand.accentColor.opacity(0.08)
                }
            } else {
                brand.surfacePrimaryBackground
            }
        }
        .clipShape(frame)
        .overlay(
            frame.strokeBorder(
                blocked ? brand.accentColor.opacity(0.28) : brand.surfacePrimaryBorder.opacity(0.6),
                lineWidth: 1
            )
        )
        .overlay(alignment: .bottom) {
            if refused {
                refusal
                    .padding(SessionsSpacing.md)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sessionsAnimation(value: refused)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
    }

    /// Square while the camera can scan, as tall as its words when it can't.
    /// A layout, not an `if` round `aspectRatio`, so the stage (and the
    /// camera access it holds) keeps its identity across the switch.
    private struct SquareWhileScanning: Layout {
        let square: Bool

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let child = subviews.first else { return .zero }
            guard square else { return child.sizeThatFits(proposal) }
            let width = proposal.width ?? 320
            let side = min(width, proposal.height ?? width)
            return CGSize(width: side, height: side)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }

    /// "That QR code isn't a gift card.", over the camera's dark picture.
    private var refusal: some View {
        Label {
            Text(L10n.string("codes.scan.notAGiftCard", table: .codes))
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Color.sessionsCriticalText)
        }
        .font(SessionsTypography.rowSubtitle.weight(.medium))
        .foregroundStyle(.white)
        .padding(.horizontal, SessionsSpacing.md)
        .padding(.vertical, SessionsSpacing.sm)
        .background(.black.opacity(0.72), in: Capsule())
        .environment(\.colorScheme, .dark)
    }

    /// A code in front of the lens is read many times a second: a gift card
    /// hands its code back once; anything else shows the refusal, held while
    /// it's still being read and gone a moment after, so it never flickers.
    private func read(_ text: String) {
        guard !done else { return }
        if let scan = GiftCardScan.code(from: text) {
            done = true
            hideRefusal?.cancel()
            Haptics.notify(.success)
            onCode(scan.code)
            dismiss()
            return
        }
        if lastRefused != text || !refused {
            lastRefused = text
            Haptics.notify(.error)
            AccessibilityNotification.Announcement(L10n.string("codes.scan.notAGiftCard", table: .codes)).post()
        }
        refused = true
        hideRefusal?.cancel()
        hideRefusal = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            refused = false
        }
    }
}
#endif
