//
//  ListView.swift
//  VoxBridge
//
//  Created by Marco Kotzebue on 12/08/2025.
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import Speech
import AVFoundation
import AVFAudio

struct ListView: View {
    let channelId: String
    @Environment(\.presentationMode) var presentationMode
    @State private var messages: [Message] = []
    @State private var inputText: String = ""
    @State private var isSending: Bool = false
    @State private var isListening: Bool = false
    @State private var preferredLanguage: String = Locale.preferredLanguages.first ?? "en-US"
    @State private var otherParticipantEmail: String = ""
    @State private var otherParticipantUid: String = ""
    @State private var autoPlayIncoming: Bool = false
    @State private var lastSpokenMessageId: String? = nil
    @StateObject private var transcriber = SpeechTranscriber()
    private var isRunningInPreview: Bool { ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" }

    private let db = Firestore.firestore()
    private let functions = Functions.functions(region: "us-central1")
    private let synthesizer = AVSpeechSynthesizer()
    
    var body: some View {
        NavigationStack {
            ZStack {
                Color.primaryBackground.ignoresSafeArea()
                VStack(spacing: 0) {
                    // Remove custom header here, start with Divider
                    Divider()
                    // Messages list
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(messages) { message in
                                    let isMe = message.userId == (Auth.auth().currentUser?.uid ?? "")
                                    HStack(alignment: .bottom, spacing: 10) {
                                        if !isMe {
                                            // Avatar for other participant (initial in colored circle)
                                            ZStack {
                                                Circle()
                                                    .fill(Color.accentColor.opacity(0.18))
                                                    .frame(width: 36, height: 36)
                                                Text(otherParticipantEmail.first.map { String($0).uppercased() } ?? "?")
                                                    .font(.headline)
                                                    .foregroundColor(.accentColor)
                                            }
                                        } else {
                                            Spacer(minLength: 0)
                                        }
                                        VStack(alignment: isMe ? .trailing : .leading, spacing: 6) {
                                            // Sender label
                                            if isMe {
                                                Text("You")
                                                    .font(.caption)
                                                    .foregroundColor(.secondaryTextColor)
                                            } else {
                                                Text(otherParticipantEmail.isEmpty ? "Them" : otherParticipantEmail)
                                                    .font(.caption)
                                                    .foregroundColor(.secondaryTextColor)
                                            }
                                            // Message bubble
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(message.text)
                                                    .font(.bodyText)
                                                if let uid = Auth.auth().currentUser?.uid,
                                                   let translated = message.translationsByUser?[uid],
                                                   !translated.isEmpty {
                                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                                        Text(translated)
                                                            .font(.subheadline)
                                                            .foregroundColor(isMe ? Color.white.opacity(0.9) : .textColor)
                                                        Button { speak(translated) } label: { Image(systemName: "speaker.wave.2.fill") }
                                                            .buttonStyle(.plain)
                                                            .foregroundColor(isMe ? .white : .accentColor)
                                                    }
                                                }
                                            }
                                            .padding(14)
                                            .background(isMe ? Color.accentColor : Color.secondaryBackground)
                                            .foregroundColor(isMe ? .white : .textColor)
                                            .cornerRadius(16)
                                            .shadow(color: isMe ? Color.accentColor.opacity(0.10) : Color.borderColor, radius: 2, x: 0, y: 1)
                                            // Timestamp and read status
                                            HStack(spacing: 6) {
                                                Text(formattedTime(message.timestamp))
                                                    .font(.caption2)
                                                    .foregroundColor(.secondaryTextColor)
                                                if isMe {
                                                    if let otherUid = (otherParticipantUid.isEmpty ? nil : otherParticipantUid),
                                                       let _ = message.readBy?[otherUid] {
                                                        Text("Read")
                                                            .font(.caption2)
                                                            .foregroundColor(.secondaryTextColor)
                                                    } else {
                                                        Text("Sent")
                                                            .font(.caption2)
                                                            .foregroundColor(.secondaryTextColor)
                                                    }
                                                }
                                            }
                                        }
                                        if isMe {
                                            // Avatar for self (optional, right side)
                                            ZStack {
                                                Circle()
                                                    .fill(Color.accentColor.opacity(0.18))
                                                    .frame(width: 36, height: 36)
                                                Text("Y")
                                                    .font(.headline)
                                                    .foregroundColor(.accentColor)
                                            }
                                        } else {
                                            Spacer(minLength: 0)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: isMe ? .trailing : .leading)
                                    .id(message.id)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 2)
                                    .transition(.opacity.combined(with: .slide))
                                }
                            }
                            .padding(.vertical, 8)
                        }
                        .onAppear {
                            // Auto-scroll to the newest message when view appears
                            if let newestId = messages.last?.id {
                                DispatchQueue.main.async {
                                    withAnimation { proxy.scrollTo(newestId, anchor: .bottom) }
                                }
                            }
                        }
                        .onChange(of: messages.last?.id) { _, newId in
                            // Auto-scroll to the newest message when new messages arrive
                            guard let target = newId else { return }
                            DispatchQueue.main.async {
                                withAnimation { proxy.scrollTo(target, anchor: .bottom) }
                            }
                        }
                    }

