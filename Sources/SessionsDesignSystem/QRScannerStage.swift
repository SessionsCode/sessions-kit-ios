#if canImport(UIKit) && !os(watchOS)
import AVFoundation
import SwiftUI
import UIKit

/// Whether this device can use its camera for a scanner, and whether the
/// person let it: asked once (the system's own prompt), then remembered.
public enum QRCameraAccess: Sendable, Equatable {
    /// Not yet known: the prompt may be up.
    case unknown
    case granted
    /// Turned off for this app, or restricted: Settings turns it back on.
    case denied
    /// No camera at all (the simulator, a Mac running the iPhone app).
    case unavailable

    /// Whether this app may touch the camera at all: without a camera usage
    /// description in its Info.plist, asking crashes it. A host app that
    /// links the shared screens without one (a business's own app through
    /// Sessions Kit) offers no scanner.
    public static var isDeclared: Bool {
        Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil
    }

    /// Resolves access, asking the person the first time.
    @MainActor
    public static func resolve() async -> QRCameraAccess {
        guard isDeclared, AVCaptureDevice.default(for: .video) != nil else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .granted
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        default:
            return .denied
        }
    }
}

/// A QR scanner's camera with the states for when there is none: it asks for
/// access as it appears, shows the live camera with `viewfinder` over it once
/// allowed, and in its place an empty state saying why there's no camera —
/// with Open Settings when the person turned it off, and the host's way back
/// to typing when it gives one. What a code does is the host's.
/// Sessions Business's door scanner and the buyer apps' gift card scanner
/// both draw it; the copy is the host's, from its own string table.
public struct QRScannerStage<Viewfinder: View>: View {
    /// The words for the states without a camera.
    public struct Copy: Sendable {
        public var deniedTitle: String
        public var deniedMessage: String
        public var openSettings: String
        /// Nil leaves the unavailable state to its icon and message.
        public var unavailableTitle: String?
        public var unavailableMessage: String
        /// The way back to typing, under either state ("Type the code
        /// instead"); nil for none. Shown only with an `onTypeInstead`.
        public var typeInstead: String?

        public init(
            deniedTitle: String,
            deniedMessage: String,
            openSettings: String,
            unavailableTitle: String? = nil,
            unavailableMessage: String,
            typeInstead: String? = nil
        ) {
            self.deniedTitle = deniedTitle
            self.deniedMessage = deniedMessage
            self.openSettings = openSettings
            self.unavailableTitle = unavailableTitle
            self.unavailableMessage = unavailableMessage
            self.typeInstead = typeInstead
        }
    }

    private let copy: Copy
    private let helper: String?
    private let fullBleed: Bool
    private let onCode: @MainActor (String) -> Void
    private let onTypeInstead: (@MainActor () -> Void)?
    private let onAccessChange: (@MainActor (QRCameraAccess) -> Void)?
    private let viewfinder: Viewfinder

    @Environment(\.openURL) private var openURL
    @Environment(\.brandTheme) private var brand
    @State private var access: QRCameraAccess = .unknown

    /// - Parameters:
    ///   - helper: a line over the top of the live camera; nil for none
    ///     (a host that says it elsewhere).
    ///   - fullBleed: the camera runs under the safe areas, for a scanner
    ///     that fills its screen; false keeps it in its frame, where the
    ///     states without a camera are a small empty state sized to their
    ///     words, for the host to frame.
    ///   - onTypeInstead: what `copy.typeInstead` does; nil hides it.
    ///   - onAccessChange: told whether the camera is live, so a host can
    ///     drop words that only make sense beside it.
    public init(
        copy: Copy,
        helper: String? = nil,
        fullBleed: Bool = true,
        onCode: @escaping @MainActor (String) -> Void,
        onTypeInstead: (@MainActor () -> Void)? = nil,
        onAccessChange: (@MainActor (QRCameraAccess) -> Void)? = nil,
        @ViewBuilder viewfinder: () -> Viewfinder
    ) {
        self.copy = copy
        self.helper = helper
        self.fullBleed = fullBleed
        self.onCode = onCode
        self.onTypeInstead = onTypeInstead
        self.onAccessChange = onAccessChange
        self.viewfinder = viewfinder()
    }

