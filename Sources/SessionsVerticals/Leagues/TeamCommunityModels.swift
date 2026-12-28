import Foundation
import SessionsDesignSystem
import SessionsGraphQL
import SessionsModels

// MARK: - Fixture answers

/// Whether a player expects to be at a fixture — `FixtureResponseStatus`.
public enum FixtureAnswer: String, Sendable, CaseIterable, Hashable {
    case playing
    case notPlaying
    case unsure

    /// "Playing" / "Absent" / "Unsure", as the web's answer chip reads.
    public var label: String {
        switch self {
        case .playing: L10n.string("leagues.answer.playing", table: .leagues)
        case .notPlaying: L10n.string("leagues.answer.notPlaying", table: .leagues)
        case .unsure: L10n.string("leagues.answer.unsure", table: .leagues)
        }
    }

    public var systemImage: String {
        switch self {
        case .playing: "checkmark.circle.fill"
        case .notPlaying: "xmark.circle.fill"
        case .unsure: "questionmark.circle.fill"
        }
    }
}

/// A rostered player's standing absence: why, until when, and what they said.
public struct TeamAbsence: Sendable, Hashable {
    /// `injured`, `away`, `other`, or nil for no reason given.
    public let reason: String?
    public let note: String?
    /// The first day they expect to play again.
    public let expectedReturn: Date?
    /// When the absence began.
    public let since: Date?

    init?(_ data: AvailabilityData?) {
        guard let data, data.status == "out" else { return nil }
        reason = data.reason
        note = data.note?.nilIfBlank
        expectedReturn = LeagueFormat.day(data.expectedReturn)
        since = data.since?.date
    }

    init(reason: String?, note: String?, expectedReturn: Date?, since: Date?) {
        self.reason = reason
        self.note = note
        self.expectedReturn = expectedReturn
        self.since = since
    }

    /// The roster tag: "Injured", "Away", or just "Out".
    public var tag: String {
        TeamAbsence.tag(for: reason)
    }

    static func tag(for reason: String?) -> String {
        switch reason {
        case "injured": L10n.string("leagues.availability.tag.injured", table: .leagues)
        case "away": L10n.string("leagues.availability.tag.away", table: .leagues)
        default: L10n.string("leagues.availability.tag.out", table: .leagues)
        }
    }

    /// The line under the name: when they are due back (or, with no date, how
    /// long they have been out), then the note — the web roster's order.
    public var detail: String? {
        var lines: [String] = []
        if let expectedReturn {
            lines.append(TeamAbsence.backLine(expectedReturn))
        } else if let since {
            lines.append(L10n.format(
                "leagues.availability.outSince %@", table: .leagues,
                since.formatted(SessionsDateFormat.style().month(.abbreviated).day())
            ))
        }
        if let note { lines.append(note) }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    /// "Back Oct 1".
    static func backLine(_ date: Date) -> String {
        L10n.format("leagues.availability.backOn %@", table: .leagues, date.formatted(SessionsDateFormat.style().month(.abbreviated).day()))
    }
}

/// One side of a fixture as the viewer may see it.
public struct FixtureLineup: Identifiable, Sendable, Hashable {
    public struct Player: Identifiable, Sendable, Hashable {
        /// The place they hold — what removing a substitute cancels.
        public let id: ID
        public let participantId: ID
        public let name: String
        public let photoURL: URL?
        public let thumbHash: String?
        public let isSubstitute: Bool
        /// Out for this fixture: the tag and, when they said, the day back.
        public let absenceTag: String?
        public let absenceLine: String?
        public let isViewer: Bool
        /// The viewer may record this player's answer: their own, or a
        /// teammate's for a captain of this side.
        public let canRespond: Bool
        public let answer: FixtureAnswer?
        /// A captain wrote the answer down on the player's behalf.
        public let relayed: Bool

        /// Not playing — said so, or out with no answer since — recedes.
        public var isSubdued: Bool {
            answer == .notPlaying || (answer == nil && absenceTag != nil)
        }
    }

