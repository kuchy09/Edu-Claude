import { cleanLine, HttpError } from "../_shared/http.ts";

export type UploadKind = "avatar" | "cover" | "document";

export const KINDS: Record<UploadKind, { maxBytes: number; types: readonly string[] }> = {
  avatar: { maxBytes: 2 * 1024 * 1024, types: ["image/jpeg", "image/png", "image/webp"] },
  cover: { maxBytes: 5 * 1024 * 1024, types: ["image/jpeg", "image/png", "image/webp"] },
  document: {
    maxBytes: 100 * 1024 * 1024,
    types: ["application/pdf", "application/epub+zip", "text/plain"],
  },
};

export type StorageRequest =
  | { action: "upload"; kind: UploadKind; filename: string; contentType: string; size: number }
  | { action: "download"; key: string };

/** Keys the client may ask for. Everything is private to the user except `catalog/` (shared, read-only). */
export function userPrefix(userId: string): string {
  return `users/${userId}/`;
}

export function safeFilename(name: string): string {
  const cleaned = cleanLine(name, 100).replace(/[^a-zA-Z0-9._-]/g, "_").replace(/^\.+/, "");
  return cleaned || "file";
}

/** Normalizes a client-supplied key, or returns null if it could point anywhere unexpected. */
export function normalizeKey(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length === 0 || raw.length > 512) return null;
  if (raw.includes("\0") || raw.includes("\\") || raw.startsWith("/")) return null;
  const parts = raw.split("/");
  if (parts.some((p) => p === "" || p === "." || p === "..")) return null;
  return parts.join("/");
}

export function canRead(userId: string, key: string): boolean {
  return key.startsWith(userPrefix(userId)) || key.startsWith("catalog/");
}

export function buildUploadKey(userId: string, kind: UploadKind, filename: string, now: number): string {
  return `${userPrefix(userId)}${kind}/${now}-${safeFilename(filename)}`;
}

export function parseStorageRequest(payload: unknown): StorageRequest {
  if (payload === null || typeof payload !== "object" || Array.isArray(payload)) {
    throw new HttpError(400, "Request body must be a JSON object");
  }
  const p = payload as Record<string, unknown>;

  if (p.action === "download") {
    const key = normalizeKey(p.key);
    if (!key) throw new HttpError(400, "Invalid file key");
    return { action: "download", key };
  }

  if (p.action === "upload") {
    const kind = p.kind;
    if (kind !== "avatar" && kind !== "cover" && kind !== "document") {
      throw new HttpError(400, "kind must be 'avatar', 'cover' or 'document'");
    }
    const rule = KINDS[kind];
    const contentType = typeof p.contentType === "string" ? p.contentType.split(";")[0].trim().toLowerCase() : "";
    if (!rule.types.includes(contentType)) {
      throw new HttpError(400, `A ${kind} must be one of: ${rule.types.join(", ")}`);
    }
    const size = p.size;
    if (typeof size !== "number" || !Number.isInteger(size) || size <= 0) {
      throw new HttpError(400, "size must be the file size in bytes");
    }
    if (size > rule.maxBytes) {
      throw new HttpError(413, `A ${kind} can be at most ${Math.floor(rule.maxBytes / (1024 * 1024))} MB`);
    }
    return { action: "upload", kind, filename: typeof p.filename === "string" ? p.filename : "file", contentType, size };
  }

  throw new HttpError(400, "action must be 'upload' or 'download'");
}
