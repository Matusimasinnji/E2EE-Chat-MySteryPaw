import { readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const migrationsDir = join(
  fileURLToPath(new URL(".", import.meta.url)),
  "../../../../packages/db/migrations"
);

describe("database migration smoke checks", () => {
  it("runs all numbered migrations in order and contains required columns", () => {
    const files = readdirSync(migrationsDir)
      .filter((file) => /^\d{4}_.+\.sql$/.test(file))
      .sort();
    expect(files.length).toBeGreaterThan(0);

    const migrationNumbers = Array.from(
      new Set(files.map((file) => Number(file.slice(0, 4))))
    );
    expect(migrationNumbers).toEqual(
      Array.from({ length: migrationNumbers.length }, (_, index) => index + 1)
    );

    const sql = files
      .map((file) => readFileSync(join(migrationsDir, file), "utf8"))
      .join("\n");
    for (const expected of [
      "kind",
      "current_key_version",
      "allow_retain_history_on_leave",
      "retain_history",
      "temp_alias",
      "key_version",
      "public_fingerprint",
      "key_signature"
    ]) {
      expect(sql).toContain(expected);
    }
  });
});
