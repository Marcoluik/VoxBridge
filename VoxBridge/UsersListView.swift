//
//  UsersListView.swift
//  VoxBridge
//
//  Created by Assistant on 13/08/2025.
//

import SwiftUI
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions

struct UserProfile: Identifiable {
    let id: String
    let email: String
    let preferredLanguage: String
    let displayName: String?
}

struct UsersListView: View {
    @State private var users: [UserProfile] = []
    @State private var isLoading: Bool = true
    @State private var navigationTarget: String?
    @State private var isNavigating: Bool = false
    @State private var isShowingAdd: Bool = false
    @State private var addEmail: String = ""
    @State private var incomingRequests: [UserProfile] = []
    @State private var outgoingRequests: [UserProfile] = []
    @State private var bannerText: String = ""
    @State private var isShowingBanner: Bool = false
    @State private var showContent = false
    @State private var latestMessagePreviews: [String: String] = [:]

    private let db = Firestore.firestore()
    private let functions = Functions.functions()

    var body: some View {
        ZStack {
            Color.primaryBackground.ignoresSafeArea()
            ScrollView {
                LazyVStack(spacing: 16) {
                    if isLoading {
                        ProgressView()
                            .padding()
                    }
                    if !incomingRequests.isEmpty {
                        Text("Requests")
                            .font(.title3)
                            .foregroundColor(.textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)

                        ForEach(incomingRequests) { requester in
                            HStack {
                                avatarView(for: requester)
                                VStack(alignment: .leading) {
                                    Text(displayLabel(for: requester))
                                        .font(.bodyText)
                                        .foregroundColor(.textColor)
                                    Text(requester.email)
                                        .font(.caption)
                                        .foregroundColor(.secondaryTextColor)
                                }
                                Spacer()
                                Button("Accept") { acceptRequest(from: requester.id) }
                                    .font(.subheadline)
                                    .foregroundColor(.white)
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 12)
                                    .background(Capsule().fill(Color.accentColor))
                                Button("Decline", role: .destructive) { declineRequest(from: requester.id) }
                                    .font(.subheadline)
                                    .foregroundColor(.red)
                                    .padding(.vertical, 8)
                                    .padding(.horizontal, 12)
                                    .background(Capsule().stroke(Color.red, lineWidth: 1))
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondaryBackground))
                            .padding(.horizontal)
                        }
                    }
                    if !outgoingRequests.isEmpty {
                        Text("Pending")
                            .font(.title3)
                            .foregroundColor(.textColor)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal)

                        ForEach(outgoingRequests) { pending in
                            HStack {
                                avatarView(for: pending)
                                VStack(alignment: .leading) {
                                    Text(displayLabel(for: pending))
                                        .font(.bodyText)
                                        .foregroundColor(.textColor)
                                    Text(pending.email)
                                        .font(.caption)
                                        .foregroundColor(.secondaryTextColor)
                                }
                                Spacer()
                                Text("Requested")
                                    .font(.subheadline)
                                    .foregroundColor(.secondaryTextColor)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.secondaryBackground))
                            .padding(.horizontal)
                        }
                    }
                    if !users.isEmpty {
                        // Only show contacts section header if there are actual contacts and not just requests
                        if !incomingRequests.isEmpty || !outgoingRequests.isEmpty { // If there are requests, show Contacts title below them
                            Text("Contacts")
                                .font(.title3)
                                .foregroundColor(.textColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal)
                        }
                    }
                    ForEach(users) { user in
                        Button {
                            startCall(with: user.id)
                        } label: {
                            HStack(alignment: .center, spacing: 14) {
                                avatarView(for: user)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(displayLabel(for: user))
                                        .font(.headline)
                                        .foregroundColor(.textColor)
                                    Text(user.email)
                                        .font(.caption)
                                        .foregroundColor(.secondaryTextColor)
                                    if let preview = latestMessagePreviews[user.id], !preview.isEmpty {
                                        Text(preview)
                                            .font(.subheadline)
                                            .foregroundColor(.secondaryTextColor)
                                            .lineLimit(1)
                                    }
                                }
                                Spacer()
                                Text(user.preferredLanguage.uppercased())
                                    .foregroundColor(.secondaryTextColor)
                                    .font(.subheadline)
                            }
                            .padding(16)
                            .background(
                                RoundedRectangle(cornerRadius: 18)
                                    .fill(Color.secondaryBackground)
                                    .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
                            )
                        }
                        .contextMenu {
                            Button {
                                startCall(with: user.id)
                            } label: {
                                Label("Chat", systemImage: "message")
                            }
                            Button {
                                startWalkieTalkie(with: user.id)
                            } label: {
                                Label("Walkie-Talkie", systemImage: "dot.radiowaves.left.and.right")
                            }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { deleteContact(user.id) } label: { Label("Delete", systemImage: "trash") }
                        }
                    }
                }
                .padding(.vertical)
                .opacity(showContent ? 1 : 0)
                .offset(y: showContent ? 0 : 50)
            }
        }
        .navigationTitle("Select contact")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Contacts")
                    .font(.headline)
                    .foregroundColor(.textColor)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                NavigationLink(destination: ProfileView()) {
                    Image(systemName: "person.crop.circle.fill")
                        .foregroundColor(.accentColor)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    isShowingAdd = true
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .foregroundColor(.accentColor)
                }
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) {
                showContent = true
            }
            fetchAll()
            observeIncomingRequests()
            fetchLatestMessagePreviews()
        }
        .navigationDestination(isPresented: $isNavigating) {
            if let channelId = navigationTarget { ListView(channelId: channelId) }
        }
        .navigationDestination(isPresented: $isWalkieNavigating) {
            if let id = walkieTarget { WalkieTalkieView(channelId: id) }
        }
        .alert("Add contact", isPresented: $isShowingAdd) {
            TextField("Email", text: $addEmail)
            Button("Cancel", role: .cancel) { addEmail = "" }
            Button("Add") { addContactByEmail(addEmail) }
        } message: {
            Text("Enter the email of the person you want to add")
        }
        .overlay(alignment: .top) {
            if isShowingBanner {
                Text(bannerText)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12).fill(Color.accentColor.opacity(0.9))
                    )
                    .foregroundColor(.white)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
    }

    private func fetchUsers() {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }
        // Contacts live under users/{uid}/contacts/{contactUid}
        db.collection("users").document(currentUid).collection("contacts").getDocuments { snapshot, error in
            isLoading = false
            guard let docs = snapshot?.documents, error == nil else { return }
            let contactUids = docs.map { $0.documentID }
            if contactUids.isEmpty { self.users = []; return }
            db.collection("users").whereField(FieldPath.documentID(), in: Array(contactUids.prefix(10))).getDocuments { usersSnap, err in
                guard let udocs = usersSnap?.documents, err == nil else { return }
                self.users = udocs.map { doc in
                    let data = doc.data()
                    let email = (data["email"] as? String) ?? "(no email)"
                    let lang = (data["preferredLanguage"] as? String) ?? "en"
                    let name = data["displayName"] as? String
                    return UserProfile(id: doc.documentID, email: email, preferredLanguage: lang, displayName: name)
                }.sorted { $0.email.lowercased() < $1.email.lowercased() }
            }
        }
    }

    private func fetchIncomingRequests() {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(currentUid).collection("contactRequests").getDocuments { snapshot, error in
            guard let docs = snapshot?.documents, error == nil else { return }
            let requesterUids = docs.map { $0.documentID }
            if requesterUids.isEmpty { self.incomingRequests = []; return }
            db.collection("users").whereField(FieldPath.documentID(), in: Array(requesterUids.prefix(10))).getDocuments { usersSnap, err in
                guard let udocs = usersSnap?.documents, err == nil else { return }
                self.incomingRequests = udocs.map { doc in
                    let data = doc.data()
                    let email = (data["email"] as? String) ?? "(no email)"
                    let lang = (data["preferredLanguage"] as? String) ?? "en"
                    let name = data["displayName"] as? String
                    return UserProfile(id: doc.documentID, email: email, preferredLanguage: lang, displayName: name)
                }.sorted { $0.email.lowercased() < $1.email.lowercased() }
            }
        }
    }

    private func fetchOutgoingRequests() {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(currentUid).collection("outgoingRequests").getDocuments { snapshot, error in
            guard let docs = snapshot?.documents, error == nil else { return }
            let pendingUids = docs.map { $0.documentID }
            if pendingUids.isEmpty { self.outgoingRequests = []; return }
            db.collection("users").whereField(FieldPath.documentID(), in: Array(pendingUids.prefix(10))).getDocuments { usersSnap, err in
                guard let udocs = usersSnap?.documents, err == nil else { return }
                self.outgoingRequests = udocs.map { doc in
                    let data = doc.data()
                    let email = (data["email"] as? String) ?? "(no email)"
                    let lang = (data["preferredLanguage"] as? String) ?? "en"
                    let name = data["displayName"] as? String
                    return UserProfile(id: doc.documentID, email: email, preferredLanguage: lang, displayName: name)
                }.sorted { $0.email.lowercased() < $1.email.lowercased() }
            }
        }
    }

    private func fetchAll() {
        fetchUsers()
        fetchIncomingRequests()
        fetchOutgoingRequests()
    }

    private func startCall(with otherUid: String) {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        let pair = [myUid, otherUid].sorted()
        let channelId = pair.joined(separator: "_")

        let channelRef = db.collection("channels").document(channelId)
        channelRef.setData([
            "participants": pair,
            "createdAt": FieldValue.serverTimestamp()
        ], merge: true) { error in
            if error == nil {
                navigationTarget = channelId
                isNavigating = true
            }
        }
    }

    @State private var walkieTarget: String? = nil
    @State private var isWalkieNavigating: Bool = false
    private func startWalkieTalkie(with otherUid: String) {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        let pair = [myUid, otherUid].sorted()
        let channelId = pair.joined(separator: "_")
        let channelRef = db.collection("channels").document(channelId)
        channelRef.setData([
            "participants": pair,
            "createdAt": FieldValue.serverTimestamp()
        ], merge: true) { error in
            if error == nil {
                walkieTarget = channelId
                isWalkieNavigating = true
            }
        }
    }

    private func addContactByEmail(_ email: String) {
        let emailTrimmed = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !emailTrimmed.isEmpty, let myUid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").whereField("email", isEqualTo: emailTrimmed).limit(to: 1).getDocuments { snapshot, error in
            if let doc = snapshot?.documents.first {
                let contactUid = doc.documentID
                guard contactUid != myUid else { addEmail = ""; return }
                // Prevent duplicates
                let myContacts = db.collection("users").document(myUid).collection("contacts")
                myContacts.document(contactUid).getDocument { existing, _ in
                    if existing?.exists == true { addEmail = ""; return }
                    // Also prevent duplicate outgoing requests
                    db.collection("users").document(myUid).collection("outgoingRequests").document(contactUid).getDocument { pending, _ in
                        if pending?.exists == true { addEmail = ""; return }
                        // If they already requested me, auto-accept
                        db.collection("users").document(myUid).collection("contactRequests").document(contactUid).getDocument { incoming, _ in
                            if incoming?.exists == true { acceptRequest(from: contactUid); addEmail = ""; return }
                        // Create request: recipient gets incoming request, requester gets outgoing
                        let myOutgoing = db.collection("users").document(myUid).collection("outgoingRequests").document(contactUid)
                        let theirIncoming = db.collection("users").document(contactUid).collection("contactRequests").document(myUid)
                        let payload: [String: Any] = ["requestedAt": FieldValue.serverTimestamp()]
                        myOutgoing.setData(payload)
                        theirIncoming.setData(payload) { _ in
                            addEmail = ""
                            fetchAll()
                            // Push notify recipient
                            let data: [String: Any] = ["recipientUid": contactUid, "requesterUid": myUid]
                            functions.httpsCallable("notifyContactRequest").call(data) { _, _ in }
                        }
                        }
                    }
                }
            }
        }
    }

    private func acceptRequest(from requesterUid: String) {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        let myContacts = db.collection("users").document(myUid).collection("contacts")
        let requesterContacts = db.collection("users").document(requesterUid).collection("contacts")
        let myIncoming = db.collection("users").document(myUid).collection("contactRequests").document(requesterUid)
        let theirOutgoing = db.collection("users").document(requesterUid).collection("outgoingRequests").document(myUid)
        let payload: [String: Any] = ["addedAt": FieldValue.serverTimestamp()]
        myContacts.document(requesterUid).setData(payload)
        requesterContacts.document(myUid).setData(payload) { _ in
            myIncoming.delete()
            theirOutgoing.delete()
            fetchAll()
        }
    }

    private func declineRequest(from requesterUid: String) {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        let myIncoming = db.collection("users").document(myUid).collection("contactRequests").document(requesterUid)
        let theirOutgoing = db.collection("users").document(requesterUid).collection("outgoingRequests").document(myUid)
        myIncoming.delete()
        theirOutgoing.delete { _ in fetchAll() }
    }

    private func deleteContact(_ contactUid: String) {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(myUid).collection("contacts").document(contactUid).delete { _ in
            fetchUsers()
        }
    }

    private func avatarView(for user: UserProfile) -> some View {
        let label = (user.displayName?.first.map(String.init)) ?? user.email.first.map(String.init) ?? "?"
        return ZStack {
            Circle().fill(Color.accentColor.opacity(0.2))
            Text(label.uppercased()).font(.headline).foregroundColor(.accentColor)
        }
        .frame(width: 36, height: 36)
    }

    private func displayLabel(for user: UserProfile) -> String {
        if let name = user.displayName, !name.trimmingCharacters(in: .whitespaces).isEmpty { return name }
        return user.email
    }

    private func observeIncomingRequests() {
        guard let currentUid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(currentUid).collection("contactRequests")
            .addSnapshotListener { snapshot, _ in
                guard let changes = snapshot?.documentChanges else { return }
                for change in changes where change.type == .added {
                    let requesterUid = change.document.documentID
                    db.collection("users").document(requesterUid).getDocument { snap, _ in
                        let email = (snap?.data()? ["email"] as? String) ?? "Someone"
                        showBanner("New contact request from \(email)")
                    }
                }
            }
    }

    private func showBanner(_ text: String) {
        bannerText = text
        withAnimation { isShowingBanner = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            withAnimation { isShowingBanner = false }
        }
    }

    private func fetchLatestMessagePreviews() {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        for user in users {
            let pair = [myUid, user.id].sorted()
            let channelId = pair.joined(separator: "_")
            db.collection("channels").document(channelId).collection("messages")
                .order(by: "timestamp", descending: true)
                .limit(to: 1)
                .getDocuments { snapshot, error in
                    guard let doc = snapshot?.documents.first, error == nil else { return }
                    let data = doc.data()
                    if let text = data["text"] as? String, !text.isEmpty {
                        // Show first 8 words or 48 chars
                        let words = text.split(separator: " ").prefix(8).joined(separator: " ")
                        let preview = words.count > 48 ? String(words.prefix(48)) + "…" : words
                        DispatchQueue.main.async {
                            latestMessagePreviews[user.id] = preview
                        }
                    }
                }
        }
    }
}

#Preview {
    NavigationStack { UsersListView() }
}

