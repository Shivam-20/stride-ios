import SwiftUI

struct PrivateGroup: Codable, Identifiable {
    let id: String
    let name: String
    let owned: Bool
    let alias: String
}
struct GroupScore: Codable {
    let alias: String
    let steps: Int?
}
struct GroupCommand: Encodable {
    let action: String
    var transactionJWS: String? = nil
    var groupID: String? = nil
    var name: String? = nil
    var alias: String? = nil
    var inviteCode: String? = nil
    var steps: Int? = nil
    var weekStart: String? = nil
    var confirmShare: Bool? = nil
}
struct GroupResponse: Decodable {
    let groups: [PrivateGroup]
    let inviteCode: String?
    let board: [GroupScore]?
}

@MainActor
struct PrivateGroupsView: View {
    @EnvironmentObject private var history: WorkoutStore
    @EnvironmentObject private var motion: DailyMotionStore
    @EnvironmentObject private var membership: MembershipStore
    @State private var groups: [PrivateGroup] = []
    @State private var board: [GroupScore] = []
    @State private var selected: String?
    @State private var name = ""
    @State private var alias = ""
    @State private var invite = ""
    @State private var generatedInvite: String?
    @State private var message: String?
    @State private var busy = false
    @State private var confirmShare = false
    @State private var pendingShare: GroupCommand?
    @State private var confirmLeave = false
    @State private var confirmClear = false

    private var active: PrivateGroup? { groups.first { $0.id == selected } }
    private var steps: Int { Engagement.sharedWeekSteps(Engagement.dailySteps(history.archive, todaySteps: motion.steps)) }
    private var weekString: String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .iso8601)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Engagement.weekStart())
    }

    var body: some View {
        Form {
            Section {
                Text("Groups are invite-only. Your chosen nickname and any weekly total you publish are visible to members. No routes or live location are shared. Scores are self-reported and only the current UTC week is ranked.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let message { Text(message).font(.footnote) }
                if busy { ProgressView() }
                Button("Refresh groups") { Task { await run(GroupCommand(action: "list")) } }.disabled(busy)
            }
            if membership.cloudReady {
                Section("Create or join") {
                    TextField("Group nickname", text: $alias)
                    TextField("New group name", text: $name)
                    Button("Create private group") {
                        Task { await run(GroupCommand(action: "create", name: name, alias: alias)) }
                    }.disabled(busy || alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    TextField("Invitation code", text: $invite).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Join group") {
                        Task { await run(GroupCommand(action: "join", alias: alias, inviteCode: invite)) }
                    }.disabled(busy || alias.isEmpty || invite.isEmpty)
                }
            } else {
                Section { Text("An active Plus subscription is required to create, join or view leaderboards. You can still withdraw scores or leave existing groups.") }
            }
            if let generatedInvite {
                Section("Invitation code") {
                    Text(generatedInvite).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                    ShareLink(item: generatedInvite) { Label("Share invitation code", systemImage: "square.and.arrow.up") }
                    Text("Anyone with this code and Plus can join. Share only with people you trust. Generate a new code to invalidate the previous one.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Hide code") { self.generatedInvite = nil }
                }
            }
            Section("My groups") {
                if groups.isEmpty { Text("No groups yet").foregroundStyle(.secondary) }
                ForEach(groups) { group in
                    Button {
                        selected = group.id
                        board = []
                        generatedInvite = nil
                        if membership.cloudReady { Task { await run(GroupCommand(action: "board", groupID: group.id)) } }
                    } label: {
                        HStack { Text(group.name); Spacer(); if selected == group.id { Image(systemName: "checkmark") } }
                    }.disabled(busy)
                }
            }
            if let active {
                Section(active.name) {
                    if membership.cloudReady {
                        Text("My available weekly total: \(steps.formatted()) steps").font(.subheadline)
                        if board.isEmpty { Text("No shared scores yet").foregroundStyle(.secondary) }
                        ForEach(Array(board.enumerated()), id: \.offset) { _, score in
                            LabeledContent(score.alias, value: score.steps.map { $0.formatted() + " steps" } ?? "Not shared")
                        }
                        Button("Publish weekly total") {
                            pendingShare = GroupCommand(action: "publish", groupID: active.id, steps: steps, weekStart: weekString, confirmShare: true)
                            confirmShare = true
                        }.disabled(busy)
                        if active.owned {
                            Button("Generate new invitation") {
                                Task { await run(GroupCommand(action: "invite", groupID: active.id)) }
                            }.disabled(busy)
                        }
                    }
                    Button("Withdraw my shared total") { confirmClear = true }.disabled(busy)
                    Button(active.owned ? "Delete group" : "Leave group", role: .destructive) { confirmLeave = true }.disabled(busy)
                }
            }
        }
        .navigationTitle("Private groups")
        .task { if membership.isSignedIn { await run(GroupCommand(action: "list")) } }
        .onChange(of: membership.isSignedIn) { _, signedIn in if !signedIn { groups = []; board = []; selected = nil; generatedInvite = nil } }
        .onChange(of: membership.cloudReady) { _, ready in if !ready { board = []; generatedInvite = nil } }
        .confirmationDialog("Share your weekly step total?", isPresented: $confirmShare, titleVisibility: .visible) {
            Button("Share \((pendingShare?.steps ?? 0).formatted()) steps") {
                if let command = pendingShare { Task { await run(command) } }
                pendingShare = nil
            }
            Button("Cancel", role: .cancel) { pendingShare = nil }
        } message: {
            Text("All current group members can see your nickname and this weekly total. No route is uploaded. You can withdraw the total later.")
        }
        .confirmationDialog("Withdraw your weekly score?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Withdraw score", role: .destructive) { if let selected { Task { await run(GroupCommand(action: "clear", groupID: selected)) } } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(active?.owned == true ? "Delete this group for everyone?" : "Leave this group?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Confirm", role: .destructive) { if let selected { Task { await run(GroupCommand(action: "leave", groupID: selected)) } } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func run(_ command: GroupCommand) async {
        guard !busy else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            let result = try await membership.groupCommand(command)
            guard membership.isSignedIn else { return }
            groups = result.groups
            if let code = result.inviteCode { generatedInvite = code }
            if let scores = result.board { board = scores }
            if command.action == "clear" { board = [] }
            if let selected, !groups.contains(where: { $0.id == selected }) { self.selected = nil; board = []; generatedInvite = nil }
            if command.action != "list" && command.action != "board" { message = "Group updated." }
        } catch { message = "Group service unavailable or access denied. Nothing has been confirmed; refresh before retrying." }
    }
}
