const API_BASE_STORAGE_KEY = "twstock.apiBase.v1";

function normalizeApiBase(raw) {
  if (typeof raw !== "string") return "";
  const trimmed = raw.trim().replace(/\/+$/, "");
  if (!trimmed) return "";
  try {
    const parsed = new URL(trimmed);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      return parsed.origin + parsed.pathname.replace(/\/+$/, "");
    }
  } catch {
    return "";
  }
  return "";
}

function safeStorage() {
  try {
    return globalThis.localStorage || null;
  } catch {
    return null;
  }
}

export function getApiBaseUrl() {
  const storage = safeStorage();
  try {
    const search = globalThis.location?.search;
    if (search) {
      const override = new URLSearchParams(search).get("api");
      if (override === "local") {
        storage?.removeItem(API_BASE_STORAGE_KEY);
        return "";
      }
      if (override === "reset") {
        storage?.removeItem(API_BASE_STORAGE_KEY);
      } else {
        const validOverride = normalizeApiBase(override);
        if (validOverride) {
          storage?.setItem(API_BASE_STORAGE_KEY, validOverride);
          return validOverride;
        }
      }
    }
  } catch {
    // Ignore URL/storage access errors in restricted environments.
  }

  try {
    const stored = normalizeApiBase(storage?.getItem(API_BASE_STORAGE_KEY) || "");
    if (stored) return stored;
  } catch {
    // Ignore storage read errors.
  }

  try {
    const meta = globalThis.document?.querySelector?.('meta[name="api-base-url"]')?.content;
    const fromMeta = normalizeApiBase(meta || "");
    if (fromMeta) return fromMeta;
  } catch {
    // Ignore DOM read errors.
  }

  return "";
}

export function apiUrl(path) {
  const base = getApiBaseUrl();
  const normalized = path.startsWith("/") ? path : `/${path}`;
  return base ? `${base}${normalized}` : normalized;
}

async function parseResponse(response) {
  const payload = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(payload.error || `請求失敗（${response.status}）`);
  return payload;
}

export async function checkHealth(signal) {
  const response = await fetch(apiUrl("/healthz"), {
    signal,
    headers: { Accept: "application/json" },
    cache: "no-store",
  });
  return parseResponse(response);
}

export async function searchStocks(query, signal) {
  const response = await fetch(apiUrl(`/search?q=${encodeURIComponent(query)}`), {
    signal,
    headers: { Accept: "application/json" },
  });
  return parseResponse(response);
}

export async function startAnalysis(query, language = "zh-TW") {
  const response = await fetch(apiUrl("/analyze"), {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ query, language }),
  });
  return parseResponse(response);
}

export async function getTask(taskId) {
  const response = await fetch(apiUrl(`/task/${encodeURIComponent(taskId)}`), {
    headers: { Accept: "application/json" },
    cache: "no-store",
  });
  return parseResponse(response);
}

export async function requestReport(taskId, language) {
  const response = await fetch(apiUrl(`/task/${encodeURIComponent(taskId)}/report`), {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ language }),
  });
  return parseResponse(response);
}

export async function cancelTask(taskId) {
  const response = await fetch(apiUrl(`/task/${encodeURIComponent(taskId)}/cancel`), {
    method: "POST",
    headers: { Accept: "application/json" },
  });
  return parseResponse(response);
}

export function streamAnalysis(taskId, handlers, after = 0) {
  const cursor = Math.max(0, Number(after) || 0);
  const source = new EventSource(apiUrl(`/stream/${encodeURIComponent(taskId)}?after=${cursor}`));
  let terminal = false;

  source.onopen = () => handlers.connection?.("connected");
  source.onmessage = (event) => {
    try {
      const message = JSON.parse(event.data);
      if (message.type === "ping") return;
      handlers.cursor?.(Number(message.id) || 0);
      if (message.type === "log") handlers.log?.(message.msg);
      if (message.type === "result") handlers.result?.(message.data);
      if (message.type === "report") handlers.report?.(message);
      if (message.type === "done") {
        terminal = true;
        handlers.done?.(message.filename, message.reports);
        source.close();
      }
      if (message.type === "error") {
        terminal = true;
        handlers.error?.(message.msg);
        source.close();
      }
      if (message.type === "report_error") {
        terminal = true;
        handlers.reportError?.(message.msg);
        source.close();
      }
      if (message.type === "cancelled") {
        terminal = true;
        handlers.cancelled?.(message.msg);
        source.close();
      }
    } catch (error) {
      handlers.clientError?.(error);
    }
  };
  source.onerror = () => {
    if (!terminal) handlers.connection?.("reconnecting");
  };
  return source;
}

export async function shutdown(token) {
  const response = await fetch("/shutdown", {
    method: "POST",
    headers: { "X-Shutdown-Token": token, Accept: "application/json" },
  });
  return parseResponse(response);
}
