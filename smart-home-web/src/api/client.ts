export class ApiError extends Error {
  constructor(message: string, public errors: Record<string, string[]> = {}) { super(message); }
}

async function fetchApi(url: string, options?: RequestInit): Promise<Response> {
  try { return await fetch(url, options); }
  catch { throw new Error("Не удалось связаться с сервером. Проверьте подключение и повторите действие."); }
}

function apiBase(): string {
  if (import.meta.env.DEV) {
    return "";
  }
  const fromEnv = import.meta.env.VITE_API_URL;
  if (fromEnv) {
    return fromEnv.replace(/\/$/, "");
  }
  return "http://localhost:5156";
}

async function parseError(res: Response): Promise<string> {
  const text = await res.text();
  if (res.status >= 500) return "Сервер временно недоступен. Повторите запрос позже.";
  if (!text) return "Не удалось выполнить запрос. Повторите действие.";
  try {
    const j = JSON.parse(text) as { title?: string; message?: string; errors?: Record<string, string[]> };
    if (j.errors) throw new ApiError(j.message ?? "Исправьте отмеченные поля.", j.errors);
    if (j.title) return j.title;
    if (typeof j === "object" && j !== null && "message" in j && typeof j.message === "string") {
      return j.message;
    }
  } catch (e) {
    if (e instanceof ApiError) throw e;
    /* plain text from API */
  }
  return text;
}

export async function apiGet<T>(path: string): Promise<T> {
  const res = await fetchApi(`${apiBase()}${path}`);
  if (!res.ok) throw new Error(await parseError(res));
  if (res.status === 204) return undefined as T;
  return res.json() as Promise<T>;
}

export async function apiPost<T, B = unknown>(path: string, body: B): Promise<T> {
  const res = await fetchApi(`${apiBase()}${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(await parseError(res));
  if (res.status === 204) return undefined as T;
  return res.json() as Promise<T>;
}

export async function apiPut<T, B = unknown>(
  path: string,
  body: B,
): Promise<T> {
  const res = await fetchApi(`${apiBase()}${path}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(await parseError(res));
  if (res.status === 204) return undefined as T;
  return res.json() as Promise<T>;
}

export async function apiDelete(path: string): Promise<void> {
  const res = await fetchApi(`${apiBase()}${path}`, { method: "DELETE" });
  if (!res.ok) throw new Error(await parseError(res));
}
