import SwiftUI
import Firebase
import FirebaseFirestore
import FirebaseAuth

struct TeamMessagesView: View {
    @State private var teams: [Team] = []
    @State private var selectedTeam: Team? = nil
    @State private var messages: [Message] = []
    @State private var showCreateTeam = false
    @State private var newTeamName = ""
    @State private var newTeamMembers = ""
    @State private var createError = ""
    @State private var memberEmails: [String: String] = [:] // uid: email
    @State private var showAddMember = false
    @State private var addMemberEmail = ""
    @State private var memberError = ""
    @State private var messageInput = ""
    @State private var showTeamSettings = false
    @State private var showPins = false
    @State private var isLoadingTeams = true
    private let db = Firestore.firestore()

    var body: some View {
        NavigationStack {
            ZStack {
                if let team = selectedTeam {
                    VStack(spacing: 0) {
                        HStack {
                            Button(action: { withAnimation(.easeInOut) { selectedTeam = nil } }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "chevron.left")
                                    Text("Tilbage")
                                        .font(.headline)
                                }
                                .padding(.vertical, 8)
                                .padding(.horizontal, 14)
                                .background(Color.inputBackground)
                                .cornerRadius(10)
                            }
                            .buttonStyle(.plain)
                            .contentShape(Rectangle())
                            .padding(.trailing, 8)
                            Text(team.name)
                                .font(.title2)
                            Spacer()
                            Button(action: { showPins = true }) {
                                Image(systemName: "pin")
                            }
                            .padding(.trailing, 8)
                            Button(action: { showTeamSettings = true }) {
                                Image(systemName: "gearshape")
                            }
                        }
                        .padding()
                        Divider()
                        GeometryReader { geo in
                            ScrollViewReader { proxy in
                                ScrollView {
                                    MessageListView(
                                        messages: messages,
                                        memberEmails: memberEmails,
                                        selectedTeam: team,
                                        onPin: { msg in triggerHaptic(.light); togglePin(for: msg, in: team) },
                                        onCopy: { msg in UIPasteboard.general.string = msg.text; triggerHaptic(.light) },
                                        onDelete: { msg in deleteMessage(msg, from: team); triggerHaptic(.medium) }
                                    )
                                }
                                .onChange(of: messages.count) { _, _ in
                                    if let last = messages.last?.id {
                                        withAnimation { proxy.scrollTo(last, anchor: .top) }
                                    }
                                }
                            }
                        }
                        .background(Color.primaryBackground)
                        if let uid = Auth.auth().currentUser?.uid, team.members.contains(uid) {
                            ChatInputBar(
                                text: $messageInput,
                                isSending: false,
                                isListening: false,
                                onSend: {
                                    triggerHaptic(.light)
                                    sendMessage(to: team)
                                }
                            )
                        }
                    }
                    .sheet(isPresented: $showTeamSettings) {
                        VStack(spacing: 16) {
                            Text("Holdindstillinger")
                                .font(.title2)
                            HStack {
                                Text("Medlemmer")
                                    .font(.headline)
                                Spacer()
                                if team.createdBy == Auth.auth().currentUser?.uid {
                                    Button(action: { showAddMember = true }) {
                                        Image(systemName: "person.badge.plus")
                                        Text("Tilføj medlem")
                                    }
                                }
                            }
                            if !memberError.isEmpty {
                                Text(memberError)
                                    .foregroundColor(.errorColor)
                                    .font(.caption)
                            }
                            ForEach(team.members, id: \ .self) { uid in
                                HStack {
                                    Text(memberEmails[uid] ?? uid)
                                        .font(.body)
                                    if team.createdBy == Auth.auth().currentUser?.uid && uid != Auth.auth().currentUser?.uid {
                                        Spacer()
                                        Button(action: { removeMember(uid, from: team) }) {
                                            Image(systemName: "person.fill.xmark")
                                                .foregroundColor(.errorColor)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Fjern medlem")
                                    }
                                }
                            }
                            Spacer()
                            Button("Luk", role: .cancel) { showTeamSettings = false }
                        }
                        .padding()
                        .sheet(isPresented: $showAddMember) {
                            VStack(spacing: 16) {
                                Text("Tilføj medlem til holdet")
                                    .font(.title2)
                                TextField("Email på medlem", text: $addMemberEmail)
                                    .textFieldStyle(.roundedBorder)
                                if !memberError.isEmpty {
                                    Text(memberError)
                                        .foregroundColor(.errorColor)
                                        .font(.caption)
                                }
                                HStack {
                                    Button("Annuller", role: .cancel) {
                                        showAddMember = false
                                        addMemberEmail = ""
                                        memberError = ""
                                    }
                                    Spacer()
                                    Button("Tilføj") {
                                        addMemberToTeam()
                                    }
                                    .disabled(addMemberEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                                }
                            }
                            .padding()
                        }
                    }
                    .sheet(isPresented: $showPins) {
                        VStack(spacing: 16) {
                            Text("Pinnede beskeder")
                                .font(.title2)
                            ScrollView {
                                VStack(alignment: .leading, spacing: 8) {
                                    ForEach(messages.filter { isPinned($0) }) { msg in
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(memberEmails[msg.userId] ?? msg.userId)
                                                .font(.caption)
                                                .foregroundColor(.secondaryTextColor)
                                            Text(msg.text)
                                                .padding(8)
                                                .background(Color.highlightBackground)
                                                .cornerRadius(8)
                                        }
                                    }
                                }
                            }
                            Button("Luk", role: .cancel) { showPins = false }
                        }
                        .padding()
                    }
                } else {
                    VStack {
                        HStack {
                            Text("Holdbeskeder")
                                .font(.largeTitle)
                            Spacer()
                            Button(action: { showCreateTeam = true }) {
                                Image(systemName: "plus")
                                Text("Nyt hold")
                            }
                        }
                        .padding([.top, .horizontal])
                        if isLoadingTeams {
                            Spacer()
                            ProgressView("Indlæser hold...")
                            Spacer()
                        } else if teams.isEmpty {
                            Spacer()
                            VStack(spacing: 16) {
                                Image(systemName: "person.3.sequence.fill")
                                    .resizable()
                                    .frame(width: 64, height: 48)
                                    .foregroundColor(.accentColor)
                                Text("Ingen hold fundet")
                                    .font(.title2)
                                    .foregroundColor(.secondaryTextColor)
                                Text("Opret et nyt hold for at komme i gang.")
                                    .font(.bodyText)
                                    .foregroundColor(.secondaryTextColor)
                            }
                            Spacer()
                        } else {
                            ScrollView {
                                VStack(spacing: 18) {
                                    ForEach(teams) { team in
                                        Button(action: { selectTeam(team) }) {
                                            HStack(alignment: .center, spacing: 14) {
                                                ZStack {
                                                    Circle()
                                                        .fill(Color.accentColor.opacity(0.18))
                                                        .frame(width: 48, height: 48)
                                                    Text(String(team.name.prefix(1)).uppercased())
                                                        .font(.title1)
                                                        .foregroundColor(.accentColor)
                                                }
                                                VStack(alignment: .leading, spacing: 4) {
                                                    HStack(spacing: 8) {
                                                        Text(team.name)
                                                            .font(.headline)
                                                            .foregroundColor(.textColor)
                                                        if team.createdBy == Auth.auth().currentUser?.uid {
                                                            Text("(Ejer)")
                                                                .font(.caption)
                                                                .foregroundColor(.accentColor)
                                                        }
                                                        HStack(spacing: 2) {
                                                            Image(systemName: "person.2.fill")
                                                                .font(.caption2)
                                                            Text("\(team.members.count)")
                                                                .font(.caption2)
                                                        }
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Color.inputBackground)
                                                        .cornerRadius(8)
                                                    }
                                                    if let lastMsg = lastMessage(for: team) {
                                                        Text(lastMsg)
                                                            .font(.subheadline)
                                                            .foregroundColor(.secondaryTextColor)
                                                            .lineLimit(1)
                                                    }
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .foregroundColor(.borderColor)
                                            }
                                            .padding(16)
                                            .background(
                                                RoundedRectangle(cornerRadius: 18)
                                                    .fill(Color.secondaryBackground)
                                                    .shadow(color: Color.borderColor, radius: 4, x: 0, y: 2)
                                                    .overlay(
                                                        RoundedRectangle(cornerRadius: 18)
                                                            .stroke(selectedTeam?.id == team.id ? Color.accentColor : Color.clear, lineWidth: 2)
                                                    )
                                            )
                                        }
                                        .buttonStyle(.plain)
                                        .animation(.easeInOut, value: selectedTeam?.id == team.id)
                                    }
                                }
                                .padding(.horizontal, 16)
                                .padding(.top, 8)
                            }
                        }
                    }
                    .sheet(isPresented: $showCreateTeam) {
                        VStack(spacing: 16) {
                            Text("Opret nyt hold")
                                .font(.title2)
                            TextField("Holdnavn", text: $newTeamName)
                                .textFieldStyle(.roundedBorder)
                            TextField("Medlemmer (emails, komma adskilt)", text: $newTeamMembers)
                                .textFieldStyle(.roundedBorder)
                            if !createError.isEmpty {
                                Text(createError)
                                    .foregroundColor(.errorColor)
                                    .font(.caption)
                            }
                            HStack {
                                Button("Annuller", role: .cancel) {
                                    showCreateTeam = false
                                    newTeamName = ""
                                    newTeamMembers = ""
                                    createError = ""
                                }
                                Spacer()
                                Button("Opret") {
                                    createTeam()
                                }
                                .disabled(newTeamName.trimmingCharacters(in: .whitespaces).isEmpty)
                            }
                        }
                        .padding()
                    }
                }
            }
            .animation(.easeInOut, value: selectedTeam)
            .gesture(DragGesture().onEnded { value in
                if value.translation.width > 80 {
                    withAnimation(.easeInOut) { selectedTeam = nil }
                }
            })
        }
        .onAppear(perform: fetchTeams)
    }

    private func fetchTeams() {
        print("[TeamMessagesView] fetchTeams called")
        isLoadingTeams = true
        guard let uid = Auth.auth().currentUser?.uid else { print("[TeamMessagesView] Not logged in"); isLoadingTeams = false; return }
        print("[TeamMessagesView] Fetching teams for uid: \(uid)")
        db.collection("teams").whereField("members", arrayContains: uid).getDocuments { snapshot, error in
            defer { isLoadingTeams = false }
            if let error = error {
                print("[TeamMessagesView] Firestore error: \(error.localizedDescription)")
                self.teams = []
                return
            }
            guard let docs = snapshot?.documents else {
                print("[TeamMessagesView] No documents returned")
                self.teams = []
                return
            }
            self.teams = docs.compactMap { doc in
                try? doc.data(as: Team.self)
            }
            print("[TeamMessagesView] Loaded \(self.teams.count) teams")
            if self.teams.isEmpty {
                print("[TeamMessagesView] No teams found for user")
            }
            let allUids = Set(self.teams.flatMap { $0.members })
            if !allUids.isEmpty {
                db.collection("users").whereField(FieldPath.documentID(), in: Array(allUids.prefix(10))).getDocuments { snap, err in
                    if let docs = snap?.documents {
                        var emails: [String: String] = [:]
                        for doc in docs {
                            let email = (doc.data()["email"] as? String) ?? "(ukendt)"
                            emails[doc.documentID] = email
                        }
                        self.memberEmails = emails
                        print("[TeamMessagesView] Loaded emails for \(emails.count) members")
                    } else {
                        print("[TeamMessagesView] Could not load member emails")
                    }
                }
            }
        }
    }

    private func selectTeam(_ team: Team) {
        selectedTeam = team
        fetchMessages(for: team)
        let uids = team.members
        if !uids.isEmpty {
            db.collection("users").whereField(FieldPath.documentID(), in: Array(uids.prefix(10))).getDocuments { snap, err in
                if let docs = snap?.documents {
                    var emails: [String: String] = [:]
                    for doc in docs {
                        let email = (doc.data()["email"] as? String) ?? "(ukendt)"
                        emails[doc.documentID] = email
                    }
                    self.memberEmails = emails
                }
            }
        }
    }

    private func fetchMessages(for team: Team) {
        db.collection("teams").document(team.id).collection("messages").order(by: "timestamp", descending: false).getDocuments { snapshot, error in
            guard let docs = snapshot?.documents, error == nil else { return }
            self.messages = docs.compactMap { doc in
                try? doc.data(as: Message.self)
            }
        }
    }

    private func createTeam() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let name = newTeamName.trimmingCharacters(in: .whitespaces)
        let emails = newTeamMembers.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        if name.isEmpty {
            createError = "Holdnavn kræves."
            return
        }
        var memberUids: [String] = [uid]
        if !emails.isEmpty {
            db.collection("users").whereField("email", in: emails).getDocuments { snap, err in
                if let docs = snap?.documents {
                    let foundUids = docs.map { $0.documentID }
                    memberUids.append(contentsOf: foundUids)
                }
                actuallyCreateTeam(with: memberUids, name: name, creator: uid)
            }
        } else {
            actuallyCreateTeam(with: memberUids, name: name, creator: uid)
        }
    }

    private func actuallyCreateTeam(with memberUids: [String], name: String, creator: String) {
        let teamRef = db.collection("teams").document()
        let team = Team(id: teamRef.documentID, name: name, createdBy: creator, members: Array(Set(memberUids)), createdAt: Timestamp(date: Date()))
        do {
            try teamRef.setData(from: team) { err in
                if let err = err {
                    createError = "Fejl: \(err.localizedDescription)"
                } else {
                    showCreateTeam = false
                    newTeamName = ""
                    newTeamMembers = ""
                    createError = ""
                    fetchTeams()
                }
            }
        } catch {
            createError = "Fejl ved oprettelse af hold."
        }
    }

    private func isPinned(_ msg: Message) -> Bool {
        return msg.translationsByUser?["pinned"] == "true"
    }

    private func togglePin(for msg: Message, in team: Team) {
        guard let msgId = msg.id as String?, let teamId = team.id as String? else { return }
        let ref = db.collection("teams").document(teamId).collection("messages").document(msgId)
        let newPinned = !(isPinned(msg))
        var updated = msg.translationsByUser ?? [:]
        updated["pinned"] = newPinned ? "true" : nil
        ref.updateData(["translationsByUser": updated]) { err in
            if err == nil {
                if let idx = self.messages.firstIndex(where: { $0.id == msgId }) {
                    self.messages[idx].translationsByUser = updated
                }
            }
        }
    }

    private func addMemberToTeam() {
        guard let team = selectedTeam, let creator = Auth.auth().currentUser?.uid, team.createdBy == creator else { return }
        let email = addMemberEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if email.isEmpty { memberError = "Email kræves."; return }
        db.collection("users").whereField("email", isEqualTo: email).limit(to: 1).getDocuments { snap, err in
            if let doc = snap?.documents.first {
                let uid = doc.documentID
                if team.members.contains(uid) {
                    memberError = "Medlemmet er allerede i holdet."
                    return
                }
                let newMembers = team.members + [uid]
                db.collection("teams").document(team.id).updateData(["members": newMembers]) { error in
                    if let error = error {
                        memberError = "Fejl: \(error.localizedDescription)"
                    } else {
                        showAddMember = false
                        addMemberEmail = ""
                        memberError = ""
                        if let idx = self.teams.firstIndex(where: { $0.id == team.id }) {
                            self.teams[idx].members = newMembers
                        }
                        self.selectedTeam?.members = newMembers
                        self.memberEmails[uid] = (doc.data()["email"] as? String) ?? "(ukendt)"
                    }
                }
            } else {
                memberError = "Bruger ikke fundet."
            }
        }
    }

    private func removeMember(_ uid: String, from team: Team) {
        guard let creator = Auth.auth().currentUser?.uid, team.createdBy == creator, uid != creator else { return }
        let newMembers = team.members.filter { $0 != uid }
        db.collection("teams").document(team.id).updateData(["members": newMembers]) { error in
            if let error = error {
                memberError = "Fejl: \(error.localizedDescription)"
            } else {
                if let idx = self.teams.firstIndex(where: { $0.id == team.id }) {
                    self.teams[idx].members = newMembers
                }
                self.selectedTeam?.members = newMembers
                self.memberEmails.removeValue(forKey: uid)
            }
        }
    }

    private func sendMessage(to team: Team) {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        let text = messageInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let msgRef = db.collection("teams").document(team.id).collection("messages").document()
        let message = Message(
            id: msgRef.documentID,
            text: text,
            translationsByUser: [:],
            userId: uid,
            timestamp: Timestamp(date: Date()),
            language: Locale.current.language.languageCode?.identifier ?? "da",
            readBy: nil
        )
        do {
            try msgRef.setData(from: message) { err in
                if err == nil {
                    self.messageInput = ""
                    fetchMessages(for: team)
                }
            }
        } catch {
            // Optionally handle error
        }
    }

    private func lastMessage(for team: Team) -> String? {
        let teamMessages = messages.filter { $0.userId != "" && $0.language != nil }
        let last = teamMessages.last { $0.userId != "" }
        return last?.text
    }

    private func formattedTime(_ ts: Timestamp) -> String {
        let date = ts.dateValue()
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }
    private func deleteMessage(_ msg: Message, from team: Team) {
        db.collection("teams").document(team.id).collection("messages").document(msg.id).delete { _ in
            fetchMessages(for: team)
        }
    }
}

