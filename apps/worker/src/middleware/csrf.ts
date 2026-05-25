import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { isAllowedOrigin, normalizeOriginHeader } from "./cors";
import { fail } from "../utils/json";

const SAFE_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);

const isBrowserCrossSiteRequestWithoutOrigin = (secFetchSite: string | undefined) =>
  secFetchSite === "cross-site";
const isHttpOrigin = (origin: string) => origin.startsWith("http://") || origin.startsWith("https://");

export const csrfMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    if (SAFE_METHODS.has(c.req.method)) {
      await next();
      return;
    }

    const origin = normalizeOriginHeader(c.req.header("Origin") ?? null);
    if (origin == null) {
      if (isBrowserCrossSiteRequestWithoutOrigin(c.req.header("Sec-Fetch-Site"))) {
        return fail(c, 403, "CSRF_ORIGIN_DENIED", "Request origin is not allowed.");
      }
      await next();
      return;
    }
    const secFetchSite = c.req.header("Sec-Fetch-Site");
    const shouldEnforceAllowList = secFetchSite != null || isHttpOrigin(origin);
    if (
      shouldEnforceAllowList &&
      !isAllowedOrigin(c.env, origin, c.req.url, c.req.header("Host") ?? undefined)
    ) {
      return fail(c, 403, "CSRF_ORIGIN_DENIED", "Request origin is not allowed.");
    }

    await next();
  });