    public let teamId: ID
    public let teamName: String
    public let viewerIsMember: Bool
    /// A captain of this side may add and remove substitutes.
    public let viewerCanEdit: Bool
    public let playingCount: Int
    public let notPlayingCount: Int
    public let unsureCount: Int
    public let awaitingCount: Int
    public let players: [Player]

    public var id: ID { teamId }

    /// The viewer's own place on this side, when they hold one.
    public var viewerPlayer: Player? { players.first(where: \.isViewer) }

    public var substituteCount: Int { players.filter(\.isSubstitute).count }

    /// One count in the side's attendance line.
    public enum AttendanceKind: Sendable, Hashable, CaseIterable {
        case playing, out, unsure, toAnswer
    }

    /// The side's non-zero counts, in the line's order — playing, out,
    /// unsure, still to answer — counted across the whole side, so they add
    /// up even where the names are not shared. Empty when the side has no
    /// one to count.
    public var attendance: [(kind: AttendanceKind, count: Int)] {
        [
            (AttendanceKind.playing, playingCount),
            (.out, notPlayingCount),
            (.unsure, unsureCount),
            (.toAnswer, awaitingCount),
        ].filter { $0.1 > 0 }.map { (kind: $0.0, count: $0.1) }
    }

    /// The attendance on one line, only the counts that aren't zero: "6
    /// playing · 1 out · 3 to answer", or just "5 to answer" when nobody has
    /// answered. Nil when there is no one to count.
    public var summary: String? {
        let parts = attendance.map { entry -> String in
            switch entry.kind {
            case .playing: String(localized: "leagues.lineup.playing \(entry.count)", table: "Leagues", bundle: .module)
            case .out: String(localized: "leagues.lineup.out \(entry.count)", table: "Leagues", bundle: .module)
            case .unsure: String(localized: "leagues.lineup.unsure \(entry.count)", table: "Leagues", bundle: .module)
            case .toAnswer: String(localized: "leagues.lineup.awaiting \(entry.count)", table: "Leagues", bundle: .module)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: L10n.string("leagues.lineup.separator", table: .leagues))
    }

    init(_ data: MatchLineupData) {
        teamId = data.team.id
        teamName = data.team.name
        viewerIsMember = data.viewerIsMember
        viewerCanEdit = data.viewerCanEdit
        playingCount = data.playingCount
        notPlayingCount = data.notPlayingCount
        unsureCount = data.unsureCount
        awaitingCount = data.awaitingCount
        players = FixtureLineup.order(data.players.map { player in
            let out = player.availability?.status == "out"
            return Player(
                id: player.booking.id,
                participantId: player.participant.id,
                name: player.participant.name,
                photoURL: player.participant.avatar?.imageURL,
                thumbHash: player.participant.avatar?.thumbhash,
                isSubstitute: player.role == "substitute",
                absenceTag: out ? TeamAbsence.tag(for: player.availability?.reason) : nil,
                absenceLine: out ? LeagueFormat.day(player.availability?.expectedReturn).map(TeamAbsence.backLine) : nil,
                isViewer: player.isViewer,
                canRespond: player.viewerCanRespond,
                answer: player.response.flatMap { FixtureAnswer(rawValue: $0.status) },
                relayed: player.response?.recordedBy != nil
            )
        })
    }

    /// Who can play first, then the substitutes filling in, and last the
    /// roster members who are out — the web's `orderLineupPlayers`.
    static func order(_ players: [Player]) -> [Player] {
        func rank(_ player: Player) -> Int {
            player.absenceTag != nil ? 2 : player.isSubstitute ? 1 : 0
        }
        return players.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }
            .map(\.element)
    }

    /// The viewer may read what each player has said: their own side, or
    /// staff (who may edit either side). An opposing captain sees only the
    /// other side's captain, so that side stays a plain list.
    public var showsAnswers: Bool { viewerIsMember || viewerCanEdit }

    /// A heading in the team sheet's grouped list, in its order.
    public enum AnswerGroup: Sendable, Hashable, CaseIterable {
        case playing, unsure, notPlaying, noAnswer
    }