                    Divider()
                        .background(Color.borderColor)

                    HStack(spacing: 8) {
                        Button(action: toggleListening) {
                            Image(systemName: isListening ? "mic.circle.fill" : "mic.circle")
                                .foregroundColor(isListening ? .errorColor : .accentColor)
                                .font(.system(size: 26))
                                .scaleEffect(isListening ? 1.2 : 1.0) // Animation for mic button
                                .animation(.spring(), value: isListening)
                        }

                        TextField("Type a message", text: $inputText)
                            .textFieldStyle(.plain)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 14)
                            .background(
                                RoundedRectangle(cornerRadius: 20)
                                    .fill(Color.inputBackground)
                                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color.borderColor, lineWidth: 1))
                            )

                        Button(action: sendText) {
                            if isSending {
                                ProgressView()
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.system(size: 26))
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSending)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .onChange(of: transcriber.transcribedText) { _, newValue in
                        if isListening { inputText = newValue }
                    }

                    if isListening && !transcriber.transcribedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform")
                                .font(.caption)
                                .foregroundColor(.secondaryTextColor)
                            Text(transcriber.transcribedText)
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
            // Add slide-to-go-back gesture here, where presentationMode is in scope
            .gesture(DragGesture().onEnded { value in
                if value.translation.width > 80 {
                    presentationMode.wrappedValue.dismiss()
                }
            })
        }
        .navigationTitle(otherParticipantEmail.isEmpty ? "VoxBridge" : otherParticipantEmail)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(otherParticipantEmail.isEmpty ? "VoxBridge" : otherParticipantEmail)
                    .font(.headline)
                    .foregroundColor(.textColor)
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    autoPlayIncoming.toggle()
                } label: {
                    Image(systemName: autoPlayIncoming ? "speaker.wave.2.circle.fill" : "speaker.wave.2.circle")
                }
            }
        }
        .onAppear {
            if !isRunningInPreview {
                startListeningForMessages()
                transcriber.requestPermissions()
                ensureUserProfile()
                loadPreferredLanguage()
                loadOtherParticipantEmail()
            }
        }
        .onChange(of: messages.first?.id) { _, _ in
            guard autoPlayIncoming, let currentUid = Auth.auth().currentUser?.uid else { return }
            guard let newest = messages.first, newest.userId != currentUid else { return }
            if lastSpokenMessageId == newest.id { return }
            if let translated = newest.translationsByUser?[currentUid], !translated.isEmpty {
                lastSpokenMessageId = newest.id
                speak(translated)
            }
            // Mark as read when a new incoming message arrives
            markIncomingMessagesAsRead()
        }
    }

    private func startListeningForMessages() {
        db.collection("channels").document(channelId).collection("messages")
            .order(by: "timestamp", descending: true)
            .addSnapshotListener { snapshot, error in
                guard let documents = snapshot?.documents, error == nil else { return }
                self.messages = documents.compactMap { doc in
                    let data = doc.data()
                    guard let text = data["text"] as? String,
                          let userId = data["userId"] as? String,
                          let timestamp = data["timestamp"] as? Timestamp else { return nil }
                    var translations = data["translationsByUser"] as? [String: String]
                    if translations == nil {
                        var rebuilt: [String: String] = [:]
                        for (key, value) in data {
                            if key.hasPrefix("translationsByUser."), let s = value as? String {
                                let uid = String(key.dropFirst("translationsByUser.".count))
                                rebuilt[uid] = s
                            }
                        }
                        translations = rebuilt.isEmpty ? nil : rebuilt
                    }
                    var readBy = data["readBy"] as? [String: Timestamp]
                    if readBy == nil {
                        var rebuiltRead: [String: Timestamp] = [:]
                        for (key, value) in data {
                            if key.hasPrefix("readBy."), let ts = value as? Timestamp {
                                let uid = String(key.dropFirst("readBy.".count))
                                rebuiltRead[uid] = ts
                            }
                        }
                        readBy = rebuiltRead.isEmpty ? nil : rebuiltRead
                    }
                    let language = data["language"] as? String
                    let id = (data["id"] as? String) ?? doc.documentID
                    return Message(id: id, text: text, translationsByUser: translations, userId: userId, timestamp: timestamp, language: language, readBy: readBy)
                }
                // Mark any incoming messages as read
                markIncomingMessagesAsRead()
            }
    }

    private func sendText() {
        guard let userId = Auth.auth().currentUser?.uid else { return }
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isSending = true

        let base: [String: Any] = [
            "text": text,
            "userId": userId,
            "timestamp": Timestamp(date: Date()),
            "language": Locale.current.language.languageCode?.identifier ?? "en"
        ]

        // Write message first
        let ref = db.collection("channels").document(channelId).collection("messages").document()
        var payload = base
        payload["id"] = ref.documentID

        ref.setData(payload) { error in
            if let error = error {
                print("Failed to send: \(error.localizedDescription)")
                isSending = false
                return
            }

            // Call translation function to fan out per-user translations
            let data: [String: Any] = [
                "messageId": ref.documentID,
                "channelId": channelId
            ]

            functions.httpsCallable("translateMessage").call(data) { result, error in
                if let error = error {
                    print("[Functions] translateMessage error: \(error.localizedDescription)")
                } else {
                    print("[Functions] translateMessage result: \(String(describing: result?.data))")
                }
                // Read back the message to verify translations were written
                ref.getDocument(source: .server) { snap, _ in
                    let data = snap?.data()
                    let translatedMap = data? ["translationsByUser"]
                    print("[Firestore] message doc after translate (server): \(String(describing: data))")
                    print("[Firestore] translationsByUser after translate (server): \(String(describing: translatedMap))")
                }
                isSending = false
                inputText = ""
                 if isListening {
                    toggleListening() // stop after send
                }
            }
        }
    }

    private func toggleListening() {
        if isListening {
            transcriber.stopTranscribing()
            isListening = false
        } else {
            transcriber.startTranscribing(localeIdentifier: resolvedLocaleIdentifier())
            isListening = true
        }
    }
    private func ensureUserProfile() {
        guard let user = Auth.auth().currentUser else { return }
        let userRef = db.collection("users").document(user.uid)
        userRef.getDocument { snapshot, _ in
            var data: [String: Any] = [:]
            // Only set preferredLanguage if it's missing; don't overwrite user choice
            if let existing = snapshot?.data(), existing["preferredLanguage"] == nil {
                data["preferredLanguage"] = self.preferredLanguage
            }
            if let email = user.email { data["email"] = email }
            if !data.isEmpty { userRef.setData(data, merge: true) }
        }
    }

    private func loadPreferredLanguage() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(uid).getDocument { snap, _ in
            if let code = snap?.data()? ["preferredLanguage"] as? String, !code.isEmpty {
                preferredLanguage = code
            }
        }
    }

    private func loadOtherParticipantEmail() {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        db.collection("channels").document(channelId).getDocument { channelSnap, _ in
            guard let participants = channelSnap?.data()? ["participants"] as? [String] else { return }
            if let otherUid = participants.first(where: { $0 != myUid }) {
                db.collection("users").document(otherUid).getDocument { userSnap, _ in
                    if let email = userSnap?.data()? ["email"] as? String, !email.isEmpty {
                        otherParticipantEmail = email
                    }
                    otherParticipantUid = otherUid
                }
            }
        }
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        // Pick a concrete BCP-47 voice (e.g. en-US) to avoid VoiceServices asset lookup errors
        let chosenLocale = resolvedLocaleIdentifier()
        if let voice = AVSpeechSynthesisVoice(language: chosenLocale) {
            utterance.voice = voice
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        // Ensure playback category when speaking
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .default, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { }
        synthesizer.speak(utterance)
    }
}

