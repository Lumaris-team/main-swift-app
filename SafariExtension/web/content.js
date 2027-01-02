// Pont entre la page Lumaris et l'extension Safari.
// Les scripts d'extension sont isolés du JavaScript de la page : tout passe
// par un attribut DOM et des événements dont le détail est une chaîne JSON.

const extensionInfo = { version: "2.0.0", gtkAuto: true, bridge: true };

function dispatch(name, detail) {
  window.dispatchEvent(new CustomEvent(name, { detail: JSON.stringify(detail) }));
}

function publishExtensionInfo(challenge = "") {
  document.documentElement.dataset.lumarisEdConnect = JSON.stringify(extensionInfo);
  dispatch("lumaris-ed-connect-ready", challenge ? { ...extensionInfo, challenge } : extensionInfo);
}

if (document.documentElement) publishExtensionInfo();
else new MutationObserver((_, observer) => {
  if (!document.documentElement) return;
  observer.disconnect();
  publishExtensionInfo();
}).observe(document, { childList: true, subtree: true });

// Vérification active demandée par la page de connexion. Le défi prouve que
// ce content script Safari répond dans l’onglet courant et évite un ancien
// marqueur DOM resté après la désactivation de l’extension.
window.addEventListener("lumaris-ed-connect-ping", (event) => {
  const challenge = typeof event.detail === "string" ? event.detail : "";
  if (!challenge || challenge.length > 128) return;
  publishExtensionInfo(challenge);
});

function readDetail(event) {
  try { return typeof event.detail === "string" ? JSON.parse(event.detail) : null; } catch { return null; }
}

window.addEventListener("lumaris-ed-request", async (event) => {
  const detail = readDetail(event);
  if (typeof detail?.id !== "string" || !detail.request) return;
  let reply;
  try {
    reply = await browser.runtime.sendMessage({ type: "LUMARIS_ED_HTTP", request: detail.request });
  } catch {
    reply = null;
  }
  dispatch("lumaris-ed-response", {
    id: detail.id,
    reply: reply || { ok: false, error: "L’extension Lumaris ne répond pas. Recharge la page." },
  });
});

// Pause ÉcoleDirecte choisie dans les réglages Lumaris.
window.addEventListener("lumaris-ed-request-policy", (event) => {
  const detail = readDetail(event);
  if (typeof detail?.paused !== "boolean") return;
  browser.runtime.sendMessage({ type: "LUMARIS_ED_REQUEST_POLICY", paused: detail.paused }).catch(() => {});
});