    /// The players grouped by answer — Playing, Unsure, Not playing, No
    /// answer — leaving out an empty group, each in the side's own order.
    /// Someone out with no answer since sits under Not playing, as the
    /// attendance counts them.
    public var answerGroups: [(group: AnswerGroup, players: [Player])] {
        func group(_ player: Player) -> AnswerGroup {
            switch player.answer {
            case .playing: .playing
            case .unsure: .unsure
            case .notPlaying: .notPlaying
            case nil: player.absenceTag != nil ? .notPlaying : .noAnswer
            }
        }
        return AnswerGroup.allCases.compactMap { kind in
            let members = players.filter { group($0) == kind }
            return members.isEmpty ? nil : (group: kind, players: members)
        }
    }

    /// The viewer's side leads; the other follows.
    static func ordered(_ lineups: [FixtureLineup]) -> [FixtureLineup] {
        lineups.enumerated()
            .sorted { ($0.element.viewerIsMember ? 0 : 1, $0.offset) < ($1.element.viewerIsMember ? 0 : 1, $1.offset) }
            .map(\.element)
    }
}

/// Whether the league's rules leave room for another substitute on a side,
/// and the rule to show in the add control's place when they do not.
enum SubstituteRoom: Equatable {
    case open
    case closed(String)

    static func check(_ policy: SubstitutePolicyData?, substitutesOnSide: Int) -> SubstituteRoom {
        guard let policy else { return .open }
        guard policy.allowed else {
            return .closed(L10n.string("leagues.substitute.rule.notAllowed", table: .leagues))
        }
        if let max = policy.maxPerGame, substitutesOnSide >= max {
            return .closed(L10n.format("leagues.substitute.rule.perGame %lld", table: .leagues, max))
        }
        return .open
    }

