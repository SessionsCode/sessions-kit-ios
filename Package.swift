// swift-tools-version: 6.2
// Generated from SessionsCode/Sessions (packages/swift-core/Package.swift) by
// scripts/sessions-kit/generate-mirrors.ts. Do not edit: every sync replaces it.
import PackageDescription

let package = Package(
    name: "SessionsKit",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v26),
        .macOS(.v26),
    ],
    products: [
        .library(name: "SessionsKit", targets: ["SessionsKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swhitty/SwiftDraw", from: "0.29.0"),
        .package(url: "https://github.com/stripe/stripe-ios-spm", from: "23.32.0"),
    ],
    targets: [
        .target(name: "SessionsModels"),
        // The booking Live Activity and the next-booking widget, with what the
        // app leaves for them. No dependencies: it is linked into each app's
        // widget extension, which has a tight memory budget.
        .target(
            name: "SessionsLiveSurfaces",
            resources: [.process("Resources")]
        ),
        .target(
            name: "SessionsGraphQL",
            dependencies: ["SessionsModels"]
        ),
        .target(
            name: "SessionsAuth",
            dependencies: ["SessionsGraphQL", "SessionsModels"]
        ),
        // The short confirmation's spot illustrations, drawn from the path
        // data every platform shares. No dependencies, so ScoreKeep's own
        // `ConfirmSheet` can draw them on the iPhone, Mac and Watch too.
        .target(name: "SessionsConfirmIllustration"),
        // Carries its own string catalog for the shared loading, error,
        // toast and confirmation copy.
        .target(
            name: "SessionsDesignSystem",
            dependencies: [
                "SessionsConfirmIllustration",
                .product(name: "SwiftDraw", package: "SwiftDraw", condition: .when(platforms: [.iOS])),
            ],
            resources: [.process("Resources")]
        ),
        // The home-page block renderer. Reaches into `SessionsVerticals` for
        // the lead-capture block's public-schema mutation and bot challenge,
        // and carries its own `HomeBlocks` string table for the newer blocks.
        .target(
            name: "SessionsHomeBlocks",
            dependencies: ["SessionsDesignSystem", "SessionsModels", "SessionsVerticals"],
            resources: [.process("Resources")]
        ),
        // The per-business-type buyer flows — leagues, appointments, showtimes —
        // shared by the Go and white-label apps. Carries its own string catalog
        // because a package can't read the host app's.
        .target(
            name: "SessionsVerticals",
            dependencies: ["SessionsDesignSystem", "SessionsGraphQL", "SessionsModels", "SessionsLiveSurfaces"],
            resources: [.process("Resources")]
        ),
        // The buyer apps' shared sign-in, checkout, gift card and account
        // settings screens — Go and white label drew byte-identical copies.
        .target(
            name: "SessionsAccount",
            dependencies: [
                "SessionsAuth",
                "SessionsDesignSystem",
                "SessionsGraphQL",
                "SessionsModels",
                "SessionsVerticals",
                .product(name: "StripePaymentSheet", package: "stripe-ios-spm", condition: .when(platforms: [.iOS])),
                .product(name: "StripePayments", package: "stripe-ios-spm", condition: .when(platforms: [.iOS])),
            ],
            resources: [.process("Resources")]
        ),
        // The white label's buyer screens — the business chrome, the Schedule
        // tab, the session page, the products page and the account hub, with
        // their models, operations and strings — drawn by Sessions Blueprint
        // and by Sessions Kit inside a business's own app. Each host reaches
        // them through a `BuyerHost` and a `BuyerRouter`. iOS only.
        .target(
            name: "SessionsBuyer",
            dependencies: [
                "SessionsAccount",
                "SessionsAuth",
                "SessionsDesignSystem",
                "SessionsGraphQL",
                "SessionsHomeBlocks",
                "SessionsModels",
                "SessionsVerticals",
            ],
            resources: [.process("Resources")]
        ),
        // Sessions Kit: the SDK a business adds to its own iOS app to show its
        // Sessions schedule, booking, products, checkout and account there
        // (the native twin of `packages/embeds`). Its public surface is only
        // the Kit's own types; the screens are `SessionsBuyer`'s. Published
        // as `SessionsCode/sessions-kit-ios`. The theme resolution builds on
        // macOS too, for its tests.
        .target(
            name: "SessionsKit",
            dependencies: [
                "SessionsAccount",
                "SessionsAuth",
                "SessionsBuyer",
                "SessionsDesignSystem",
                "SessionsGraphQL",
                "SessionsHomeBlocks",
                "SessionsModels",
                "SessionsVerticals",
            ],
            resources: [.process("Resources")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
