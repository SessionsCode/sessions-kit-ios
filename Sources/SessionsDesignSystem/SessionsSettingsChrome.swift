import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// The chrome every Sessions app's settings shares, so opening settings,
// closing a sheet and naming the app read the same in Go, Business, Blueprint,
// Kiosk, Polls, Cue and ScoreKeep. The Android twins are in
// `SettingsChrome.kt` (android-core).
//
// - `SessionsSettingsButton`: the gear that opens settings, at the top
//   leading edge of the screen it sits on. A tab that holds settings uses
//   `SessionsSymbol.settings` for its glyph.
// - `SessionsCloseButton`: a sheet's X, at the top leading edge
//   (`.cancellationAction`), for Close, Cancel, Dismiss and Go back. Never a
//   "Cancel" or "Close" in words.
// - `SessionsConfirmButton`: a sheet's checkmark, at the top trailing edge
//   (`.confirmationAction`), for Done, Save, Apply, Add and the like. Never a
//   "Done" or "Save" in words: the verb is its VoiceOver label (`.done` when
//   it only closes or hands a pick back, `.save` when it writes).
// - `SessionsAppAbout`: one row at the foot of its settings: the app's icon,
//   name, "Version 1.0" with its build code ("rally-5930") and "by Sessions".

/// The SF Symbols the shared chrome draws, for a tab or row that needs the
/// same glyph.
public enum SessionsSymbol {
    /// Settings: a gear, never a person (that reads as the account).
    public static let settings = "gearshape"
}

// MARK: - Settings

/// Opens the app's settings: a gear, "Settings" to VoiceOver.
public struct SessionsSettingsButton: View {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Label(L10n.string("chrome.settings"), systemImage: SessionsSymbol.settings)
        }
        .labelStyle(.iconOnly)
    }
}

/// `SessionsSettingsButton` in its toolbar place: the top leading edge, where
/// every app opens settings from.
public struct SessionsSettingsToolbarItem: ToolbarContent {
    private let action: () -> Void

    public init(action: @escaping () -> Void) {
        self.action = action
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: Self.placement) {
            SessionsSettingsButton(action: action)
        }
    }

    static var placement: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }
}

// MARK: - Close

/// A sheet's close X: `ButtonRole.close`, which the system draws as the
/// standard xmark glass button in a toolbar; "Close" to VoiceOver. It stands
/// for Cancel and Go back too: an X, never the word. Without an action it
/// dismisses the sheet it sits in.
public struct SessionsCloseButton: View {
    /// "Close", for a control drawn its own way that does the same.
    public static var label: String { L10n.string("chrome.close") }

    @Environment(\.dismiss) private var dismiss
    private let isEnabled: Bool
    private let action: (() -> Void)?

    public init(isEnabled: Bool = true, action: (() -> Void)? = nil) {
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        Button(role: .close) {
            if let action { action() } else { dismiss() }
        } label: {
            Label(L10n.string("chrome.close"), systemImage: "xmark")
        }
        .labelStyle(.iconOnly)
        .disabled(!isEnabled)
    }
}

/// `SessionsCloseButton` in its toolbar place: the top leading edge
/// (`.cancellationAction`), on every sheet in every app.
public struct SessionsCloseToolbarItem: ToolbarContent {
    private let isEnabled: Bool
    private let action: (() -> Void)?

    public init(isEnabled: Bool = true, action: (() -> Void)? = nil) {
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            SessionsCloseButton(isEnabled: isEnabled, action: action)
        }
    }
}

// MARK: - Confirm

/// What a checkmark means, for VoiceOver: the verb a text button would have
/// said. Save writes something; Done only closes or hands a pick back.
public enum SessionsConfirmLabel: Sendable {
    case done
    case save
    /// Another plain finishing verb ("Apply", "Add", "Update"), already
    /// localized by the caller.
    case custom(String)

    var text: String {
        switch self {
        case .done: L10n.string("chrome.done")
        case .save: L10n.string("chrome.save")
        case .custom(let text): text
        }
    }
}

