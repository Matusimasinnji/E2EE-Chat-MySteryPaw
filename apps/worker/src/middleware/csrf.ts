import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../env";
import { isAllowedOrigin, normalizeOriginHeader } from "./cors";
import { fail } from "../utils/json";

const SAFE_METHODS = new Set(["GET", "HEAD", "OPTIONS"]);

const isBrowserCrossSiteRequestWithoutOrigin = (secFetchSite: string | undefined) =>
  secFetchSite === "cross-site";
export const csrfMiddleware = () =>
  createMiddleware<AppEnv>(async (c, next) => {
    if (SAFE_METHODS.has(c.req.method)) {
      await next();
      return;
    }

    const rawOriginHeader = c.req.header("Origin") ?? null;
    const origin = normalizeOriginHeader(rawOriginHeader);
    const secFetchSite = c.req.header("Sec-Fetch-Site");
    const hasCookieHeader = (c.req.header("Cookie") ?? "").trim().length > 0;
    const shouldEnforceAllowList = secFetchSite != null || hasCookieHeader;
    const isLiteralNullOrigin = rawOriginHeader?.trim().toLowerCase() === "null";
    if (origin == null) {
      if (
        isBrowserCrossSiteRequestWithoutOrigin(secFetchSite) ||
        (isLiteralNullOrigin && shouldEnforceAllowList)
      ) {
        return fail(c, 403, "CSRF_ORIGIN_DENIED", "Request origin is not allowed.");
      }
      await next();
      return;
    }
    if (
      shouldEnforceAllowList &&
      !isAllowedOrigin(c.env, origin, c.req.url, c.req.header("Host") ?? undefined)
    ) {
      return fail(c, 403, "CSRF_ORIGIN_DENIED", "Request origin is not allowed.");
    }

    await next();
  });