// MARK: - Locale Resolution Helpers
private extension ListView {
    func markIncomingMessagesAsRead() {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        let unread = messages.filter { $0.userId != myUid && $0.readBy?[myUid] == nil }
        guard !unread.isEmpty else { return }
        for message in unread {
            let ref = db.collection("channels").document(channelId).collection("messages").document(message.id)
            ref.setData(["readBy.\(myUid)": FieldValue.serverTimestamp()], merge: true)
        }
    }

    func formattedTime(_ ts: Timestamp) -> String {
        let date = ts.dateValue()
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }
    func resolvedLocaleIdentifier() -> String {
        let candidate = preferredLanguage
        let availableVoices = AVSpeechSynthesisVoice.speechVoices()
        let availableLanguages = Set(availableVoices.map { $0.language })

        // If an exact match exists (e.g., en-US), use it
        if availableLanguages.contains(candidate) { return candidate }

        // If we received a base language (e.g., "en"), pick the first matching regional variant
        if candidate.count <= 3 {
            if let match = availableVoices.first(where: { $0.language.hasPrefix(candidate + "-") }) {
                return match.language
            }
        }

        // Try to map common base languages to a sensible default
        let commonDefaults: [String: String] = [
            "en": "en-US",
            "es": "es-ES",
            "fr": "fr-FR",
            "de": "de-DE",
            "it": "it-IT",
            "pt": "pt-BR",
            "nl": "nl-NL",
            "sv": "sv-SE",
            "da": "da-DK",
            "no": "nb-NO",
            "fi": "fi-FI",
            "pl": "pl-PL",
            "ru": "ru-RU",
            "ja": "ja-JP",
            "ko": "ko-KR",
            "zh": "zh-CN"
        ]
        let base = String(candidate.prefix(2))
        if let mapped = commonDefaults[base] { return mapped }

        // Final fallback to en-US
        return "en-US"
    }
}

