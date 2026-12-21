import { defineConfig } from "vitest/config";
import { cloudflareTest } from "@cloudflare/vitest-plugin";

// Tests run inside workerd (Miniflare) with local R2 / Durable Object / rate-limit bindings.
// All identifiers below are obviously fake test fixtures, not real Apple IDs or domains.
export default defineConfig({
  plugins: [
    cloudflareTest({
      wrangler: { configPath: "./wrangler.jsonc" },
      miniflare: {
        bindings: {
          PUBLIC_BASE_URL: "https://layer.test",
          APPLE_TEAM_ID: "TESTTEAM01",
          APP_BUNDLE_ID: "com.example.layer.test",
          APP_STORE_ID: "0000000000",
          POST_LIMIT_PER_HOUR: "1000",
          UPLOAD_TOKEN: "ut_test_upload_token_fixture_0123456789",
          ADMIN_TOKEN: "admin_test_token_fixture_0123456789abc",
        },
      },
    }),
  ],
});
