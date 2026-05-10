import type { AppContext } from "../env";
import { HttpError } from "../utils/json";

const turnstileEnabled = (value: string | undefined) => value?.trim().toLowerCase() === "true";

export const verifyTurnstileIfRequired = async (c: AppContext, token: string | undefined) => {
  if (!turnstileEnabled(c.env.TURNSTILE_ENABLED)) {
    return;
  }

  if (!token) {
    throw new HttpError(422, "TURNSTILE_REQUIRED", "Turnstile verification is required.");
  }

  if (!c.env.TURNSTILE_SECRET_KEY) {
    throw new HttpError(500, "TURNSTILE_NOT_CONFIGURED", "Turnstile is not configured.");
  }

  const formData = new FormData();
  formData.set("secret", c.env.TURNSTILE_SECRET_KEY);
  formData.set("response", token);

  const response = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
    method: "POST",
    body: formData
  });
  const result = (await response.json()) as { success?: boolean };

  if (!result.success) {
    throw new HttpError(403, "TURNSTILE_FAILED", "Turnstile verification failed.");
  }
};
