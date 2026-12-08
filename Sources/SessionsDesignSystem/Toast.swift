import SwiftUI
import Observation

#if canImport(UIKit)
import UIKit
#endif

/// A short report of something that just happened — "Cancelled Spin 45",
/// "Couldn’t remove Visa •••• 4242". Name the object; the toast is the answer
/// to "did that work?".
public struct Toast: Identifiable, Equatable, Sendable {
    public enum Tone: Sendable {
        case neutral
        case positive
        case critical
    }

    public let id: UUID
    public let message: String
    /// A second line — the server's own message on a failure.
    public let detail: String?
    public let tone: Tone

    public init(_ message: String, detail: String? = nil, tone: Tone = .positive) {
        self.id = UUID()
        self.message = message
        self.detail = detail
        self.tone = tone
    }

    /// "Removed Visa •••• 4242" — what a finished action did.
    public static func success(_ message: String) -> Toast { Toast(message, tone: .positive) }

    /// The failure, with the server's own message as `detail` when it gave one.
    public static func critical(_ message: String, detail: String? = nil) -> Toast {
        Toast(message, detail: detail, tone: .critical)
    }
}

/// Holds the toast on screen. One per app, installed at the root with
/// ``SwiftUI/View/sessionsToasts(_:)`` and read anywhere through
/// `@Environment(\.toastCenter)`.
///
/// On iPhone the toast draws in its own pass-through window above every
/// sheet, so a toast fired as a confirmation sheet closes stays on screen
/// instead of leaving with the sheet — the native `scope: 'global'`.
@Observable
public final class ToastCenter: @unchecked Sendable {
    /// The app-wide center, and the environment default.
    public static let shared = ToastCenter()

    public private(set) var current: Toast?
    /// How far below the top safe area the toast sits: clear of an open
    /// sheet's navigation bar (its Done and ⋯), which the toast window would
    /// otherwise draw over. Zero with no sheet up.
    public private(set) var topOffset: CGFloat = 0
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    public init() {}

    /// Shows `toast`, replacing any toast already up, announces it to
    /// VoiceOver and plays the matching haptic.
    @MainActor
    public func show(_ toast: Toast) {
        #if canImport(UIKit)
        topOffset = Self.sheetNavigationBarClearance()
        #endif
        current = toast
        switch toast.tone {
        case .positive: Haptics.notify(.success)
        case .critical: Haptics.notify(.error)
        case .neutral: break
        }
        AccessibilityNotification.Announcement(
            [toast.message, toast.detail].compactMap { $0 }.joined(separator: ". ")
        ).post()
        dismissTask?.cancel()
        let seconds: Double = toast.tone == .critical ? 6 : 4
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, self?.current?.id == toast.id else { return }
            self?.current = nil
        }
    }

    @MainActor
    public func show(_ message: String, detail: String? = nil, tone: Toast.Tone = .positive) {
        show(Toast(message, detail: detail, tone: tone))
    }

    @MainActor
    public func dismiss() {
        dismissTask?.cancel()
        current = nil
    }
}

private struct ToastCenterKey: EnvironmentKey {
    static let defaultValue = ToastCenter.shared
}

public extension EnvironmentValues {
    var toastCenter: ToastCenter {
        get { self[ToastCenterKey.self] }
        set { self[ToastCenterKey.self] = newValue }
    }
}

public extension View {
    /// Reports `toast` through the environment's ``ToastCenter`` whenever it
    /// becomes non-nil, then clears it. For models, which can't read the
    /// environment: they set a `Toast?` and the view binds it here. A view
    /// that can read `@Environment(\.toastCenter)` calls `show` directly.
    func toast(_ toast: Binding<Toast?>) -> some View {
        modifier(ToastBindingModifier(toast: toast))
    }

    /// Installs the toast layer. Apply once, at the app's root view, inside
    /// `.brandTheme(_:)` so toasts take the business's colours.
    func sessionsToasts(_ center: ToastCenter = .shared) -> some View {
        modifier(ToastLayer(center: center, isActive: true))
    }

    /// The toast layer for a view that is one of several that could draw it
    /// (Sessions Kit's elements, several on screen in a business's own app):
    /// toasts reach `center` from all of them, and only the one `isActive`
    /// keeps the window that draws them, so each toast shows once.
    func sessionsToasts(_ center: ToastCenter, isActive: Bool) -> some View {
        modifier(ToastLayer(center: center, isActive: isActive))
    }
}

private struct ToastLayer: ViewModifier {
    @Environment(\.brandTheme) private var brand
    @Environment(\.colorScheme) private var colorScheme
    let center: ToastCenter
    let isActive: Bool

    func body(content: Content) -> some View {
        #if canImport(UIKit)
        content
            .environment(\.toastCenter, center)
            .background {
                if isActive {
                    ToastWindowInstaller(center: center, brand: brand, colorScheme: colorScheme)
                        .frame(width: 0, height: 0)
                        .accessibilityHidden(true)
                }
            }
        #else
        content
            .environment(\.toastCenter, center)
            .overlay(alignment: .top) { ToastHost(center: center) }
        #endif
    }
}

