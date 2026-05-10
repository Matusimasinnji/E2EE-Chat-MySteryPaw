import type { ErrorHandler } from "hono";
import type { AppEnv } from "../env";
import { logError } from "../utils/logging";
import { fail, HttpError } from "../utils/json";

export const errorHandler: ErrorHandler<AppEnv> = (error, c) => {
  if (error instanceof HttpError) {
    return fail(c, error.status, error.code, error.message);
  }

  logError("Unhandled Worker error", {
    requestId: c.get("requestId"),
    method: c.req.method,
    path: c.req.path,
    status: 500
  });

  return fail(c, 500, "INTERNAL_ERROR", "An unexpected error occurred.");
};
