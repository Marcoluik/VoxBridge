//
//  ProfileView.swift
//  VoxBridge
//
//  Created by Assistant on 13/08/2025.
//

import SwiftUI
import FirebaseAuth
import FirebaseFirestore

struct ProfileView: View {
    @State private var email: String = ""
    @State private var preferredLanguage: String = Locale.preferredLanguages.first ?? "en-US"
    @State private var displayName: String = ""
    @State private var isSaving: Bool = false
    @State private var saveMessage: String = ""
    @State private var showForm = false

    private let db = Firestore.firestore()

    private let supportedLanguagesBase: [(code: String, name: String)] = [
        ("en-US", "English (US)"),
        ("en-GB", "English (UK)"),
        ("da-DK", "Danish (Denmark)"),
        ("de-DE", "German (Germany)"),
        ("es-ES", "Spanish (Spain)"),
        ("fr-FR", "French (France)"),
        ("it-IT", "Italian (Italy)"),
        ("nl-NL", "Dutch (Netherlands)"),
        ("sv-SE", "Swedish (Sweden)"),
        ("nb-NO", "Norwegian Bokmål"),
        ("fi-FI", "Finnish (Finland)"),
        ("pt-BR", "Portuguese (Brazil)"),
        ("pt-PT", "Portuguese (Portugal)")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Section {
                    Text("Account")
                        .font(.title3)
                        .foregroundColor(.textColor)
                }
                .padding(.horizontal)

                VStack(spacing: 12) {
                    HStack {
                        Text("Email")
                            .font(.bodyText)
                            .foregroundColor(.textColor)
                        Spacer()
                        Text(email.isEmpty ? "-" : email)
                            .font(.bodyText)
                            .foregroundColor(.secondaryTextColor)
                    }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.inputBackground)
                    )

                    TextField("Display name", text: $displayName)
                        .textFieldStyle(.plain)
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color.inputBackground)
                        )
                        .foregroundColor(.textColor)
                }
                .padding(.horizontal)

                Section {
                    Text("Preferred language")
                        .font(.title3)
                        .foregroundColor(.textColor)
                }
                .padding(.horizontal)

                VStack {
                    Picker("Language", selection: $preferredLanguage) {
                        let options: [(code: String, name: String)] = {
                            if supportedLanguagesBase.contains(where: { $0.code == preferredLanguage }) {
                                return supportedLanguagesBase
                            } else {
                                // Include the current value so Picker selection is valid
                                let current = (preferredLanguage.isEmpty ? nil : (preferredLanguage, "Current: \(preferredLanguage)"))
                                return (current != nil) ? [current!] + supportedLanguagesBase : supportedLanguagesBase
                            }
                        }()
                        ForEach(options, id: \.code) { lang in
                            Text(lang.name)
                                .foregroundColor(.textColor)
                                .tag(lang.code)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.inputBackground)
                    )
                    .foregroundColor(.textColor)
                }
                .padding(.horizontal)

                if !saveMessage.isEmpty {
                    Text(saveMessage)
                        .font(.subheadline)
                        .foregroundColor(.secondaryTextColor)
                        .padding(.horizontal)
                }

                VStack(spacing: 12) {
                    Button {
                        save()
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous) .fill(Color.accentColor))
                    .disabled(isSaving)

                    Button(role: .destructive) {
                        signOut()
                    } label: {
                        Text("Sign out")
                    }
                    .font(.headline)
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous) .fill(Color.secondaryBackground))
                }
                .padding(.horizontal)
            }
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
            .background(Color.primaryBackground.ignoresSafeArea())
            .opacity(showForm ? 1 : 0) // Animate opacity
            .offset(y: showForm ? 0 : 50) // Animate vertical offset
        }
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Profile")
                    .font(.headline)
                    .foregroundColor(.textColor)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.5)) { // Animate form appearance
                showForm = true
            }
            load()
        }
    }

    private func load() {
        guard let user = Auth.auth().currentUser else { return }
        email = user.email ?? ""
        db.collection("users").document(user.uid).getDocument { snap, _ in
            if let lang = snap?.data()? ["preferredLanguage"] as? String, !lang.isEmpty {
                preferredLanguage = lang
            }
            if let name = snap?.data()? ["displayName"] as? String { displayName = name }
        }
    }

    private func save() {
        guard let user = Auth.auth().currentUser else { return }
        isSaving = true
        saveMessage = ""
        db.collection("users").document(user.uid).setData([
            "preferredLanguage": preferredLanguage,
            "email": (user.email ?? "").lowercased(),
            "displayName": displayName
        ], merge: true) { error in
            isSaving = false
            if let error = error {
                saveMessage = "Failed to save: \(error.localizedDescription)"
            } else {
                saveMessage = "Saved."
            }
        }
    }

    private func signOut() {
        do {
            try Auth.auth().signOut()
        } catch {
            saveMessage = "Sign out failed: \(error.localizedDescription)"
        }
    }
}

#Preview {
    NavigationStack { ProfileView() }
}