/// A sheet's or page's checkmark: `ButtonRole.confirm`, which the system draws
/// as the prominent glass checkmark in a toolbar; its verb ("Done", "Save") to
/// VoiceOver. `isLoading` swaps the glyph for a spinner while a save runs and
/// disables the button, as does `isEnabled: false`. Without an action it
/// dismisses the sheet it sits in.
public struct SessionsConfirmButton: View {
    @Environment(\.dismiss) private var dismiss
    private let label: SessionsConfirmLabel
    private let isLoading: Bool
    private let isEnabled: Bool
    private let action: (() -> Void)?

    public init(
        _ label: SessionsConfirmLabel = .done,
        isLoading: Bool = false,
        isEnabled: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.label = label
        self.isLoading = isLoading
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some View {
        if isLoading {
            ProgressView()
                .accessibilityLabel(label.text)
        } else {
            Button(role: .confirm) {
                if let action { action() } else { dismiss() }
            } label: {
                Label(label.text, systemImage: "checkmark")
            }
            .labelStyle(.iconOnly)
            .disabled(!isEnabled)
        }
    }
}

/// `SessionsConfirmButton` in its toolbar place: the top trailing edge
/// (`.confirmationAction`), on every sheet and page in every app.
public struct SessionsConfirmToolbarItem: ToolbarContent {
    private let label: SessionsConfirmLabel
    private let isLoading: Bool
    private let isEnabled: Bool
    private let action: (() -> Void)?

    public init(
        _ label: SessionsConfirmLabel = .done,
        isLoading: Bool = false,
        isEnabled: Bool = true,
        action: (() -> Void)? = nil
    ) {
        self.label = label
        self.isLoading = isLoading
        self.isEnabled = isEnabled
        self.action = action
    }

    public var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            SessionsConfirmButton(label, isLoading: isLoading, isEnabled: isEnabled, action: action)
        }
    }
}

// MARK: - The app and its version

/// The running app as its settings name it: the home-screen name, the
/// marketing version and the build code.
public struct SessionsAppInfo: Sendable, Hashable {
    public var name: String
    public var version: String
    /// The build as a short code a person can say back, e.g. "rally-5930"
    /// (`buildCode(number:commit:modified:)`); nil for a build that wasn't
    /// stamped at build time.
    public var buildCode: String?

    public init(name: String, version: String, buildCode: String?) {
        self.name = name
        self.version = version
        self.buildCode = buildCode
    }

    /// Read from the app's own `Info.plist`.
    public static var current: SessionsAppInfo {
        let info = Bundle.main.infoDictionary ?? [:]
        // `SessionsAppName` is the home-screen name without the `.dev` a
        // development build adds to `CFBundleDisplayName`.
        let name = info["SessionsAppName"] as? String
            ?? info["CFBundleDisplayName"] as? String
            ?? info["CFBundleName"] as? String
            ?? ""
        return SessionsAppInfo(
            name: name,
            version: info["CFBundleShortVersionString"] as? String ?? "1.0",
            buildCode: buildCode(
                number: info["SessionsBuildNumber"] as? Int ?? 0,
                commit: info["SessionsBuildCommit"] as? String ?? "",
                modified: info["SessionsBuildModified"] as? Bool ?? false
            )
        )
    }

    /// "rally-5930": a word picked by the commit the build came from (same
    /// commit, same word) and the commit count, which goes up with every
    /// commit and so puts any two builds in order. A trailing "+" means the
    /// tree had uncommitted changes, so it isn't quite that commit. Not
    /// localized: it's a name. Android's `SessionsAppInfo.buildCode` makes the
    /// same code from the same commit.
    public static func buildCode(number: Int, commit: String, modified: Bool) -> String? {
        guard number > 0 else { return nil }
        let digits = String(format: "%04d", number)
        let marker = modified ? "+" : ""
        guard let seed = UInt32(commit.prefix(8), radix: 16) else { return digits + marker }
        return "\(buildCodeWords[Int(seed % UInt32(buildCodeWords.count))])-\(digits)\(marker)"
    }

    /// Short, from the things people book, all lowercase so the code reads as
    /// one token. Keep in step with Android's `BUILD_CODE_WORDS`.
    static let buildCodeWords = [
        "rally", "serve", "volley", "tempo", "stride", "sprint", "relay", "huddle",
        "kickoff", "drill", "circuit", "plank", "lunge", "squat", "pivot", "spin",
        "swim", "climb", "dribble", "assist", "sweep", "pace", "lap", "flow",
        "warmup", "cooldown", "stretch", "timeout", "overtime", "rebound", "smash", "dash",
    ]