final class SpeechTranscriber: NSObject, ObservableObject {
    @Published var transcribedText: String = ""
    private let audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func requestPermissions() {
        SFSpeechRecognizer.requestAuthorization { _ in }
        if #available(iOS 17.0, *) {
            AVAudioApplication.requestRecordPermission { _ in }
        } else {
            AVAudioSession.sharedInstance().requestRecordPermission { _ in }
        }
    }

    func startTranscribing(localeIdentifier: String) {
        stopTranscribing()

        let locale = Locale(identifier: localeIdentifier)
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else { return }

        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest?.shouldReportPartialResults = true

        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            return
        }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] (buffer, _) in
            self?.recognitionRequest?.append(buffer)
        }

        audioEngine.prepare()
        do { try audioEngine.start() } catch { return }

        recognitionTask = recognizer.recognitionTask(with: recognitionRequest!) { [weak self] result, error in
            guard let self else { return }
            if let result = result {
                DispatchQueue.main.async { self.transcribedText = result.bestTranscription.formattedString }
            }
            if error != nil || (result?.isFinal ?? false) {
                self.stopTranscribing()
            }
        }
    }

    func stopTranscribing() {
        let inputNode = audioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning { audioEngine.stop() }
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        transcribedText = transcribedText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try AVAudioSession.sharedInstance().setActive(false)
        } catch { }
    }
}

#Preview {
    ListView(channelId: "preview")
}
