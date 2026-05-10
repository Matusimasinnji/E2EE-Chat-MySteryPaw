export const MAX_MESSAGE_CIPHERTEXT_BYTES = 64 * 1024;
export const MAX_ATTACHMENT_BYTES = 25 * 1024 * 1024;
export const ALLOWED_ATTACHMENT_MIME_HINTS = [
  "application/octet-stream",
  "image/jpeg",
  "image/png",
  "image/webp",
  "application/pdf"
] as const;
export const SESSION_COOKIE_NAME = "e2ee_session";
export const CSRF_COOKIE_NAME = "e2ee_csrf";
export const DEFAULT_PAGE_SIZE = 50;