/// The visible stack: the current toast pinned under the top safe area.
struct ToastHost: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let center: ToastCenter

    var body: some View {
        VStack {
            if let toast = center.current {
                ToastView(toast: toast) { center.dismiss() }
                    .id(toast.id)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity)
                    )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.top, SessionsSpacing.sm + center.topOffset)
        .animation(
            SessionsMotion.animation(SessionsMotion.reveal, reduceMotion: reduceMotion),
            value: center.current?.id
        )
    }
}

struct ToastView: View {
    @Environment(\.brandTheme) private var brand
    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: SessionsSpacing.md) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.message)
                    .font(SessionsTypography.rowTitle)
                    .foregroundStyle(.primary)
                if let detail = toast.detail {
                    Text(detail)
                        .font(SessionsTypography.rowSubtitle)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, SessionsSpacing.lg)
        .padding(.vertical, SessionsSpacing.md)
        .frame(maxWidth: 520)
        .background(
            .regularMaterial,
            in: RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: brand.radii.card, style: .continuous)
                .stroke(Color.sessionsSeparator.opacity(0.6), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .gesture(
            DragGesture(minimumDistance: 8).onEnded { value in
                if value.translation.height < -12 { dismiss() }
            }
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityAction(named: Text("toast.dismiss", bundle: .module), dismiss)
    }

    private var icon: String {
        switch toast.tone {
        case .positive: return "checkmark.circle.fill"
        case .critical: return "exclamationmark.circle.fill"
        case .neutral: return "info.circle.fill"
        }
    }

    private var tint: Color {
        switch toast.tone {
        case .positive: return brand.positiveColor
        case .critical: return brand.criticalColor
        case .neutral: return brand.accentColor
        }
    }
}

#if canImport(UIKit)
/// Hangs a pass-through window off the host view's scene, so the toast sits
/// above sheets and full-screen covers without stealing their touches.
private struct ToastWindowInstaller: UIViewRepresentable {
    let center: ToastCenter
    let brand: BrandTheme
    let colorScheme: ColorScheme

    func makeUIView(context: Context) -> InstallerView {
        InstallerView(center: center, brand: brand, colorScheme: colorScheme)
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        view.update(brand: brand, colorScheme: colorScheme)
    }

    final class InstallerView: UIView {
        private let toastCenter: ToastCenter
        private var brand: BrandTheme
        private var colorScheme: ColorScheme
        private var window_: PassthroughWindow?

        init(center: ToastCenter, brand: BrandTheme, colorScheme: ColorScheme) {
            self.toastCenter = center
            self.brand = brand
            self.colorScheme = colorScheme
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window_ == nil, let scene = window?.windowScene else { return }
            let overlay = PassthroughWindow(windowScene: scene)
            overlay.windowLevel = .alert + 1
            overlay.backgroundColor = .clear
            let host = UIHostingController(rootView: rootView)
            host.view.backgroundColor = .clear
            overlay.rootViewController = host
            overlay.isHidden = false
            window_ = overlay
        }

        func update(brand: BrandTheme, colorScheme: ColorScheme) {
            self.brand = brand
            self.colorScheme = colorScheme
            (window_?.rootViewController as? UIHostingController<AnyView>)?.rootView = rootView
        }

        private var rootView: AnyView {
            AnyView(
                ToastHost(center: toastCenter)
                    .environment(\.brandTheme, brand)
                    .environment(\.colorScheme, colorScheme)
            )
        }
    }
}

extension ToastCenter {
    /// The height of a sheet's navigation bar, which the toast clears.
    private static let sheetBarHeight: CGFloat = 56
    /// Room a toast takes under the top safe area, its margin included.
    private static let toastClearance: CGFloat = 88

    /// When a sheet is up whose top edge sits where the toast would draw,
    /// how far to push the toast down so the sheet's toolbar (Done, ⋯) stays
    /// visible and tappable; zero otherwise.
    @MainActor
    static func sheetNavigationBarClearance() -> CGFloat {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .filter { !($0 is PassthroughWindow) }
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first,
              var top = window.rootViewController else { return 0 }
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        guard top !== window.rootViewController, let view = top.view else { return 0 }
        // Only a sheet: a full-screen cover owns the whole screen and its own
        // top safe area already keeps the toast off the status bar.
        guard top.modalPresentationStyle != .fullScreen,
              top.modalPresentationStyle != .overFullScreen else { return 0 }
        let sheetTop = view.convert(view.bounds, to: nil).minY
        let safeTop = window.safeAreaInsets.top
        // A sheet resting lower (a medium detent) leaves the top of the
        // screen to the toast: nothing there to cover.
        guard sheetTop < safeTop + toastClearance else { return 0 }
        return max(0, sheetTop + sheetBarHeight - safeTop)
    }
}

/// A window that only answers touches that land on its own content.
private final class PassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        return hit === rootViewController?.view ? nil : hit
    }
}
#endif

private struct ToastBindingModifier: ViewModifier {
    @Binding var toast: Toast?
    @Environment(\.toastCenter) private var toasts

    func body(content: Content) -> some View {
        content.onChange(of: toast) { _, new in
            guard let new else { return }
            toasts.show(new)
            toast = nil
        }
    }
}