    public var body: some View {
        ZStack {
            switch access {
            case .unknown:
                Color.black
                    .ignoresSafeArea(edges: fullBleed ? .all : [])
            case .granted:
                QRCameraView(onCode: onCode)
                    .ignoresSafeArea(edges: fullBleed ? .all : [])
                    .transition(.opacity)
                viewfinder
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            case .denied where !fullBleed:
                framedBlocked(title: copy.deniedTitle, message: copy.deniedMessage, settings: true)
            case .unavailable where !fullBleed:
                framedBlocked(
                    title: copy.unavailableTitle ?? copy.unavailableMessage,
                    message: copy.unavailableTitle == nil ? nil : copy.unavailableMessage,
                    settings: false
                )
            case .denied:
                SessionsEmptyState(copy.deniedTitle, message: copy.deniedMessage, systemImage: "camera.fill") {
                    VStack(spacing: SessionsSpacing.sm) {
                        openSettingsButton
                        typeInsteadButton
                    }
                    .padding(.top, SessionsSpacing.sm)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            case .unavailable:
                // Without a title of its own, the message heads the state.
                SessionsEmptyState(
                    copy.unavailableTitle ?? copy.unavailableMessage,
                    message: copy.unavailableTitle == nil ? nil : copy.unavailableMessage,
                    systemImage: "camera.badge.ellipsis"
                ) {
                    typeInsteadButton
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
            }
        }
        .overlay(alignment: .top) {
            if access == .granted, let helper {
                Text(helper)
                    .font(SessionsTypography.rowSubtitle)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(SessionsSpacing.md)
                    .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous))
                    .padding(.horizontal, SessionsSpacing.xl)
                    .padding(.top, SessionsSpacing.md)
            }
        }
        .sessionsAnimation(value: access)
        .task { access = await QRCameraAccess.resolve() }
        .onChange(of: access, initial: true) { _, now in onAccessChange?(now) }
    }

    private var openSettingsButton: some View {
        Button(copy.openSettings) {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        .buttonStyle(.sessions(.primary, fullWidth: false))
    }

    @ViewBuilder
    private var typeInsteadButton: some View {
        if let label = copy.typeInstead, let onTypeInstead {
            Button(label) { onTypeInstead() }
                .buttonStyle(.sessions(.secondary, fullWidth: false))
        }
    }

    /// No camera inside a frame (the gift card scanner): the camera glyph
    /// in an accent circle, a title, one subdued line and the way on, sized
    /// to its words rather than the square the camera would fill.
    private func framedBlocked(title: String, message: String?, settings: Bool) -> some View {
        VStack(spacing: SessionsSpacing.md) {
            Image(systemName: "camera.fill")
                .font(SessionsTypography.rowTitle)
                .foregroundStyle(brand.accentTextColor)
                .frame(width: 44, height: 44)
                .background(brand.accentColor.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            VStack(spacing: SessionsSpacing.xs) {
                Text(title)
                    .font(SessionsTypography.rowTitleStrong)
                    .foregroundStyle(brand.surfacePrimaryText)
                if let message {
                    Text(message)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(Color.sessionsSubduedText)
                }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300)
            .accessibilityElement(children: .combine)
            VStack(spacing: SessionsSpacing.sm) {
                if settings { openSettingsButton }
                typeInsteadButton
            }
            .padding(.top, SessionsSpacing.xs)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.xl)
        .frame(maxWidth: .infinity)
        .transition(.opacity)
    }
}

extension QRScannerStage where Viewfinder == QRViewfinderSquare {
    /// The stage with the plain square a code is lined up in.
    public init(
        copy: Copy,
        helper: String? = nil,
        fullBleed: Bool = true,
        onCode: @escaping @MainActor (String) -> Void,
        onTypeInstead: (@MainActor () -> Void)? = nil,
        onAccessChange: (@MainActor (QRCameraAccess) -> Void)? = nil
    ) {
        self.init(
            copy: copy,
            helper: helper,
            fullBleed: fullBleed,
            onCode: onCode,
            onTypeInstead: onTypeInstead,
            onAccessChange: onAccessChange
        ) {
            QRViewfinderSquare()
        }
    }
}

/// The square a staffer lines a code up in.
public struct QRViewfinderSquare: View {
    @Environment(\.brandTheme) private var brand

    public init() {}

    public var body: some View {
        RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
            .strokeBorder(.white.opacity(0.85), lineWidth: 3)
            .frame(width: 240, height: 240)
    }
}

/// Four rounded corner brackets round the middle of the camera, where a code
/// is read best: the viewfinder of a scanner inside a smaller frame.
public struct QRViewfinderCorners: View {
    private let inset: CGFloat

    public init(inset: CGFloat = 0.18) {
        self.inset = inset
    }

    public var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height) * (1 - inset * 2)
            CornerBrackets(length: side * 0.2, radius: 14)
                .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.25), radius: 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct CornerBrackets: Shape {
        let length: CGFloat
        let radius: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let r = min(radius, length)
            // Each corner: along one edge, round the corner, along the other.
            let corners: [(CGPoint, CGFloat, CGFloat)] = [
                (CGPoint(x: rect.minX, y: rect.minY), 1, 1),
                (CGPoint(x: rect.maxX, y: rect.minY), -1, 1),
                (CGPoint(x: rect.maxX, y: rect.maxY), -1, -1),
                (CGPoint(x: rect.minX, y: rect.maxY), 1, -1),
            ]
            for (corner, dx, dy) in corners {
                path.move(to: CGPoint(x: corner.x, y: corner.y + dy * length))
                path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy * r))
                path.addQuadCurve(
                    to: CGPoint(x: corner.x + dx * r, y: corner.y),
                    control: corner
                )
                path.addLine(to: CGPoint(x: corner.x + dx * length, y: corner.y))
            }
            return path
        }
    }
}
#endif
