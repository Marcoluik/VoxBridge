//
//  WalkieTalkieView.swift
//  VoxBridge
//
//  Created by Assistant on 14/08/2025.
//

import SwiftUI
import Firebase
import FirebaseAuth
import FirebaseFirestore
import FirebaseFunctions
import Speech
import AVFoundation
import UIKit // <-- Add this for haptics

struct WalkieTalkieView: View {
    let channelId: String

    @State private var otherParticipantEmail: String = ""
    @State private var otherParticipantUid: String = ""

    @State private var activeSpeakerUid: String? = nil
    @State private var nextTurnUid: String? = nil
    @State private var isSpeaking: Bool = false
    @State private var isClaiming: Bool = false
    @State private var transcribedText: String = ""
    @State private var lastSpokenMessageId: String? = nil
    @State private var preferredLanguage: String = Locale.preferredLanguages.first ?? "en-US"
    @State private var showGlow: Bool = false // For glowing effect
    @State private var messages: [Message] = [] // Message history

    @StateObject private var transcriber = SpeechTranscriber()

    private let db = Firestore.firestore()
    private let functions = Functions.functions(region: "us-central1")
    private let synthesizer = AVSpeechSynthesizer()

    private var currentUid: String { Auth.auth().currentUser?.uid ?? "" }
    private var isMyTurn: Bool {
        if let active = activeSpeakerUid { return active == currentUid }
        if let next = nextTurnUid { return next == currentUid }
        // If no guidance, allow either to claim
        return true
    }

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Text(otherParticipantEmail.isEmpty ? "Walkie-Talkie" : otherParticipantEmail)
                    .font(.title3)
                    .foregroundColor(.textColor)
                Text(statusText())
                    .font(.subheadline)
                    .foregroundColor(.secondaryTextColor)
            }
            .padding(.top)

            Spacer()

            VStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(isSpeaking ? Color.red.opacity(0.15) : (canPress() ? Color.accentColor.opacity(0.12) : Color.secondaryBackground))
                    .frame(height: 180)
                    .overlay(
                        VStack(spacing: 12) {
                            ZStack {
                                if isSpeaking || showGlow {
                                    Circle()
                                        .stroke(Color.red.opacity(0.5), lineWidth: 8)
                                        .scaleEffect(isSpeaking ? 1.25 : 1.0)
                                        .blur(radius: 6)
                                        .opacity(isSpeaking ? 1 : 0)
                                        .animation(.easeInOut(duration: 0.3), value: isSpeaking)
                                }
                                Image(systemName: isSpeaking ? "mic.circle.fill" : "mic.circle")
                                    .font(.system(size: 56))
                                    .foregroundColor(isSpeaking ? .red : (canPress() ? .accentColor : .secondaryTextColor))
                                    .scaleEffect(isSpeaking ? 1.1 : 1.0)
                                    .animation(.spring(), value: isSpeaking)
                            }
                            Text(promptText())
                                .font(.headline)
                                .foregroundColor(canPress() ? .textColor : .secondaryTextColor)
                                .padding(.horizontal)
                                .multilineTextAlignment(.center)
                            if !transcribedText.isEmpty {
                                Text(transcribedText)
                                    .font(.subheadline)
                                    .foregroundColor(.secondaryTextColor)
                                    .lineLimit(3)
                                    .padding(.horizontal)
                            }
                        }
                    )

                Button(action: {
                    triggerHaptic(.medium)
                    toggleTalk()
                }) {
                    HStack {
                        Image(systemName: isSpeaking ? "stop.circle.fill" : "play.circle.fill")
                        Text(isSpeaking ? "Stop" : "Tal")
                    }
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 14).fill(canPress() ? (isSpeaking ? Color.red : Color.accentColor) : Color.gray)
                    )
                    .shadow(color: isSpeaking ? Color.red.opacity(0.4) : Color.clear, radius: isSpeaking ? 12 : 0)
                    .scaleEffect(isSpeaking ? 1.05 : 1.0)
                    .animation(.spring(), value: isSpeaking)
                }
                .disabled(!canPress())
                .padding(.horizontal)
                .simultaneousGesture(LongPressGesture(minimumDuration: 0.01).onEnded { _ in
                    showGlow = true
                    triggerHaptic(.heavy)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                        showGlow = false
                    }
                })

                Button(action: sendTestIncoming) {
                    HStack(spacing: 6) {
                        Image(systemName: "paperplane")
                        Text("Test: modtag besked")
                    }
                    .font(.subheadline)
                }
                .padding(.top, 4)
            }

            Spacer()

            // Message history list
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(messages) { message in
                            let isMe = message.userId == currentUid
                            let isActiveSpeaker = message.userId == activeSpeakerUid
                            HStack(alignment: .center, spacing: 8) {
                                // Avatar
                                ZStack {
                                    Image(systemName: isMe ? "person.crop.circle.fill" : "person.circle.fill")
                                        .resizable()
                                        .frame(width: 28, height: 28)
                                        .foregroundColor(isMe ? .accentColor : .secondaryTextColor)
                                        .overlay(
                                            Circle()
                                                .stroke(isActiveSpeaker ? Color.red : Color.clear, lineWidth: 3)
                                                .animation(.easeInOut(duration: 0.2), value: isActiveSpeaker)
                                        )
                                    if isActiveSpeaker {
                                        Circle()
                                            .fill(Color.red.opacity(0.2))
                                            .frame(width: 36, height: 36)
                                            .blur(radius: 2)
                                            .offset(x: 0, y: 0)
                                            .animation(.easeInOut(duration: 0.2), value: isActiveSpeaker)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) {
                                        Text(isMe ? "Dig" : (otherParticipantEmail.isEmpty ? "Dem" : otherParticipantEmail))
                                            .font(.caption)
                                            .foregroundColor(.secondaryTextColor)
                                        if isActiveSpeaker {
                                            Text("(taler)")
                                                .font(.caption2)
                                                .foregroundColor(.red)
                                                .transition(.opacity)
                                        }
                                    }
                                    Text(message.text)
                                        .font(.body)
                                        .foregroundColor(isMe ? .accentColor : .textColor)
                                    HStack(spacing: 6) {
                                        Text(formattedTime(message.timestamp))
                                            .font(.caption2)
                                            .foregroundColor(.secondaryTextColor)
                                        Button(action: {
                                            let tts = message.translationsByUser?[currentUid] ?? message.text
                                            speak(tts)
                                        }) {
                                            Image(systemName: "speaker.wave.2.fill")
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(.accentColor)
                                        if !isMe, message.readBy?[currentUid] == nil {
                                            Circle()
                                                .fill(Color.red)
                                                .frame(width: 8, height: 8)
                                        }
                                    }
                                }
                                Spacer()
                            }
                            .padding(8)
                            .background(isActiveSpeaker ? Color.red.opacity(0.08) : (isMe ? Color.accentColor.opacity(0.08) : Color.secondaryBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .id(message.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .padding()
        .background(Color.primaryBackground.ignoresSafeArea())
        .navigationTitle("Walkie-Talkie")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            observeChannelTurnSignals()
            loadOtherParticipant()
            loadPreferredLanguage()
            transcriber.requestPermissions()
            observeIncomingPttMessagesAndSpeak()
            startListeningForMessages() // <-- Add this
        }
        .onChange(of: transcriber.transcribedText) { _, newValue in
            if isSpeaking { transcribedText = newValue }
        }
    }

    private func canPress() -> Bool {
        if isClaiming { return false }
        // If someone else is speaking, cannot press
        if let active = activeSpeakerUid, !active.isEmpty, active != currentUid { return false }
        // If guidance exists for next turn and it's not me, cannot press
        if activeSpeakerUid == nil, let next = nextTurnUid, next != currentUid { return false }
        return true
    }

    private func toggleTalk() {
        if isSpeaking { finishTurnAndSend() } else { claimTurnAndStart() }
    }

    private func claimTurnAndStart() {
        guard !currentUid.isEmpty else { return }
        isClaiming = true
        let ref = db.collection("channels").document(channelId)
        db.runTransaction({ tx, errPtr in
            var snap: DocumentSnapshot
            do { snap = try tx.getDocument(ref) } catch {
                return nil
            }
            let data = snap.data() ?? [:]
            let active = data["activeSpeakerUid"] as? String
            let next = data["nextTurnUid"] as? String
            // Only allow claim if nobody active and either next is me or not set
            if active == nil || active == "" {
                if next == nil || next == self.currentUid {
                    tx.updateData(["activeSpeakerUid": self.currentUid, "nextTurnUid": FieldValue.delete()], forDocument: ref)
                    return true as AnyObject
                }
            }
            return false as AnyObject
        }) { _, error in
            isClaiming = false
            if error == nil {
                // Confirm we became active
                DispatchQueue.main.async {
                    self.isSpeaking = true
                    self.transcribedText = ""
                    self.transcriber.startTranscribing(localeIdentifier: self.resolvedLocaleIdentifier())
                }
            }
        }
    }

    private func finishTurnAndSend() {
        transcriber.stopTranscribing()
        isSpeaking = false
        let text = transcribedText.trimmingCharacters(in: .whitespacesAndNewlines)
        transcribedText = text
        // Release floor and set next turn to other participant
        if !otherParticipantUid.isEmpty {
            db.collection("channels").document(channelId)
                .setData(["activeSpeakerUid": FieldValue.delete(), "nextTurnUid": otherParticipantUid], merge: true)
        } else {
            db.collection("channels").document(channelId)
                .setData(["activeSpeakerUid": FieldValue.delete()], merge: true)
        }

        guard !text.isEmpty, let userId = Auth.auth().currentUser?.uid else { return }

        let base: [String: Any] = [
            "text": text,
            "userId": userId,
            "timestamp": Timestamp(date: Date()),
            "language": Locale.current.language.languageCode?.identifier ?? "en",
            "mode": "ptt"
        ]

        let msgRef = db.collection("channels").document(channelId).collection("messages").document()
        var payload = base
        payload["id"] = msgRef.documentID
        msgRef.setData(payload) { _ in
            let data: [String: Any] = ["messageId": msgRef.documentID, "channelId": channelId]
            functions.httpsCallable("translateMessage").call(data) { _, _ in }
        }
    }

    private func observeChannelTurnSignals() {
        db.collection("channels").document(channelId)
            .addSnapshotListener { snap, _ in
                guard let data = snap?.data() else { return }
                let active = (data["activeSpeakerUid"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let next = (data["nextTurnUid"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                self.activeSpeakerUid = (active?.isEmpty == true) ? nil : active
                self.nextTurnUid = (next?.isEmpty == true) ? nil : next
            }
    }

    private func observeIncomingPttMessagesAndSpeak() {
        // Prevent duplicate playback by ignoring messages older than our appearance
        let sinceDate = Date()
        db.collection("channels").document(channelId).collection("messages")
            .order(by: "timestamp", descending: true)
            .limit(to: 1)
            .addSnapshotListener { snapshot, _ in
                guard let doc = snapshot?.documents.first else { return }
                let data = doc.data()
                // Ignore any older message that might be replayed when view appears
                if let ts = data["timestamp"] as? Timestamp, ts.dateValue() < sinceDate { return }
                guard let authorUid = data["userId"] as? String else { return }
                if authorUid == self.currentUid { return }
                let mode = (data["mode"] as? String) ?? ""
                guard mode == "ptt" else { return }
                let id = (data["id"] as? String) ?? doc.documentID
                if self.lastSpokenMessageId == id { return }
                self.lastSpokenMessageId = id

                // Always use Apple TTS for translated text
                if let uid = Auth.auth().currentUser?.uid,
                   let translations = data["translationsByUser"] as? [String: String],
                   let translated = translations[uid], !translated.isEmpty {
                    self.speak(translated)
                } else {
                    // If no translation, do nothing (or optionally speak original text)
                }
            }
    }

    private func loadOtherParticipant() {
        guard let myUid = Auth.auth().currentUser?.uid else { return }
        db.collection("channels").document(channelId).getDocument { channelSnap, _ in
            guard let participants = channelSnap?.data()? ["participants"] as? [String] else { return }
            if let otherUid = participants.first(where: { $0 != myUid }) {
                self.otherParticipantUid = otherUid
                db.collection("users").document(otherUid).getDocument { userSnap, _ in
                    if let email = userSnap?.data()? ["email"] as? String, !email.isEmpty {
                        self.otherParticipantEmail = email
                    }
                }
            }
            // Initialize nextTurnUid if neither field exists
            if self.activeSpeakerUid == nil && self.nextTurnUid == nil {
                db.collection("channels").document(channelId)
                    .setData(["nextTurnUid": myUid], merge: true)
            }
        }
    }

    private func loadPreferredLanguage() {
        guard let uid = Auth.auth().currentUser?.uid else { return }
        db.collection("users").document(uid).getDocument { snap, _ in
            if let code = snap?.data()? ["preferredLanguage"] as? String, !code.isEmpty {
                self.preferredLanguage = code
            }
        }
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        let chosenLocale = resolvedLocaleIdentifier()
        if let voice = AVSpeechSynthesisVoice(language: chosenLocale) {
            utterance.voice = voice
        }
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        let audioSession = AVAudioSession.sharedInstance()
        do {
            try audioSession.setCategory(.playback, mode: .default, options: [.duckOthers])
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)
        } catch { }
        synthesizer.speak(utterance)
    }

    private func resolvedLocaleIdentifier() -> String {
        let candidate = preferredLanguage
        let availableVoices = AVSpeechSynthesisVoice.speechVoices()
        let availableLanguages = Set(availableVoices.map { $0.language })
        if availableLanguages.contains(candidate) { return candidate }
        if candidate.count <= 3 {
            if let match = availableVoices.first(where: { $0.language.hasPrefix(candidate + "-") }) {
                return match.language
            }
        }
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
        return "en-US"
    }

    private func statusText() -> String {
        if let active = activeSpeakerUid, !active.isEmpty {
            if active == currentUid { return "Du taler" }
            if !otherParticipantEmail.isEmpty { return "\(otherParticipantEmail) taler" }
            return "Den anden taler"
        }
        if let next = nextTurnUid, !next.isEmpty {
            return next == currentUid ? "Din tur" : "Venter på deres tur"
        }
        return "Klar"
    }

    private func promptText() -> String {
        if isSpeaking { return "Taler… tryk Stop når du er færdig" }
        if !canPress() { return "Vent på din tur" }
        return "Tryk for at tale"
    }

    private func sendTestIncoming() {
        // Simulate a message from the other participant to test auto playback
        guard !otherParticipantUid.isEmpty else { return }
        let text = "DU skal male alle 4 vægge i huset blå"
        let msgRef = db.collection("channels").document(channelId).collection("messages").document()
        let payload: [String: Any] = [
            "id": msgRef.documentID,
            "text": text,
            "userId": otherParticipantUid,
            "timestamp": Timestamp(date: Date()),
            "language": "da",
            "mode": "ptt"
        ]
        msgRef.setData(payload) { _ in
            let data: [String: Any] = ["messageId": msgRef.documentID, "channelId": channelId]
            functions.httpsCallable("translateMessage").call(data) { _, _ in }
        }
    }

    private func startListeningForMessages() {
        db.collection("channels").document(channelId).collection("messages")
            .order(by: "timestamp", descending: false)
            .addSnapshotListener { snapshot, error in
                guard let documents = snapshot?.documents, error == nil else { return }
                self.messages = documents.compactMap { doc in
                    let data = doc.data()
                    guard let text = data["text"] as? String,
                          let userId = data["userId"] as? String,
                          let timestamp = data["timestamp"] as? Timestamp else { return nil }
                    let translations = data["translationsByUser"] as? [String: String]
                    let readBy = data["readBy"] as? [String: Timestamp]
                    let language = data["language"] as? String
                    let id = (data["id"] as? String) ?? doc.documentID
                    return Message(id: id, text: text, translationsByUser: translations, userId: userId, timestamp: timestamp, language: language, readBy: readBy)
                }
            }
    }

    private func formattedTime(_ ts: Timestamp) -> String {
        let date = ts.dateValue()
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    // Haptic feedback helper
    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.impactOccurred()
    }
}

