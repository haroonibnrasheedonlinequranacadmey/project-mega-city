import { chromium } from "playwright";
import { PNG } from "pngjs";
import fs from "node:fs";

const messages = [];
const errors = [];
let worldReady = false;
let worldReadyMessage = "";
const browser = await chromium.launch({
  headless: true,
  args: [
    "--enable-webgl",
    "--ignore-gpu-blocklist",
    "--use-gl=angle",
    "--use-angle=swiftshader",
    "--disable-dev-shm-usage"
  ]
});

try {
  const page = await browser.newPage({
    viewport: { width: 1280, height: 720 },
    deviceScaleFactor: 1
  });
  // Instrument WebGL before Godot initializes its context.
  await page.addInitScript(() => {
    const diag = { drawArrays: 0, drawElements: 0, drawArraysInstanced: 0, drawElementsInstanced: 0, shaderCompileErrors: [], programLinkErrors: [] };
    window.__megaCityGlDiag = diag;
    for (const contextName of ["WebGLRenderingContext", "WebGL2RenderingContext"]) {
      const proto = window[contextName] && window[contextName].prototype;
      if (!proto) continue;
      for (const method of ["drawArrays", "drawElements", "drawArraysInstanced", "drawElementsInstanced"]) {
        if (typeof proto[method] !== "function") continue;
        const original = proto[method];
        proto[method] = function(...args) {
          diag[method] = (diag[method] || 0) + 1;
          return original.apply(this, args);
        };
      }
      const compileOriginal = proto.compileShader;
      if (compileOriginal) proto.compileShader = function(shader) {
        const result = compileOriginal.call(this, shader);
        if (!this.getShaderParameter(shader, this.COMPILE_STATUS)) diag.shaderCompileErrors.push(this.getShaderInfoLog(shader) || "unknown shader compile error");
        return result;
      };
      const linkOriginal = proto.linkProgram;
      if (linkOriginal) proto.linkProgram = function(program) {
        const result = linkOriginal.call(this, program);
        if (!this.getProgramParameter(program, this.LINK_STATUS)) diag.programLinkErrors.push(this.getProgramInfoLog(program) || "unknown program link error");
        return result;
      };
    }
  });
  page.on("console", message => {
    const value = message.text();
    messages.push(value);
    if (value.includes("MEGA_CITY_WORLD_READY")) {
      worldReady = true;
      worldReadyMessage = value;
    }
    if (message.type() === "error" && !/favicon/i.test(value)) errors.push(value);
  });
  page.on("pageerror", error => errors.push(error.stack || error.message));

  const response = await page.goto("http://127.0.0.1:4173/index.html", {
    waitUntil: "domcontentloaded",
    timeout: 30000
  });
  if (!response || !response.ok()) {
    throw new Error(`Game page HTTP response was ${response?.status() ?? "missing"}`);
  }

  await page.waitForSelector("canvas", { timeout: 30000 });
  await page.waitForTimeout(8000);

  const canvas = page.locator("canvas").first();
  const glInfo = await canvas.evaluate(element => {
    const gl = element.getContext("webgl2") || element.getContext("webgl");
    if (!gl) return { available: false };
    const debug = gl.getExtension("WEBGL_debug_renderer_info");
    return {
      available: true,
      version: gl.getParameter(gl.VERSION),
      shadingLanguage: gl.getParameter(gl.SHADING_LANGUAGE_VERSION),
      renderer: debug ? gl.getParameter(debug.UNMASKED_RENDERER_WEBGL) : "unavailable",
      vendor: debug ? gl.getParameter(debug.UNMASKED_VENDOR_WEBGL) : "unavailable",
      drawingBuffer: [gl.drawingBufferWidth, gl.drawingBufferHeight],
      glError: gl.getError()
    };
  });
  const dimensions = await canvas.evaluate(element => ({
    width: element.width,
    height: element.height,
    cssWidth: element.clientWidth,
    cssHeight: element.clientHeight
  }));
  if (dimensions.width < 640 || dimensions.height < 360 ||
      dimensions.cssWidth < 640 || dimensions.cssHeight < 360) {
    throw new Error(`Godot canvas has invalid dimensions: ${JSON.stringify(dimensions)}`);
  }

  fs.mkdirSync("build", { recursive: true });
  await canvas.screenshot({ path: "build/web-smoke.png" });
  const png = PNG.sync.read(fs.readFileSync("build/web-smoke.png"));
  const glDiagnostic = await page.evaluate(() => {
    const canvas = document.querySelector("canvas");
    const gl = canvas && (canvas.getContext("webgl2") || canvas.getContext("webgl"));
    if (!gl) return { available: false };
    const vertexSource = `#version 300 es
      in vec2 a_position;
      void main() { gl_Position = vec4(a_position, 0.0, 1.0); }`;
    const fragmentSource = `#version 300 es
      precision highp float;
      out vec4 color;
      void main() { color = vec4(1.0, 0.0, 1.0, 1.0); }`;
    const compile = (type, source) => {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader) || "GL shader compilation failed");
      return shader;
    };
    const program = gl.createProgram();
    gl.attachShader(program, compile(gl.VERTEX_SHADER, vertexSource));
    gl.attachShader(program, compile(gl.FRAGMENT_SHADER, fragmentSource));
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program) || "GL program link failed");
    gl.useProgram(program);
    const vao = gl.createVertexArray();
    gl.bindVertexArray(vao);
    const buffer = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-0.9,-0.9, 0.9,-0.9, 0.0,0.9]), gl.STATIC_DRAW);
    const location = gl.getAttribLocation(program, "a_position");
    gl.enableVertexAttribArray(location);
    gl.vertexAttribPointer(location, 2, gl.FLOAT, false, 0, 0);
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.disable(gl.BLEND);
    gl.disable(gl.DEPTH_TEST);
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.finish();
    const pixel = new Uint8Array(4);
    gl.readPixels(Math.floor(canvas.width/2), Math.floor(canvas.height/2), 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
    return {
      available: true,
      testTriangleCenterPixel: Array.from(pixel),
      glError: gl.getError(),
      godotDrawCalls: window.__megaCityGlDiag || null
    };
  });
  console.log("WEB_SMOKE_GL_DRAW_DIAGNOSTIC", JSON.stringify(glDiagnostic));
  const unique = new Set();
  let neutralScenePixels = 0;
  for (let y = Math.floor(png.height * 0.25); y < png.height; y += 4) {
    for (let x = Math.floor(png.width * 0.12); x < png.width * 0.88; x += 4) {
      const offset = (png.width * y + x) * 4;
      const r = png.data[offset], g = png.data[offset + 1], b = png.data[offset + 2];
      unique.add(`${r},${g},${b}`);
      const spread = Math.max(r, g, b) - Math.min(r, g, b);
      if (r > 42 && g > 38 && b > 25 && spread < 105) neutralScenePixels++;
    }
  }

  // The previous pixel-only check was too weak: a sky gradient and a flat
  // ground plane produced enough colors to pass even with no visible city.
  // Require the startup landmark's orange 3D sign in the central game view.
  let orangeLandmarkPixels = 0;
  let magentaProbePixels = 0;
  let greenServerProbePixels = 0;
  for (let y = Math.floor(png.height * 0.20); y < Math.floor(png.height * 0.86); y += 1) {
    for (let x = Math.floor(png.width * 0.30); x < Math.floor(png.width * 0.78); x += 1) {
      const offset = (png.width * y + x) * 4;
      const r = png.data[offset], g = png.data[offset + 1], b = png.data[offset + 2];
      if (r > 145 && r > g * 1.65 && g > b * 1.35) orangeLandmarkPixels++;
      if (r > 120 && b > 100 && r > g * 1.5 && b > g * 1.5) magentaProbePixels++;
      if (g > 145 && g > r * 1.45 && g > b * 1.25) greenServerProbePixels++;
    }
  }
  const meshMatch = worldReadyMessage.match(/city_meshes[=: ]+(\d+)/i);
  const cityMeshCount = meshMatch ? Number(meshMatch[1]) : 0;

  console.log("WEB_SMOKE_GL_CONTEXT", JSON.stringify(glInfo));
  console.log("WEB_SMOKE_BROWSER_ERRORS", JSON.stringify(errors));
  console.log("WEB_SMOKE_BROWSER_MESSAGES", JSON.stringify(messages.slice(-100)));
  console.log("WEB_SMOKE_CANVAS", JSON.stringify(dimensions));
  console.log("WEB_SMOKE_PIXELS", JSON.stringify({
    uniqueColors: unique.size,
    neutralScenePixels,
    orangeLandmarkPixels,
    magentaProbePixels,
    greenServerProbePixels,
    cityMeshCount,
    screenshot: "build/web-smoke.png"
  }));
  console.log("WEB_SMOKE_WORLD_READY", worldReady);
  console.log("WEB_SMOKE_WORLD_DIAGNOSTICS", worldReadyMessage);
  if (!worldReady) {
    console.error("Godot did not emit MEGA_CITY_WORLD_READY. Runtime startup is not confirmed.");
    console.error("Browser messages:", messages.slice(-80).join("\\n"));
    throw new Error("3D world did not reach its ready state in the browser.");
  }
  if (cityMeshCount < 150) {
    throw new Error(`World generated too few city meshes (${cityMeshCount}); city scene may not have built.`);
  }
  if (orangeLandmarkPixels < 100 && greenServerProbePixels < 100) {
    throw new Error(`No 3D world mesh reached the WebGL frame (orange landmark ${orangeLandmarkPixels}, direct server probe ${greenServerProbePixels} pixels). See build/web-smoke.png.`);
  }
  if (unique.size < 100 || neutralScenePixels < 100) {
    throw new Error("Canvas appears blank; scene pixel check failed.");
  }
  if (errors.length) {
    console.error("Browser errors:", errors.join("\\n"));
    throw new Error(`Browser reported ${errors.length} runtime error(s).`);
  }
  console.log("WEB_SMOKE_PASS: Godot world loaded and the WebGL canvas rendered a non-blank scene.");
} finally {
  await browser.close();
}
