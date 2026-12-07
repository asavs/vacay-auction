import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// Dev: `bun run dev` serves the app and proxies /api to the Rust backend.
// Prod: `bun run build` writes web/dist, which the backend serves at /.
export default defineConfig({
  plugins: [react()],
  server: {
    proxy: {
      "/art": "http://localhost:18427",
      "/api": "http://localhost:18427",
      "/feeds": "http://localhost:18427",
    },
  },
  build: {
    outDir: "dist",
    emptyOutDir: true,
  },
});
