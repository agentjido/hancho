import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./tests",
  use: {
    baseURL: process.env.HANCHO_E2E_URL || "http://127.0.0.1:4000",
  },
});