private struct MessageListView: View {
    let messages: [Message]
    let memberEmails: [String: String]
    let selectedTeam: Team
    let onPin: (Message) -> Void
    let onCopy: (Message) -> Void
    let onDelete: (Message) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(messages) { msg in
                let isMe = msg.userId == Auth.auth().currentUser?.uid
                HStack(alignment: .bottom, spacing: 8) {
                    if !isMe {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.18))
                                .frame(width: 32, height: 32)
                            Text((memberEmails[msg.userId]?.prefix(1).uppercased() ?? "?"))
                                .font(.headline)
                                .foregroundColor(.accentColor)
                        }
                    } else { Spacer(minLength: 0) }
                    VStack(alignment: isMe ? .trailing : .leading, spacing: 2) {
                        Text(memberEmails[msg.userId] ?? msg.userId)
                            .font(.caption)
                            .foregroundColor(.secondaryTextColor)
                        Text(msg.text)
                            .font(.bodyText)
                            .foregroundColor(isMe ? .white : .textColor)
                            .padding(12)
                            .background(isMe ? Color.accentColor : Color.secondaryBackground)
                            .cornerRadius(16)
                            .shadow(color: isMe ? Color.accentColor.opacity(0.15) : Color.clear, radius: 2, x: 0, y: 1)
                            .contextMenu {
                                Button(msg.translationsByUser?["pinned"] == "true" ? "Fjern pin" : "Pin besked") {
                                    onPin(msg)
                                }
                                Button("Kopier") {
                                    onCopy(msg)
                                }
                                if isMe {
                                    Button(role: .destructive) {
                                        onDelete(msg)
                                    } label: {
                                        Text("Slet besked")
                                    }
                                }
                            }
                            .transition(.move(edge: isMe ? .trailing : .leading).combined(with: .opacity))
                            .animation(.easeInOut, value: messages.count)
                        Text(formattedTime(msg.timestamp))
                            .font(.footNote)
                            .foregroundColor(.secondaryTextColor)
                    }
                    if isMe {
                        ZStack {
                            Circle()
                                .fill(Color.accentColor.opacity(0.18))
                                .frame(width: 32, height: 32)
                            Text((memberEmails[msg.userId]?.prefix(1).uppercased() ?? "?"))
                                .font(.headline)
                                .foregroundColor(.accentColor)
                        }
                    } else { Spacer(minLength: 0) }
                }
                .id(msg.id)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
    }
    private func formattedTime(_ ts: Timestamp) -> String {
        let date = ts.dateValue()
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
}
