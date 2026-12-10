import SwiftUI
import SessionsDesignSystem
import SessionsModels

/// Who leads a session, as one small chip beside its day under the title:
/// their faces overlapping and their names ("Noor Haddad", or "Noor Haddad
/// and Priya Anand"). One person opens their profile; several open
/// ``SessionStaffListSheet``. The page's own chip row, made one line.
struct SessionStaffCompactChip: View {
    let instructors: [SessionDetailContent.Instructor]
    let onOpen: () -> Void

    @Environment(\.brandTheme) private var brand

    /// The faces shown before the rest go unshown: two overlap cleanly.
    private static let maxFaces = 2
    static let faceSize: CGFloat = 18

    private var names: String {
        instructors.map(\.name).formatted(.list(type: .and))
    }

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: SessionsSpacing.xs) {
                faces
                Text(names)
                    .font(SessionsTypography.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 3)
            .padding(.trailing, SessionsSpacing.sm)
            .padding(.vertical, 3)
            .background(brand.surfacePrimaryText.opacity(0.06), in: Capsule())
            // Drawn 24 pt tall, no taller than the date line beside it;
            // touched at a full 44 pt.
            .contentShape(Capsule().inset(by: -10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenNames)
        .accessibilityHint(L10n.string(instructors.count > 1 ? "sessionDetail.staffChip.hintAll" : "sessionDetail.staffChip.hint"))
    }

    /// Each name with their role, as the chip has no room to show it.
    private var spokenNames: String {
        instructors.map { instructor in
            [instructor.name, SessionStaffRole.label(role: instructor.role, pronouns: instructor.pronouns)]
                .compactMap { $0 }
                .joined(separator: ", ")
        }
        .formatted(.list(type: .and))
    }

    private var faces: some View {
        HStack(spacing: -Self.faceSize / 3) {
            ForEach(instructors.prefix(Self.maxFaces)) { instructor in
                Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: Self.faceSize)
                    .overlay(Circle().stroke(brand.surfaceSecondaryBackground, lineWidth: 1.5))
            }
        }
        .accessibilityHidden(true)
    }

    /// The chip's place while a preview doesn't know who leads it.
    static var placeholder: some View {
        HStack(spacing: SessionsSpacing.xs) {
            SkeletonView(cornerRadius: \.round).frame(width: faceSize, height: faceSize)
            SkeletonText(characters: 11, font: SessionsTypography.caption)
        }
        .padding(.leading, 3)
        .padding(.trailing, SessionsSpacing.sm)
        .padding(.vertical, 3)
        .accessibilityHidden(true)
    }
}

/// Everyone who leads a session, from its staff chip when there's more than
/// one: each with their photo, name and role, each opening their profile.
struct SessionStaffListSheet: View {
    let instructors: [SessionDetailContent.Instructor]
    let onOpen: (SessionDetailContent.Instructor) -> Void

    var body: some View {
        NavigationStack {
            List(instructors) { instructor in
                Button { onOpen(instructor) } label: {
                    HStack(spacing: SessionsSpacing.md) {
                        Avatar(name: instructor.name, url: instructor.photoURL, thumbHash: instructor.photoThumbHash, size: 40)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(instructor.name)
                                .font(SessionsTypography.rowTitleStrong)
                                .foregroundStyle(.primary)
                            if let role = SessionStaffRole.label(role: instructor.role, pronouns: instructor.pronouns) {
                                Text(role)
                                    .font(SessionsTypography.rowSubtitle)
                                    .foregroundStyle(Color.sessionsSubduedText)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .navigationTitle(L10n.string("sessionDetail.staffList.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SessionsCloseToolbarItem() }
        }
    }
}
