export const MAX_MESSAGE_CIPHERTEXT_BYTES = 64 * 1024;
// Clients cap original files at 100 MiB; encrypted uploads include AEAD overhead.
export const MAX_ATTACHMENT_BYTES = 100 * 1024 * 1024 + 1024;
export const ALLOWED_ATTACHMENT_MIME_HINTS = [
  "application/octet-stream",
  "image/jpeg",
  "image/png",
  "image/webp",
  "application/pdf",
  "video/mp4",
  "video/quicktime",
  "video/webm"
] as const;
export const SESSION_COOKIE_NAME = "e2ee_session";
export const CSRF_COOKIE_NAME = "e2ee_csrf";
export const DEFAULT_PAGE_SIZE = 50;
