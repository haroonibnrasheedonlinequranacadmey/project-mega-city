import { chromium } from "playwright";
import { PNG } from "pngjs";
import fs from "node:fs";

const browser = await chromium.launch({
  headless: true,
  args: ["--enable-webgl", "--ignore-gpu-blocklist", "--use-gl=angle", "--use-angle=swiftshader", "--disable-dev-shm-usage"]
});

try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 720 }, deviceScaleFactor: 1 });
  const errors = [];
  page.on("pageerror", error => errors.push(error.stack || error.message));
  page.on("console", message => {
    if (message.type() === "error" && !/favicon/i.test(message.text())) errors.push(message.text());
  });

  const response = await page.goto("http://127.0.0.1:4173/render-probe/index.html", {
    waitUntil: "domcontentloaded",
    timeout: 30000
  });
  if (!response?.ok()) throw new Error(`Standalone Godot renderer probe HTTP status: ${response?.status() ?? "missing"}`);
  const canvas = page.locator("canvas").first();
  await canvas.waitFor({ state: "visible", timeout: 30000 });
  await page.waitForTimeout(5000);

  fs.mkdirSync("build", { recursive: true });
  await canvas.screenshot({ path: "build/renderer-probe.png" });
  const png = PNG.sync.read(fs.readFileSync("build/renderer-probe.png"));
  let orangePixels = 0;
  let nonBackgroundPixels = 0;
  for (let y = 100; y < png.height - 30; y++) {
    for (let x = 250; x < png.width - 250; x++) {
      const i = (png.width * y + x) * 4;
      const r = png.data[i], g = png.data[i+1], b = png.data[i+2];
      if (r > 150 && r > g * 1.6 && r > b * 1.5) orangePixels++;
      if (Math.max(r,g,b) - Math.min(r,g,b) > 35) nonBackgroundPixels++;
    }
  }

  const glInfo = await canvas.evaluate(el => {
    const gl = el.getContext("webgl2") || el.getContext("webgl");
    if (!gl) return { available: false };
    const ext = gl.getExtension("WEBGL_debug_renderer_info");
    return {
      available: true,
      version: gl.getParameter(gl.VERSION),
      renderer: ext ? gl.getParameter(ext.UNMASKED_RENDERER_WEBGL) : "unknown",
      drawingBuffer: [gl.drawingBufferWidth, gl.drawingBufferHeight],
      error: gl.getError()
    };
  });

  console.log("MINIMAL_3D_WEBGL_INFO", JSON.stringify(glInfo));
  console.log("MINIMAL_3D_PIXEL_COUNTS", JSON.stringify({ orangePixels, nonBackgroundPixels, screenshot: "build/renderer-probe.png" }));
  console.log("MINIMAL_3D_BROWSER_ERRORS", JSON.stringify(errors));
  if (!glInfo.available || glInfo.error !== 0) throw new Error("The standalone probe did not get a clean WebGL context.");
  if (orangePixels < 500 || nonBackgroundPixels < 1000) {
    throw new Error(`Standalone Godot 3D box did not render in Chromium (orange=${orangePixels}, varied=${nonBackgroundPixels}).`);
  }
  if (errors.length) throw new Error(`Standalone renderer probe had browser errors: ${errors.join("; ")}`);
  console.log("MINIMAL_3D_WEBGL_PASS");
} finally {
  await browser.close();
}
