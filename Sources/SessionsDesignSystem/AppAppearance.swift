import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Whether an app paints light, dark, or follows the device — the native twin
/// of the web admin's appearance setting.
///
/// A per-device choice kept in `UserDefaults` under ``storageKey``, so every
/// app reads it the same way and it survives sign-out. A brand-themed subtree
/// (`.brandTheme(_:)`) still wears its brand's own scheme, as on web: the
/// preference only decides the app's own chrome.
public enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    /// Follows the device. The default, so nothing changes until someone chooses.
    case automatic
    case light
    case dark

    /// The `UserDefaults` key every app stores the choice under.
    public static let storageKey = "sessions.appearance"

    public var id: String { rawValue }

    /// The stored choice, falling back to the registered default (see
    /// ``registerDefault(_:)``), then ``automatic``.
    public static func stored(in defaults: UserDefaults = .standard) -> AppAppearance {
        defaults.string(forKey: storageKey).flatMap(AppAppearance.init(rawValue:)) ?? .automatic
    }

    /// Sets what this app paints in until the person chooses: the staff apps
    /// default to ``dark`` like the web admin, every other app to
    /// ``automatic``. Call it once at launch, before any scene. It only fills
    /// the `UserDefaults` registration domain, so a choice the person made
    /// still wins.
    public static func registerDefault(_ appearance: AppAppearance, in defaults: UserDefaults = .standard) {
        defaults.register(defaults: [storageKey: appearance.rawValue])
    }

    /// The scheme this choice forces, or `nil` to follow the device.
    public var colorScheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    /// The localized name shown in the picker.
    public var label: Text {
        switch self {
        case .automatic: Text("appearance.automatic", bundle: .module)
        case .light: Text("appearance.light", bundle: .module)
        case .dark: Text("appearance.dark", bundle: .module)
        }
    }

    /// The note under the picker, for a screen that lays out its own section.
    public static var footer: Text { Text("appearance.footer", bundle: .module) }

    #if canImport(UIKit) && !os(watchOS)
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .automatic: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }
    #endif

    /// Paints every window of the app in this appearance. Window-level rather
    /// than `.preferredColorScheme`, because SwiftUI never reverts a forced
    /// scheme to the device's when it goes back to `nil`, and a window override
    /// also reaches sheets, alerts and UIKit screens.
    @MainActor
    public func apply() {
        #if canImport(UIKit) && !os(watchOS)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                // A branded page on screen keeps its brand's scheme; the
                // window comes back to this choice when it leaves.
                window.overrideUserInterfaceStyle = BrandWindowScheme.style(for: window) ?? interfaceStyle
            }
        }
        #elseif canImport(AppKit)
        switch self {
        case .automatic: NSApplication.shared.appearance = nil
        case .light: NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark: NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
        #endif
    }
}

private struct AppAppearanceModifier: ViewModifier {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .automatic

    func body(content: Content) -> some View {
        content
            .onAppear { appearance.apply() }
            .onChange(of: appearance) { _, next in next.apply() }
    }
}

public extension View {
    /// Applies the person's ``AppAppearance`` to the app's windows and keeps it
    /// applied as it changes. Put it once on each scene's root view.
    func appAppearance() -> some View {
        modifier(AppAppearanceModifier())
    }
}

/// The Automatic / Light / Dark picker on its own, labelled "Appearance", for
/// a screen that lays it out itself, like the kiosk's staff menu. Segmented;
/// it writes the same key ``View/appAppearance()`` reads. A settings list
/// wants ``AppAppearanceSection`` instead.
public struct AppAppearancePicker: View {
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .automatic

    public init() {}

    public var body: some View {
        Picker(selection: $appearance) {
            ForEach(AppAppearance.allCases) { option in
                option.label.tag(option)
            }
        } label: {
            Text("appearance.heading", bundle: .module)
        }
        .pickerStyle(.segmented)
    }
}

/// The settings section that chooses an ``AppAppearance``: one "Appearance"
/// row whose value is a menu at its trailing end — a settings row like any
/// other, so it fits a narrow sheet and a long translation — and a note on
/// what it covers. Drop it into a `Form` or `List`.
public struct AppAppearanceSection: View {
    private let mentionsBrandedPages: Bool
    @AppStorage(AppAppearance.storageKey) private var appearance: AppAppearance = .automatic

    /// - Parameter mentionsBrandedPages: The app shows businesses' own pages, which
    ///   keep their brand's scheme, so the note says so.
    public init(mentionsBrandedPages: Bool = false) {
        self.mentionsBrandedPages = mentionsBrandedPages
    }

    public var body: some View {
        Section {
            Picker(selection: $appearance) {
                ForEach(AppAppearance.allCases) { option in
                    option.label.tag(option)
                }
            } label: {
                Label {
                    Text("appearance.heading", bundle: .module)
                } icon: {
                    Image(systemName: "circle.lefthalf.filled")
                }
            }
            .pickerStyle(.menu)
        } footer: {
            if mentionsBrandedPages {
                Text("appearance.footerBranded", bundle: .module)
            } else {
                AppAppearance.footer
            }
        }
    }
}
