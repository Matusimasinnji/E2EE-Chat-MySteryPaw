import type { AppContext } from "../env";

export type OkStatus = 200 | 201;
export type ErrorStatus = 400 | 401 | 403 | 404 | 409 | 413 | 422 | 426 | 429 | 500;

export class HttpError extends Error {
  readonly status: ErrorStatus;
  readonly code: string;

  constructor(status: ErrorStatus, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export const ok = <T>(c: AppContext, data: T, status: OkStatus = 200) =>
  c.json(
    {
      ok: true as const,
      data
    },
    status
  );

export const fail = (c: AppContext, status: ErrorStatus, code: string, message: string) =>
  c.json(
    {
      ok: false as const,
      error: {
        code,
        message,
        requestId: c.get("requestId") ?? "unknown"
      }
    },
    status
  );

export const readJson = async (c: AppContext): Promise<unknown> => {
  try {
    return await c.req.json();
  } catch {
    throw new HttpError(400, "INVALID_JSON", "Request body must be valid JSON.");
  }
};

export const readJsonOrEmptyObject = async (c: AppContext): Promise<unknown> => {
  const body = await c.req.text();
  if (!body.trim()) {
    return {};
  }

  try {
    return JSON.parse(body) as unknown;
  } catch {
    throw new HttpError(400, "INVALID_JSON", "Request body must be valid JSON.");
  }
};

const SENSITIVE_INPUT_KEYS = ["privatekey", "secretkey", "plaintext", "sharedsecret", "sessionkey"];

const normalizeInputKey = (key: string) => key.toLowerCase().replace(/[\s_-]/g, "");

export const assertNoSensitiveInputKeys = (value: unknown) => {
  if (!value || typeof value !== "object") {
    return;
  }

  if (Array.isArray(value)) {
    for (const item of value) {
      assertNoSensitiveInputKeys(item);
    }
    return;
  }

  for (const [key, child] of Object.entries(value)) {
    const normalized = normalizeInputKey(key);
    if (SENSITIVE_INPUT_KEYS.some((part) => normalized.includes(part))) {
      throw new HttpError(
        422,
        "SENSITIVE_FIELD_REJECTED",
        "Sensitive key material is not accepted."
      );
    }
    assertNoSensitiveInputKeys(child);
  }
};
