import { describe, expect, it } from "vitest";
import { assertSafeEncryptedHeader } from "../services/crypto-safe";

describe("encrypted header safety checks", () => {
  it("allows encrypted header metadata", () => {
    expect(() =>
      assertSafeEncryptedHeader(
        JSON.stringify({
          version: 1,
          recipients: [
            {
              deviceId: "dev_1",
              encryptedKey: "wrapped-key"
            }
          ]
        })
      )
    ).not.toThrow();
  });

  it("rejects plaintext and private-key-shaped metadata", () => {
    expect(() =>
      assertSafeEncryptedHeader(
        JSON.stringify({
          recipients: [
            {
              deviceId: "dev_1",
              plaintext: "hello"
            }
          ]
        })
      )
    ).toThrow();

    expect(() =>
      assertSafeEncryptedHeader(
        JSON.stringify({
          privateKey: "client-private-key"
        })
      )
    ).toThrow();
  });
});
