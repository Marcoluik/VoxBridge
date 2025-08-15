"use strict";
Object.defineProperty(exports, "__esModule", { value: true });
exports.createGeminiLiveEphemeralToken = exports.notifyContactRequest = exports.translateMessage = void 0;
// functions/src/index.ts
const https_1 = require("firebase-functions/v2/https");
const params_1 = require("firebase-functions/params");
const app_1 = require("firebase-admin/app");
const firestore_1 = require("firebase-admin/firestore");
const messaging_1 = require("firebase-admin/messaging");
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { GoogleGenAI } = require("@google/genai");
(0, app_1.initializeApp)();
const GEMINI_API_KEY = (0, params_1.defineSecret)("GEMINI_API_KEY");
async function translateWithGemini(text, targetLanguage, apiKey) {
    var _a, _b, _c, _d, _e;
    const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=${encodeURIComponent(apiKey)}`;
    const prompt = `Translate the user's message into ${targetLanguage}. Return only the translation.\n\nMessage:\n${text}`;
    const body = {
        contents: [
            {
                role: "user",
                parts: [{ text: prompt }]
            }
        ]
    };
    const resp = await fetch(url, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
    });
    if (!resp.ok) {
        const t = await resp.text();
        throw new Error(`Gemini error ${resp.status}: ${t}`);
    }
    const json = await resp.json();
    const textParts = (_e = (_d = (_c = (_b = (_a = json === null || json === void 0 ? void 0 : json.candidates) === null || _a === void 0 ? void 0 : _a[0]) === null || _b === void 0 ? void 0 : _b.content) === null || _c === void 0 ? void 0 : _c.parts) === null || _d === void 0 ? void 0 : _d.map((p) => { var _a; return (_a = p === null || p === void 0 ? void 0 : p.text) !== null && _a !== void 0 ? _a : ""; })) !== null && _e !== void 0 ? _e : [];
    return textParts.join("").trim();
}
exports.translateMessage = (0, https_1.onCall)({ region: "us-central1", secrets: [GEMINI_API_KEY] }, async (req) => {
    var _a;
    const { messageId, channelId } = req.data || {};
    if (!req.auth)
        throw new https_1.HttpsError("unauthenticated", "Auth required");
    if (!messageId || !channelId)
        throw new https_1.HttpsError("invalid-argument", "Missing messageId or channelId");
    const db = (0, firestore_1.getFirestore)();
    const msgRef = db.collection("channels").doc(channelId).collection("messages").doc(messageId);
    const snap = await msgRef.get();
    if (!snap.exists)
        throw new https_1.HttpsError("not-found", "Message not found");
    const msg = snap.data();
    const text = String(msg.text || "").trim();
    if (!text)
        throw new https_1.HttpsError("failed-precondition", "Message has no text");
    // Limit translation to channel participants
    const channelRef = db.collection("channels").doc(channelId);
    const channelSnap = await channelRef.get();
    if (!channelSnap.exists)
        throw new https_1.HttpsError("not-found", "Channel not found");
    const participants = ((_a = channelSnap.data()) === null || _a === void 0 ? void 0 : _a.participants) || [];
    if (participants.length === 0)
        throw new https_1.HttpsError("failed-precondition", "Channel has no participants");
    const uidToLang = {};
    await Promise.all(participants.map(async (uid) => {
        var _a, _b;
        const userSnap = await db.collection("users").doc(uid).get();
        const raw = (((_a = userSnap.data()) === null || _a === void 0 ? void 0 : _a.preferredLanguage) || "en").trim();
        // Normalize base codes to common locales to help model consistency
        const base = raw.split("-")[0].toLowerCase();
        const mapped = { en: "en-US", es: "es-ES", fr: "fr-FR", de: "de-DE", pt: "pt-BR", it: "it-IT", ja: "ja-JP", ko: "ko-KR", zh: "zh-CN", da: "da-DK", nl: "nl-NL", sv: "sv-SE", fi: "fi-FI", nb: "nb-NO" };
        const lang = raw.length <= 3 ? ((_b = mapped[base]) !== null && _b !== void 0 ? _b : raw) : raw;
        uidToLang[uid] = lang || "en";
    }));
    // Avoid repeated API calls for identical target languages
    const languages = Array.from(new Set(Object.values(uidToLang)));
    const languageToTranslation = {};
    await Promise.all(languages.map(async (lang) => {
        try {
            languageToTranslation[lang] = await translateWithGemini(text, lang, GEMINI_API_KEY.value());
        }
        catch (e) {
            console.error(`translateWithGemini failed for lang=${lang}:`, (e === null || e === void 0 ? void 0 : e.message) || e);
            languageToTranslation[lang] = text; // fallback to original text so UI shows something
        }
    }));
    // Fan-out to a nested map translationsByUser: { uid: translation }
    const translationsMap = {};
    for (const [uid, lang] of Object.entries(uidToLang)) {
        const translated = languageToTranslation[lang] || "";
        translationsMap[uid] = translated;
    }
    console.info(`translateMessage: channelId=${channelId} messageId=${messageId} languages=${JSON.stringify(languages)} targets=${Object.keys(uidToLang).length}`);
    console.info(`translateMessage: writing nested translationsByUser keys=${Object.keys(translationsMap).join(',')}`);
    // If legacy flattened fields exist (translationsByUser.<uid>), delete them first to avoid path conflicts
    const existing = (await msgRef.get()).data() || {};
    const deleteUpdates = {};
    for (const key of Object.keys(existing)) {
        if (key.startsWith("translationsByUser.")) {
            deleteUpdates[key] = firestore_1.FieldValue.delete();
        }
    }
    if (Object.keys(deleteUpdates).length > 0) {
        await msgRef.update(deleteUpdates);
    }
    await msgRef.set({ translationsByUser: translationsMap }, { merge: true });
    try {
        const verifySnap = await msgRef.get();
        const verify = verifySnap.data() || {};
        console.info("translateMessage: post-write doc fields:", Object.keys(verify));
        console.info("translateMessage: post-write translationsByUser:", verify.translationsByUser || null);
    }
    catch (e) {
        console.error("translateMessage: failed to verify write:", (e === null || e === void 0 ? void 0 : e.message) || e);
    }
    // Push notify other participants
    try {
        const preview = text.length > 120 ? text.slice(0, 117) + "..." : text;
        const recipients = participants.filter((uid) => uid !== req.auth.uid);
        await sendPushToUsers(recipients, {
            title: "New message",
            body: preview,
            data: { channelId, messageId }
        });
    }
    catch (_) { }
    return { translatedFor: Object.keys(uidToLang).length };
});
async function getUserFcmTokens(uid) {
    var _a;
    const db = (0, firestore_1.getFirestore)();
    const tokens = [];
    const sub = await db.collection("users").doc(uid).collection("fcmTokens").get();
    for (const d of sub.docs)
        tokens.push(d.id);
    const doc = await db.collection("users").doc(uid).get();
    const arr = ((_a = doc.data()) === null || _a === void 0 ? void 0 : _a.fcmTokens) || [];
    for (const t of arr)
        if (!tokens.includes(t))
            tokens.push(t);
    return tokens;
}
async function sendPushToUsers(uids, payload) {
    const tokenArrays = await Promise.all(uids.map(getUserFcmTokens));
    const tokens = [].concat(...tokenArrays);
    if (tokens.length === 0)
        return;
    const chunks = [];
    for (let i = 0; i < tokens.length; i += 500)
        chunks.push(tokens.slice(i, i + 500));
    await Promise.all(chunks.map(async (chunk) => {
        var _a;
        await (0, messaging_1.getMessaging)().sendMulticast({
            tokens: chunk,
            notification: { title: payload.title, body: payload.body },
            data: (_a = payload.data) !== null && _a !== void 0 ? _a : {},
        });
    }));
}
exports.notifyContactRequest = (0, https_1.onCall)({ region: "us-central1" }, async (req) => {
    const { recipientUid, requesterUid } = req.data || {};
    if (!req.auth)
        throw new https_1.HttpsError("unauthenticated", "Auth required");
    if (!recipientUid || !requesterUid)
        throw new https_1.HttpsError("invalid-argument", "Missing recipientUid or requesterUid");
    if (recipientUid === requesterUid)
        return { ok: true };
    try {
        await sendPushToUsers([recipientUid], {
            title: "Contact request",
            body: "You have a new contact request",
            data: { requesterUid },
        });
    }
    catch (e) { }
    return { ok: true };
});
// Mint Gemini Live ephemeral token for client-to-server WebSocket.
// Ref: https://ai.google.dev/gemini-api/docs/ephemeral-tokens
exports.createGeminiLiveEphemeralToken = (0, https_1.onCall)({ region: "us-central1", secrets: [GEMINI_API_KEY] }, async (req) => {
    if (!req.auth)
        throw new https_1.HttpsError("unauthenticated", "Auth required");
    try {
        const ai = new GoogleGenAI({ apiKey: GEMINI_API_KEY.value() });
        const token = await ai.authTokens.create({
            config: {
                uses: 1,
                liveConnectConstraints: {
                    model: "gemini-2.5-flash-preview-native-audio-dialog",
                    config: { responseModalities: ["AUDIO"] },
                },
                httpOptions: { apiVersion: "v1alpha" },
            },
        });
        return { token: token.name };
    }
    catch (e) {
        console.error("authTokens.create SDK failed:", (e === null || e === void 0 ? void 0 : e.message) || e);
        throw new https_1.HttpsError("internal", (e === null || e === void 0 ? void 0 : e.message) || "authTokens.create failed");
    }
});
//# sourceMappingURL=index.js.map