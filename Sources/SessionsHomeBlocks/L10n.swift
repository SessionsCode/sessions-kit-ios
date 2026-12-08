import Foundation
import SessionsVerticals

/// Default titles and labels for the newer home blocks, from this module's own
/// `HomeBlocks.xcstrings` (en + fr) — copied from the web's
/// `pages.businessPublic.homeBlocks` keys. The original blocks' titles still
/// come from the host through `HomeBlockStrings`.
///
/// The same accessor shape every swift-core module uses (see AGENTS.md →
/// Localization): `L10n.string(_:table:)` over the module's own tables.
enum L10n {
    /// The module's string tables, one per `Resources/<Name>.xcstrings`.
    enum Table: String {
        case homeBlocks = "HomeBlocks"
    }

    static func string(_ key: String.LocalizationValue, table: Table = .homeBlocks) -> String {
        String(localized: key, table: table.rawValue, bundle: .module)
    }

    /// "{{count}} spots left".
    static func spotsLeft(_ count: Int) -> String {
        String(localized: "league.spotsLeft \(count)", table: "HomeBlocks", bundle: .module)
    }

    /// "3 locations" — the place switcher's "All locations" detail.
    static func locationCount(_ count: Int) -> String {
        String(localized: "locationSwitcher.allDetail \(count)", table: "HomeBlocks", bundle: .module)
    }

    /// "More from Harbour Yoga" — a brand's other businesses in the switcher.
    static func moreFrom(_ organizationName: String) -> String {
        String(localized: "locationSwitcher.moreFrom \(organizationName)", table: "HomeBlocks", bundle: .module)
    }

    /// "All Harbour Yoga locations" — the brand's page, atop the switcher.
    static func allOrganization(_ organizationName: String) -> String {
        String(localized: "locationSwitcher.allOrganization \(organizationName)", table: "HomeBlocks", bundle: .module)
    }

    /// "5 Harbour Yoga locations" — the switcher's trigger on a brand's business.
    static func organizationCount(_ count: Int, _ organizationName: String) -> String {
        String(
            localized: "locationSwitcher.organizationCount \(count) \(organizationName)",
            table: "HomeBlocks",
            bundle: .module
        )
    }

    /// "{{count}} participants".
    static func participants(_ count: Int) -> String {
        String(localized: "challenge.participants \(count)", table: "HomeBlocks", bundle: .module)
    }

    /// "Sep 8 — Nov 24".
    static func dateRange(_ start: String, _ end: String) -> String {
        String(localized: "challenge.dateRange \(start) \(end)", table: "HomeBlocks", bundle: .module)
    }

    /// "42 of 60 riders" — the goal block's count, numbers already formatted.
    static func goalProgress(_ current: String, _ target: String, _ unit: String) -> String {
        String(localized: "goal.progress \(current) \(target) \(unit)", table: "HomeBlocks", bundle: .module)
    }

    /// "Follow @{{username}}".
    static func follow(_ username: String) -> String {
        String(localized: "instagram.follow \(username)", table: "HomeBlocks", bundle: .module)
    }

    /// The membership cadence suffix: "/month", "/2 weeks".
    static func cadence(_ cycle: HomeBillingCycle) -> String {
        String(localized: "pricing.cadence \(period(cycle))", table: "HomeBlocks", bundle: .module)
    }

    /// "month" / "2 months" — a billing cycle's period word.
    static func period(_ cycle: HomeBillingCycle) -> String {
        switch cycle.interval {
        case .weeks:
            return String(localized: "pricing.period.weeks \(cycle.count)", table: "HomeBlocks", bundle: .module)
        case .years:
            return String(localized: "pricing.period.years \(cycle.count)", table: "HomeBlocks", bundle: .module)
        case .months, .unknown:
            return String(localized: "pricing.period.months \(cycle.count)", table: "HomeBlocks", bundle: .module)
        }
    }

    /// A membership's allowance — "4 classes per month", "Unlimited classes"
    /// in the business's vocabulary, or, for a multi-unit cycle with no natural
    /// period word, "4 credits per cycle". Mirrors the web
    /// `membershipAllowanceLabel`.
    static func allowance(sessionCount: Int?, cycle: HomeBillingCycle, vocabulary: BusinessVocabulary) -> String {
        guard let sessionCount else { return vocabulary.productUnlimitedSessions }
        if cycle.count != 1 {
            return String(localized: "pricing.perCycle \(sessionCount)", table: "HomeBlocks", bundle: .module)
        }
        return vocabulary.productSessionsPerPeriod(sessionCount, period: period(cycle))
    }

    /// The consent disclosure under the lead-capture form — the same sentences
    /// the web's `buildEmailMarketingConsentDisclosure` builds.
    static func leadDisclosure(businessName: String, descriptor: String?) -> String {
        if let descriptor = descriptor?.trimmingCharacters(in: .whitespacesAndNewlines), !descriptor.isEmpty {
            return String(
                localized: "lead.disclosure.descriptor \(descriptor) \(businessName)",
                table: "HomeBlocks",
                bundle: .module
            )
        }
        return String(localized: "lead.disclosure.generic \(businessName)", table: "HomeBlocks", bundle: .module)
    }
}
