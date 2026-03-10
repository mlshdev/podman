const { chromium } = require("playwright-core");

const PORT = parseInt(process.env.PLAYWRIGHT_PORT || "3000", 10);
const HOST = "0.0.0.0";

async function startServer() {
  const launchOptions = {
    headless: true,
    args: ["--no-sandbox", "--disable-setuid-sandbox"],
  };

  if (process.env.SOCKS5_PROXY) {
    launchOptions.proxy = {
      server: process.env.SOCKS5_PROXY,
    };
    if (process.env.SOCKS5_USERNAME) {
      launchOptions.proxy.username = process.env.SOCKS5_USERNAME;
    }
    if (process.env.SOCKS5_PASSWORD) {
      launchOptions.proxy.password = process.env.SOCKS5_PASSWORD;
    }
  }

  const server = await chromium.launchServer({
    ...launchOptions,
    host: HOST,
    port: PORT,
  });

  console.log("Playwright browser server started");
  console.log("WebSocket endpoint: " + server.wsEndpoint());

  process.on("SIGINT", async () => {
    await server.close();
    process.exit(0);
  });

  process.on("SIGTERM", async () => {
    await server.close();
    process.exit(0);
  });
}

startServer().catch((err) => {
  console.error("Failed to start Playwright server:", err);
  process.exit(1);
});
