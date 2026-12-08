import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// Thin wrapper over the platform haptic engine so feature code can fire
/// feedback without `#if canImport` noise. No-ops on platforms without UIKit.
public enum Haptics {
    public enum Notification: Sendable {
        case success
        case warning
        case error
    }

    @MainActor
    public static func notify(_ type: Notification) {
        #if canImport(UIKit)
        let generator = UINotificationFeedbackGenerator()
        switch type {
        case .success: generator.notificationOccurred(.success)
        case .warning: generator.notificationOccurred(.warning)
        case .error: generator.notificationOccurred(.error)
        }
        #endif
    }

    @MainActor
    public static func impact() {
        #if canImport(UIKit)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    @MainActor
    public static func selection() {
        #if canImport(UIKit)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}
