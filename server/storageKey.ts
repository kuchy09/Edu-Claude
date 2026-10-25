import path from "node:path";

/**
 * Validates a storage key supplied by a client. Returns the normalized key, or
 * null if it could escape the storage root (path traversal) or is malformed.
 */
export function sanitizeStorageKey(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  if (raw.length === 0 || raw.length > 512) return null;
  if (raw.includes("\0") || raw.includes("\\")) return null;
  if (raw.startsWith("/")) return null;
  const parts = raw.split("/").filter((p) => p !== "");
  if (parts.length === 0) return null;
  if (parts.some((p) => p === "." || p === "..")) return null;
  return parts.join("/");
}

/** Resolves `key` inside `root`; returns null if the result would be outside it. */
export function resolveInside(root: string, key: string): string | null {
  const base = path.resolve(root);
  const resolved = path.resolve(base, key);
  return resolved.startsWith(base + path.sep) ? resolved : null;
}
