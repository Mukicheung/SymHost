import { defineConfig, devices } from "@playwright/test";
import { execFileSync } from "node:child_process";

process.env.PALIMPSEST_FIXTURE_PORTS ??= execFileSync("../.venv/bin/python", ["-c", "import socket,json; sockets=[socket.socket(),socket.socket()]; [item.bind(('127.0.0.1',0)) for item in sockets]; print(json.dumps([item.getsockname()[1] for item in sockets]))"], { encoding: "utf8" }).trim();
const [frontendPort, backendPort] = JSON.parse(process.env.PALIMPSEST_FIXTURE_PORTS) as number[];
const baseURL = `http://127.0.0.1:${frontendPort}`;

export default defineConfig({
  testDir: "./tests/e2e",
  workers: 1,
  webServer: {
    command: "exec ../.venv/bin/python ../scripts/e2e_fixture_server.py",
    url: `${baseURL}/api/palimpsest/auth/session`,
    env: { PALIMPSEST_FIXTURE_FRONTEND_PORT: String(frontendPort), PALIMPSEST_FIXTURE_BACKEND_PORT: String(backendPort) },
    reuseExistingServer: false,
    timeout: 300_000,
    gracefulShutdown: { signal: "SIGTERM", timeout: 30_000 }
  },
  timeout: 45_000,
  expect: {
    timeout: 10_000
  },
  use: {
    baseURL,
    trace: "retain-on-failure",
    screenshot: "only-on-failure"
  },
  projects: [
    {
      name: "desktop-chrome",
      use: { ...devices["Desktop Chrome"], channel: "chrome" }
    },
    {
      name: "mobile-chrome",
      use: { ...devices["Pixel 7"], channel: "chrome" }
    }
  ]
});
