import js from "@eslint/js";
import globals from "globals";
import tseslint from "typescript-eslint";

export default tseslint.config(
  {
    ignores: [
      "**/node_modules/**",
      "**/.pnpm-store/**",
      "**/.corepack/**",
      "**/.pub-cache/**",
      "**/.dart_tool/**",
      "**/.appdata/**",
      "**/.localappdata/**",
      "**/.tmp/**",
      "**/.xdgconfig/**",
      "**/.wrangler/**",
      "**/dist/**",
      "**/coverage/**",
      "**/build/**",
      "**/worker-configuration.d.ts",
      "apps/flutter_app/**"
    ]
  },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  {
    files: ["**/*.ts", "**/*.tsx", "**/*.mts", "**/*.cts", "**/*.js", "**/*.mjs"],
    languageOptions: {
      ecmaVersion: "latest",
      sourceType: "module",
      globals: {
        ...globals.es2022
      }
    },
    rules: {
      "@typescript-eslint/consistent-type-imports": "error",
      "@typescript-eslint/no-unused-vars": [
        "error",
        {
          "argsIgnorePattern": "^_",
          "varsIgnorePattern": "^_"
        }
      ]
    }
  }
);