    /// The rules in one line under the add sheet's fields.
    static func rules(_ policy: SubstitutePolicyData?) -> String? {
        guard let policy, policy.allowed else { return nil }
        var parts: [String] = []
        if let max = policy.maxPerGame {
            parts.append(L10n.format("leagues.substitute.rule.perGame %lld", table: .leagues, max))
        }
        if let max = policy.maxGamesPerPerson {
            parts.append(L10n.format("leagues.substitute.rule.perPerson %lld", table: .leagues, max))
        }
        if !policy.allowOtherRosters {
            parts.append(L10n.string("leagues.substitute.rule.ownTeamOnly", table: .leagues))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

extension FixtureDetail {
    func substituteRoom(for lineup: FixtureLineup) -> SubstituteRoom {
        SubstituteRoom.check(substitutePolicy, substitutesOnSide: lineup.substituteCount)
    }

    var substituteRules: String? { SubstituteRoom.rules(substitutePolicy) }
}

// MARK: - Fixture actions

extension FixtureModel {
    /// Records an answer — the viewer's own when `participant` is nil, a
    /// teammate's for a captain.
    public func respond(_ answer: FixtureAnswer, for player: FixtureLineup.Player) async {
        let ok = await perform {
            try await self.host.client.run(RecordFixtureResponseMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                status: answer.rawValue,
                participant: player.isViewer ? nil : EntityRef(id: player.participantId)
            ))).recordFixtureResponse.errors
        }
        if ok {
            toast = Toast(player.isViewer
                ? L10n.format("leagues.answer.saved %@", table: .leagues, answer.label)
                : L10n.format("leagues.answer.savedFor %@ %@", table: .leagues, player.name, answer.label))
        } else if let message = actionError {
            toast = Toast(message, tone: .critical)
        }
    }

    /// Records someone filling in for `team`. Returns whether it went through,
    /// so the sheet knows whether to close.
    public func addSubstitute(team: FixtureLineup, name: String, email: String) async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            actionError = L10n.string("leagues.substitute.needName", table: .leagues)
            return false
        }
        let ok = await perform {
            try await self.host.client.run(AddMatchSubstituteMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                team: EntityRef(id: team.teamId),
                player: MatchSubstituteInput(name: trimmedName, email: email.nilIfBlank)
            ))).addMatchSubstitute.errors
        }
        if ok {
            toast = Toast(L10n.format("leagues.substitute.added %@", table: .leagues, trimmedName))
        }
        return ok
    }

    /// Takes a substitute off the fixture — confirmed by the caller first.
    /// The shared confirmation for taking `player` off the lineup; the
    /// toast reports the outcome.
    public func removeSubstituteConfirmation(_ player: FixtureLineup.Player) -> ConfirmationRequest {
        ConfirmationRequest(
            title: L10n.format("leagues.substitute.removeHeading %@", table: .leagues, player.name),
            message: L10n.string("leagues.substitute.removeBody", table: .leagues),
            confirmLabel: L10n.string("leagues.substitute.remove", table: .leagues),
            illustration: .remove,
            successMessage: L10n.format("leagues.substitute.removed %@", table: .leagues, player.name),
            failureMessage: L10n.string("leagues.substitute.removeFailed", table: .leagues)
        ) { [weak self] in
            try await self?.removeSubstitute(player)
        }
    }

    /// Removes a substitute; throws the server's message when it refuses.
    public func removeSubstitute(_ player: FixtureLineup.Player) async throws {
        let ok = await perform {
            try await self.host.client.run(RemoveMatchSubstituteMutation(variables: .init(
                booking: EntityRef(id: player.id)
            ))).removeMatchSubstitute.errors
        }
        if !ok {
            let message = actionError
            actionError = nil
            throw UserFacingError(message ?? L10n.string("leagues.substitute.removeFailed", table: .leagues))
        }
    }

    /// Contests the recorded result in prose alone ("Something else").
    /// Returns whether it went through.
    public func dispute(reason: String) async -> Bool {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            actionError = L10n.string("leagues.dispute.needReason", table: .leagues)
            return false
        }
        return await fileDispute(reason: trimmed, sets: nil)
    }

    /// Contests the recorded result with a corrected scoreline, which staff
    /// can apply verbatim; `note` is optional — the grid is the complaint.
    /// Refuses a grid that decides nothing, and one identical to the
    /// recorded result, as the web does.
    public func dispute(correcting sheet: ScoreSheet, note: String) async -> Bool {
        guard let payload = sheet.payload() else {
            actionError = L10n.string("leagues.dispute.needScore", table: .leagues)
            return false
        }
        guard sheet.isDirty else {
            actionError = L10n.string("leagues.dispute.needDifferentScore", table: .leagues)
            return false
        }
        return await fileDispute(reason: note.trimmingCharacters(in: .whitespacesAndNewlines), sets: payload.sets)
    }

    private func fileDispute(reason: String, sets: [MatchSetInput]?) async -> Bool {
        let ok = await perform {
            try await self.host.client.run(DisputeMatchMutation(variables: .init(
                session: EntityRef(id: self.fixtureId),
                reason: reason,
                sets: sets
            ))).disputeMatch.errors
        }
        if ok { toast = Toast(L10n.string("leagues.dispute.sent", table: .leagues)) }
        return ok
    }
}

// MARK: - Team branding

/// A team's uploaded square icon — drawn as the team's mark in place of its
/// lettering.
public struct TeamIconImage: Sendable, Hashable {
    public let id: ID
    /// Absolute: an upload's URL comes back host-relative, so it is resolved
    /// against the site's origin here (the web's `absoluteAssetUrl`).
    public let url: URL?
    public let thumbhash: String?

    public init(id: ID, url: String?, thumbhash: String?, origin: URL) {
        self.id = id
        self.url = url.flatMap { URL(string: $0, relativeTo: origin)?.absoluteURL }
        self.thumbhash = thumbhash
    }
}

extension TeamIconImage {
    /// The server refused the picture (format, size): say what it takes. Anything
    /// else is the connection, which a different picture won't fix.
    static func uploadFailureMessage(_ error: Error) -> String {
        if let clientError = error as? GraphQLClientError,
           case .httpStatus(let status, _) = clientError,
           (400..<500).contains(status) {
            return L10n.string("leagues.branding.iconUploadFailed", table: .leagues)
        }
        return L10n.string("leagues.branding.iconUploadNetwork", table: .leagues)
    }
}

