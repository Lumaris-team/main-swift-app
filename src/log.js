// Structured JSON logging — same convention as the other Lumaris workers.
const NAME = "worker_name";

function emit(lvl, ev, fields = {}) {
  try {
    console[lvl](JSON.stringify({ w: NAME, lvl, ev, ...fields }));
  } catch { /* le logging ne doit jamais lever */ }
}

export const logInfo = (ev, fields) => emit("info", ev, fields);
export const logWarn = (ev, fields) => emit("warn", ev, fields);
export const logError = (ev, fields) => emit("error", ev, fields);
export const errMsg = (e) => (e instanceof Error ? e.message : String(e));
