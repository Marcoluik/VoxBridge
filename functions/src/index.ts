// functions/src/index.ts
import { onCall, HttpsError } from "firebase-functions/v2/https";
import { defineSecret } from "firebase-functions/params";
import { initializeApp } from "firebase-admin/app";
import { getFirestore, FieldValue } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
// eslint-disable-next-line @typescript-eslint/no-var-requires
const { GoogleGenAI } = require("@google/genai");

initializeApp();

const GEMINI_API_KEY = defineSecret("GEMINI_API_KEY");

async function translateWithGemini(text: string, targetLanguage: string, apiKey: string): Promise<string> {
  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-1.5-flash:generateContent?key=${encodeURIComponent(apiKey)}`;
  const prompt = `Translate the user's message into ${targetLanguage}. Return only the translation.\n\nMessage:\n${text}`;
  const body = {
    contents: [
      {
        role: "user",
        parts: [{ text: prompt }]
      }
    ]
  } as any;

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
  const textParts: string[] = json?.candidates?.[0]?.content?.parts?.map((p: any) => p?.text ?? "") ?? [];
  return textParts.join("").trim();
}

export const translateMessage = onCall(
  { region: "us-central1", secrets: [GEMINI_API_KEY] },
  async (req) => {
    const { messageId, channelId } = req.data || {};
    if (!req.auth) throw new HttpsError("unauthenticated", "Auth required");
    if (!messageId || !channelId) throw new HttpsError("invalid-argument", "Missing messageId or channelId");

    const db = getFirestore();
    const msgRef = db.collection("channels").doc(channelId).collection("messages").doc(messageId);
    const snap = await msgRef.get();
    if (!snap.exists) throw new HttpsError("not-found", "Message not found");

    const msg = snap.data()!;
    const text = String(msg.text || "").trim();
    if (!text) throw new HttpsError("failed-precondition", "Message has no text");

    // Limit translation to channel participants
    const channelRef = db.collection("channels").doc(channelId);
    const channelSnap = await channelRef.get();
    if (!channelSnap.exists) throw new HttpsError("not-found", "Channel not found");
    const participants = (channelSnap.data()?.participants as string[]) || [];
    if (participants.length === 0) throw new HttpsError("failed-precondition", "Channel has no participants");

    const uidToLang: Record<string, string> = {};
    await Promise.all(
      participants.map(async (uid) => {
        const userSnap = await db.collection("users").doc(uid).get();
        const raw = ((userSnap.data()?.preferredLanguage as string) || "en").trim();
        // Normalize base codes to common locales to help model consistency
        const base = raw.split("-")[0].toLowerCase();
        const mapped: Record<string, string> = { en: "en-US", es: "es-ES", fr: "fr-FR", de: "de-DE", pt: "pt-BR", it: "it-IT", ja: "ja-JP", ko: "ko-KR", zh: "zh-CN", da: "da-DK", nl: "nl-NL", sv: "sv-SE", fi: "fi-FI", nb: "nb-NO" };
        const lang = raw.length <= 3 ? (mapped[base] ?? raw) : raw;
        uidToLang[uid] = lang || "en";
      })
    );

    // Avoid repeated API calls for identical target languages
    const languages = Array.from(new Set(Object.values(uidToLang)));
    const languageToTranslation: Record<string, string> = {};
    await Promise.all(
      languages.map(async (lang) => {
        try {
          languageToTranslation[lang] = await translateWithGemini(text, lang, GEMINI_API_KEY.value());
        } catch (e: any) {
          console.error(`translateWithGemini failed for lang=${lang}:`, e?.message || e);
          languageToTranslation[lang] = text; // fallback to original text so UI shows something
        }
      })
    );

    // Fan-out to a nested map translationsByUser: { uid: translation }
    const translationsMap: Record<string, string> = {};
    for (const [uid, lang] of Object.entries(uidToLang)) {
      const translated = languageToTranslation[lang] || "";
      translationsMap[uid] = translated;
    }

    console.info(`translateMessage: channelId=${channelId} messageId=${messageId} languages=${JSON.stringify(languages)} targets=${Object.keys(uidToLang).length}`);
    console.info(`translateMessage: writing nested translationsByUser keys=${Object.keys(translationsMap).join(',')}`);

    // If legacy flattened fields exist (translationsByUser.<uid>), delete them first to avoid path conflicts
    const existing = (await msgRef.get()).data() || {};
    const deleteUpdates: Record<string, FieldValue> = {} as any;
    for (const key of Object.keys(existing)) {
      if (key.startsWith("translationsByUser.")) {
        deleteUpdates[key] = FieldValue.delete() as any;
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
      console.info("translateMessage: post-write translationsByUser:", (verify as any).translationsByUser || null);
    } catch (e) {
      console.error("translateMessage: failed to verify write:", (e as any)?.message || e);
    }

    // Push notify other participants
    try {
      const preview = text.length > 120 ? text.slice(0, 117) + "..." : text;
      const recipients = participants.filter((uid) => uid !== req.auth!.uid);
      await sendPushToUsers(recipients, {
        title: "New message",
        body: preview,
        data: { channelId, messageId }
      });
    } catch (_) {}

    return { translatedFor: Object.keys(uidToLang).length };
  }
);

type PushPayload = { title: string; body: string; data?: Record<string, string> };

async function getUserFcmTokens(uid: string): Promise<string[]> {
  const db = getFirestore();
  const tokens: string[] = [];
  const sub = await db.collection("users").doc(uid).collection("fcmTokens").get();
  for (const d of sub.docs) tokens.push(d.id);
  const doc = await db.collection("users").doc(uid).get();
  const arr = (doc.data()?.fcmTokens as string[] | undefined) || [];
  for (const t of arr) if (!tokens.includes(t)) tokens.push(t);
  return tokens;
}

async function sendPushToUsers(uids: string[], payload: PushPayload): Promise<void> {
  const tokenArrays = await Promise.all(uids.map(getUserFcmTokens));
  const tokens: string[] = ([] as string[]).concat(...tokenArrays);
  if (tokens.length === 0) return;
  const chunks: string[][] = [];
  for (let i = 0; i < tokens.length; i += 500) chunks.push(tokens.slice(i, i + 500));
  await Promise.all(
    chunks.map(async (chunk) => {
      await getMessaging().sendMulticast({
        tokens: chunk,
        notification: { title: payload.title, body: payload.body },
        data: payload.data ?? {},
      });
    })
  );
}

export const notifyContactRequest = onCall({ region: "us-central1" }, async (req) => {
  const { recipientUid, requesterUid } = req.data || {};
  if (!req.auth) throw new HttpsError("unauthenticated", "Auth required");
  if (!recipientUid || !requesterUid) throw new HttpsError("invalid-argument", "Missing recipientUid or requesterUid");
  if (recipientUid === requesterUid) return { ok: true };
  try {
    await sendPushToUsers([recipientUid], {
      title: "Contact request",
      body: "You have a new contact request",
      data: { requesterUid },
    });
  } catch (e) {}
  return { ok: true };
});

// Mint Gemini Live ephemeral token for client-to-server WebSocket.
// Ref: https://ai.google.dev/gemini-api/docs/ephemeral-tokens
export const createGeminiLiveEphemeralToken = onCall(
  { region: "us-central1", secrets: [GEMINI_API_KEY] },
  async (req) => {
    if (!req.auth) throw new HttpsError("unauthenticated", "Auth required");
    try {
      const ai = new GoogleGenAI({ apiKey: GEMINI_API_KEY.value() });
      const token = await ai.authTokens.create({
        config: {
          uses: 1,
          liveConnectConstraints: {
            model: "gemini-2.5-flash-preview-native-audio-dialog",
            config: { responseModalities: ["AUDIO"] },
          },
          httpOptions: { apiVersion: "v1beta" },
        },
      });
      return { token: token.name };
    } catch (e: any) {
      console.error("authTokens.create SDK failed:", e?.message || e);
      throw new HttpsError("internal", e?.message || "authTokens.create failed");
    }
  }
);