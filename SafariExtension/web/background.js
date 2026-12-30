// Relaie les requêtes ÉcoleDirecte de la page Lumaris vers la partie native
// (SafariWebExtensionHandler.swift), qui les envoie depuis l'appareil.
// Les cookies ÉcoleDirecte restent ici, en mémoire de session : ils ne sont
// jamais transmis à la page et disparaissent à la fermeture de Safari.

const COOKIES = "edCookies";
const PAUSED = "edPaused";

function trusted(sender) {
  try {
    const url = new URL(sender?.url || "");
    return url.protocol === "https:" && url.hostname === "lumaris.fr.eu.org";
  } catch { return false; }
}

async function readCookies() {
  return (await browser.storage.session.get(COOKIES))[COOKIES] || {};
}

async function mergeCookies(changes) {
  const cookies = await readCookies();
  for (const [name, value] of Object.entries(changes || {})) {
    if (value) cookies[name] = value;
    else delete cookies[name];
  }
  await browser.storage.session.set({ [COOKIES]: cookies });
  return cookies;
}

async function relay(request) {
  if ((await browser.storage.local.get(PAUSED))[PAUSED] === true) {
    return { ok: false, error: "Les requêtes ÉcoleDirecte sont en pause. Réactive-les dans Réglages." };
  }
  if (request.reset === true) await browser.storage.session.remove(COOKIES);
  const reply = await browser.runtime.sendNativeMessage("com.danielersen.lumaris", {
    type: "ed-http",
    url: String(request.url || ""),
    method: request.method === "GET" ? "GET" : "POST",
    headers: request.headers || {},
    body: typeof request.body === "string" ? request.body : "",
    cookies: await readCookies(),
  });
  if (!reply?.ok) return { ok: false, error: reply?.error || "L’app Lumaris n’a pas répondu." };
  const cookies = await mergeCookies(reply.cookies);
  return {
    ok: true,
    status: reply.status,
    headers: reply.headers || {},
    body: reply.body || "",
    session: Object.keys(cookies).some((name) => name.toLowerCase() === "gtk"),
  };
}

browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!trusted(sender)) {
    sendResponse({ ok: false, error: "Page non autorisée." });
    return false;
  }
  if (message?.type === "LUMARIS_ED_HTTP" && message.request) {
    relay(message.request).then(sendResponse, () => {
      sendResponse({ ok: false, error: "Connexion à l’app Lumaris impossible. Ouvre l’app une fois, puis réessaie." });
    });
    return true;
  }
  if (message?.type === "LUMARIS_ED_REQUEST_POLICY") {
    browser.storage.local.set({ [PAUSED]: message.paused === true })
      .then(() => sendResponse({ ok: true }), () => sendResponse({ ok: false }));
    return true;
  }
  return false;
});
