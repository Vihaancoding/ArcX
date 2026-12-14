// Renders dmg/background.html to dmg/background.png (1x) and dmg/background@2x.png (2x).
// Usage: node dmg/render-background.js   (needs Playwright with Chromium)
const { chromium } = require("playwright");
const path = require("path");

(async () => {
  const browser = await chromium.launch();
  const url = "file://" + path.join(__dirname, "background.html");
  for (const [scale, name] of [[1, "background.png"], [2, "background@2x.png"]]) {
    const page = await browser.newPage({ viewport: { width: 660, height: 520 }, deviceScaleFactor: scale });
    await page.goto(url);
    await page.evaluate(() => document.fonts.ready);
    await page.screenshot({ path: path.join(__dirname, name), clip: { x: 0, y: 0, width: 660, height: 520 } });
    await page.close();
  }
  await browser.close();
})();
