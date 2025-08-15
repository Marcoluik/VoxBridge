//
//  ContentView.swift
//  VoxBridge
//
//  Created by Marco Kotzebue on 11/08/2025.
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore
import UIKit // For haptics

struct ContentView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var isLoggedIn = false
    private var isRunningInPreview: Bool { ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" }
    @State private var showForm = false
    
    
    var body: some View {
        Group {
            if isLoggedIn {
                TabView {
                    NavigationStack { UsersListView() }
                        .tabItem {
                            Label("Brugere", systemImage: "person.2.fill")
                        }
                    NavigationStack { TeamMessagesView() }
                        .tabItem {
                            Label("Holdbeskeder", systemImage: "person.3.sequence.fill")
                        }
                    NavigationStack { NotesView() }
                        .tabItem {
                            Label("Noter", systemImage: "note.text")
                        }
                }
            } else {
                content 
            }
        }
    }
    
    var content: some View {
        ZStack {
            Color.primaryBackground
                .ignoresSafeArea()
            Circle()
                .scale(1.7)
                .foregroundColor(.secondaryBackground.opacity(0.15))
            Circle()
                .scale(1.35)
                .foregroundColor(.secondaryBackground)
            
            VStack(spacing: 16) {
                Text("Welcome!")
                    .font(.largeTitle)
                TextField("Email", text: $email)
                    .textFieldStyle(.plain)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.inputBackground)
                    )
                    
                SecureField("Password", text: $password)
                    .textFieldStyle(.plain)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.inputBackground)
                    )
                    
                
                Button {
                    // Sign in
                    login()
                } label: {
                    Text("Sign in")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous) .fill(Color.accentColor))
                }
                .padding(.top, 8)
                Button {
                    // Signup
                    register()
                } label: {
                    Text("Har du ikke en profil?")
                        .font(.bodyText)
                        .foregroundColor(.accentColor)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        
                }
                
                
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: 420)
            .opacity(showForm ? 1 : 0) // Animate opacity
            .offset(y: showForm ? 0 : 50) // Animate vertical offset
            .onAppear {
                if !isRunningInPreview {
                    Auth.auth().addStateDidChangeListener { auth, user in
                        isLoggedIn = (user != nil)
                    }
                }
                withAnimation(.easeOut(duration: 0.5)) { // Animate form appearance
                    showForm = true
                }
            }
        }
        .ignoresSafeArea()
    }
    func login() {
        Auth.auth().signIn(withEmail: email, password: password) { result, error in
            if error != nil {
                print(error!.localizedDescription)
                
            }
            else {
                print("Successfully logged in")
                self.ensureUserProfile()
            }
        }
    }
    
    func register() {
        Auth.auth().createUser(withEmail: email, password: password) { result, error in
            if let error = error {
                print(error.localizedDescription)
                return
            }
            self.ensureUserProfile()
        }
    }

    private func ensureUserProfile() {
        guard let user = Auth.auth().currentUser else { return }
        let db = Firestore.firestore()
        var data: [String: Any] = [
            "preferredLanguage": Locale.current.language.languageCode?.identifier ?? "en"
        ]
        if let email = user.email { data["email"] = email }
        db.collection("users").document(user.uid).setData(data, merge: true)
    }

}

struct ChatInputBar: View {
    @Binding var text: String
    var isSending: Bool = false
    var isListening: Bool = false
    var onSend: () -> Void
    var onMic: (() -> Void)? = nil
    var transcribedText: String? = nil
    var body: some View {
        VStack(spacing: 0) {
            Divider().background(Color.borderColor)
            HStack(spacing: 8) {
                if let onMic = onMic {
                    Button(action: onMic) {
                        Image(systemName: isListening ? "mic.circle.fill" : "mic.circle")
                            .foregroundColor(isListening ? .red : .accentColor)
                            .font(.system(size: 26))
                            .scaleEffect(isListening ? 1.2 : 1.0)
                            .animation(.spring(), value: isListening)
                    }
                }
                TextField("Type a message", text: $text)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.inputBackground)
                            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.borderColor, lineWidth: 1))
                    )
                Button(action: onSend) {
                    if isSending {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 26))
                            .foregroundColor(.accentColor)
                    }
                }
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            if isListening, let t = transcribedText, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundColor(.secondaryTextColor)
                    Text(t)
                        .lineLimit(1)
                        .font(.caption2)
                        .foregroundColor(.secondaryTextColor)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
                .transition(.opacity)
            }
        }
    }
}

#Preview {
    ContentView()
}

extension View {
    func placeholder<Content: View>(
        when shouldShow: Bool,
        alignment: Alignment = .leading,
        @ViewBuilder placeholder: () -> Content) -> some View {

        ZStack(alignment: alignment) {
            placeholder().opacity(shouldShow ? 1 : 0)
            self
        }
    }
}
