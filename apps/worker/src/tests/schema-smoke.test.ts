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
    expect(files).toEqual([
      "0001_initial.sql",
      "0002_device_keys_schema_fix.sql",
      "0003_contact_codes.sql",
      "0004_group_and_temporary_rooms.sql",
      "0005_exit_with_history.sql",
      "0006_schema_repair.sql"
    ]);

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