/// A team's icon, its abbreviation and its three colour sets, as `#rrggbb`.
public struct TeamBranding: Sendable, Hashable {
    /// The uploaded icon, when there is one.
    public var icon: TeamIconImage?
    /// What is drawn: the authored abbreviation, or the derived one.
    public var abbreviation: String
    /// What somebody typed, or nil — the editor's field binds to this, with
    /// `abbreviation` as its placeholder.
    public var authoredAbbreviation: String?
    public var primary: [String]
    public var homeJersey: [String]
    public var awayJersey: [String]

    public init(
        icon: TeamIconImage? = nil,
        abbreviation: String = "",
        authoredAbbreviation: String? = nil,
        primary: [String] = [],
        homeJersey: [String] = [],
        awayJersey: [String] = []
    ) {
        self.icon = icon
        self.abbreviation = abbreviation
        self.authoredAbbreviation = authoredAbbreviation
        self.primary = primary
        self.homeJersey = homeJersey
        self.awayJersey = awayJersey
    }

    /// The server caps each set at four colours.
    public static let maxColors = 4

    public var hasColors: Bool { !(primary.isEmpty && homeJersey.isEmpty && awayJersey.isEmpty) }
}

/// The availability a sheet is about to save.
public struct AvailabilityDraft: Sendable, Hashable {
    public var isOut: Bool
    /// `injured`, `away`, `other`, or nil.
    public var reason: String?
    public var note: String
    public var expectedReturn: Date?

    public init(_ absence: TeamAbsence?) {
        isOut = absence != nil
        reason = absence?.reason
        note = absence?.note ?? ""
        expectedReturn = absence?.expectedReturn
    }

    /// `YYYY-MM-DD` in the viewer's calendar.
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

// MARK: - Team actions

extension TeamModel {
    public var detail: TeamDetail? {
        if case .loaded(let detail) = status { return detail }
        return nil
    }

    /// Marks `member` out or available. Returns whether it saved.
    ///
    /// The sheet closes and the row shows the absence as soon as the mutation
    /// answers. Save used to wait on a read of the whole team as well, so a
    /// slow read left it spinning (#5436); that read now runs behind.
    public func setAvailability(_ member: TeamDetail.Member, draft: AvailabilityDraft) async -> Bool {
        let out = draft.isOut
        let ok = await save(refetch: .afterward) {
            try await self.host.client.run(SetTeamMemberAvailabilityMutation(variables: .init(
                team: EntityRef(id: self.teamId),
                participant: EntityRef(id: member.participantId),
                status: out ? "out" : "available",
                reason: out ? draft.reason : nil,
                note: out ? draft.note.nilIfBlank : nil,
                expectedReturn: out ? draft.expectedReturn.map { AvailabilityDraft.day($0) } : nil
            ))).setTeamMemberAvailability.errors
        }
        if ok {
            showAbsence(
                out
                    ? TeamAbsence(
                        reason: draft.reason,
                        note: draft.note.nilIfBlank,
                        expectedReturn: draft.expectedReturn,
                        // An absence that was already running keeps the day it began.
                        since: member.absence?.since ?? Date()
                    )
                    : nil,
                for: member.participantId
            )
            let message: String = switch (member.isViewer, out) {
            case (true, true): L10n.string("leagues.availability.savedOwnOut", table: .leagues)
            case (true, false): L10n.string("leagues.availability.savedOwnAvailable", table: .leagues)
            case (false, true): L10n.format("leagues.availability.savedOut %@", table: .leagues, member.name)
            case (false, false): L10n.format("leagues.availability.savedAvailable %@", table: .leagues, member.name)
            }
            toast = Toast(message)
        }
        return ok
    }