    /// "Version 1.0".
    public var versionText: String {
        L10n.format("chrome.about.version %@", version)
    }
}

/// The foot of every app's settings, in one row: the app's home-screen icon,
/// then its name, "Version 1.0" with the build code in a small monospaced pill
/// (it reads as an identifier, not more of the sentence), and "by" the
/// Sessions lanes and name as one lockup, in the same quiet ink. The icon is
/// `icon` when the app passes one (an app with alternate icons passes the one
/// in use, light and dark as its asset has them), else read from the app's
/// bundle; an app whose icon can't be read draws its mark
/// (`EnvironmentValues.sessionsApp`) in the same squircle. In a `List`, use
/// `SessionsAppAboutSection`.
public struct SessionsAppAbout: View {
    @Environment(\.sessionsApp) private var app
    private let info: SessionsAppInfo
    private let customIcon: Image?

    public init(info: SessionsAppInfo = .current, icon: Image? = nil) {
        self.info = info
        self.customIcon = icon
    }

    private static let iconSize: CGFloat = 52

    public var body: some View {
        HStack(spacing: SessionsSpacing.md) {
            icon
                .frame(width: Self.iconSize, height: Self.iconSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(info.name)
                    .font(SessionsTypography.rowTitleStrong)
                    // `Color.primary`, not `.primary`: the stack's quiet ink
                    // would otherwise become this line's primary.
                    .foregroundStyle(Color.primary)
                HStack(spacing: 6) {
                    Text(info.versionText)
                    if let code = info.buildCode {
                        Text(verbatim: code)
                            .font(.caption.monospaced().weight(.medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07), in: .capsule)
                            .textSelection(.enabled)
                    }
                }
                // "by", then the mark and "Sessions" as one lockup. The lanes
                // draw narrower than their square, so the frame is cropped
                // to the drawing and sits close to the word.
                HStack(spacing: 4) {
                    Text(L10n.string("chrome.about.by"))
                    HStack(spacing: 2) {
                        SessionsLanesMark(size: 14, animated: false)
                            .frame(width: 10)
                            .accessibilityHidden(true)
                        Text(verbatim: "Sessions")
                    }
                }
            }
            .font(.footnote)
            .foregroundStyle(Color.sessionsSubduedText)
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        let shape = RoundedRectangle(cornerRadius: Self.iconSize * 0.2237, style: .continuous)
        if let customIcon {
            // A stronger edge than the bundle icon's: a picked icon can be a
            // pale board on a white card.
            customIcon
                .resizable()
                .scaledToFill()
                .clipShape(shape)
                .overlay { shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5) }
        } else {
            #if canImport(UIKit)
            if let image = Self.homeScreenIcon {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(shape)
                    .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
            } else {
                SessionsMarkField(app: app, size: Self.iconSize, shape: shape, animated: false)
            }
            #else
            SessionsMarkField(app: app, size: Self.iconSize, shape: shape, animated: false)
            #endif
        }
    }

    #if canImport(UIKit)
    /// The home-screen icon as the system flattened it into the bundle
    /// (`CFBundleIcons` → `CFBundlePrimaryIcon`), largest file first.
    @MainActor static var homeScreenIcon: UIImage? {
        guard let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any],
              let primary = icons["CFBundlePrimaryIcon"] as? [String: Any] else { return nil }
        let files = (primary["CFBundleIconFiles"] as? [String]) ?? []
        for name in files.reversed() {
            if let image = UIImage(named: name) { return image }
        }
        if let name = primary["CFBundleIconName"] as? String {
            return UIImage(named: name)
        }
        return nil
    }
    #endif
}

/// `SessionsAppAbout` as the last section of a settings `List`: a row like
/// the others, in its own card.
public struct SessionsAppAboutSection: View {
    private let info: SessionsAppInfo
    private let icon: Image?

    public init(info: SessionsAppInfo = .current, icon: Image? = nil) {
        self.info = info
        self.icon = icon
    }

    public var body: some View {
        Section {
            SessionsAppAbout(info: info, icon: icon)
                .padding(.vertical, SessionsSpacing.xs)
        }
    }
}