    /// Hands the chosen leagues to `member`, as one unit.
    public func transferCaptaincy(to member: TeamDetail.Member, leagues: [TeamDetail.CaptainedLeague]) async -> Bool {
        guard !leagues.isEmpty else { return false }
        let ok = await save {
            try await self.host.client.run(TransferTeamCaptaincyMutation(variables: .init(
                team: EntityRef(id: self.teamId),
                divisions: leagues.map { EntityRef(id: $0.id) },
                participant: EntityRef(id: member.participantId)
            ))).transferTeamCaptaincy.errors
        }
        if ok {
            toast = Toast(leagues.count == 1
                ? L10n.format("leagues.handOver.success %@ %@", table: .leagues, leagues[0].name, member.name)
                : L10n.format("leagues.handOver.successMany %lld %@", table: .leagues, leagues.count, member.name))
        }
        return ok
    }

    /// Saves the captain's branding in one call — it is one design decision.
    /// `icon` is what the sheet now shows; it is sent only when it differs
    /// from the saved one (a new upload, or nil to remove it), so a colours
    /// edit never rewrites the icon — the web's `iconInput()`.
    public func updateBranding(
        icon: TeamIconImage?,
        abbreviation: String,
        primary: [String],
        homeJersey: [String],
        awayJersey: [String]
    ) async -> Bool {
        let saved = detail?.branding.icon?.id
        let iconChange: UpdateTeamProfileMutation.IconChange = icon?.id == saved
            ? .unchanged
            : icon.map { .set($0.id) } ?? .remove
        let ok = await save {
            let payload = try await self.host.client.run(UpdateTeamProfileMutation(variables: .init(
                id: self.teamId,
                abbreviation: abbreviation.trimmingCharacters(in: .whitespacesAndNewlines),
                colors: TeamColorsInput(primary: primary, homeJersey: homeJersey, awayJersey: awayJersey),
                icon: iconChange
            ))).updateTeam
            if payload.errors.isEmpty, payload.team == nil {
                return [OperationErrorData(field: nil, message: L10n.string("leagues.branding.saveFailed", table: .leagues))]
            }
            return payload.errors
        }
        if ok { toast = Toast(L10n.string("leagues.branding.saved", table: .leagues)) }
        return ok
    }

    /// Uploads a picked picture for the branding sheet. Nothing is saved
    /// until the sheet's Save runs — the upload only mints an image the
    /// mutation can then point at. Nil (with `actionError` set) on failure.
    public func uploadTeamIcon(_ data: Data) async -> TeamIconImage? {
        isUploadingIcon = true
        actionError = nil
        defer { isUploadingIcon = false }
        do {
            let image = try await host.client.uploadImage(data, contentType: TeamIconCrop.contentType(of: data))
            return TeamIconImage(id: ID(image.id), url: image.url, thumbhash: image.thumbhash, origin: host.webOrigin)
        } catch {
            if error.isCancellation { return nil }
            actionError = TeamIconImage.uploadFailureMessage(error)
            return nil
        }
    }

    /// When a save reads the team again: before its sheet closes, or behind it.
    enum Refetch { case first, afterward }

    /// Runs a roster mutation, then refetches so every row reflects it.
    private func save(
        refetch: Refetch = .first,
        _ operation: @escaping () async throws -> [OperationErrorData]
    ) async -> Bool {
        isSaving = true
        actionError = nil
        defer { isSaving = false }
        do {
            if let message = try await operation().combinedMessage {
                actionError = message
                return false
            }
            switch refetch {
            case .first: await load()
            case .afterward: Task { await self.load() }
            }
            return true
        } catch {
            actionError = error.userFacingMessage
            return false
        }
    }
}

// MARK: - Invite links

/// Reads a team invite out of the link a captain shares — the web's
/// `/teams/invite/<token>`, or its business-scoped `/@handle/teams/invite/<token>`.
public enum TeamInviteLink {
    /// The invite token, when `url` is an invite on one of `hosts`.
    public static func token(from url: URL, hosts: [String]) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(),
              hosts.contains(where: { $0.lowercased() == host })
        else { return nil }
        var segments = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if segments.first?.hasPrefix("@") == true { segments.removeFirst() }
        guard segments.count == 3, segments[0] == "teams", segments[1] == "invite" else { return nil }
        let token = segments[2].trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
}
