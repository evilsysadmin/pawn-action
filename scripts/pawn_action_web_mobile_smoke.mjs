import { createRequire } from 'node:module';
import { mkdir, writeFile } from 'node:fs/promises';

const requireFromE2e = createRequire(new URL('../e2e/package.json', import.meta.url));
const { chromium } = requireFromE2e('playwright');
const indexUrl = process.env.PAWN_ACTION_WEB_INDEX_URL ||
  'http://127.0.0.1:4179/index.html?stage=industrial_front_v1';
const outputDir = process.env.PAWN_SLUG_CAPTURE_DIR || '/tmp/pawn-action-mobile';
const viewport = { width: 915, height: 412 };
// Match the intended protected Pages game policy: WASM compilation is allowed,
// JavaScript string evaluation is not. Remote artwork is restricted to its
// reviewed existing origin. Apply only to the local game document under test.
const protectedCsp = "default-src 'self'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'; script-src 'self' blob: 'unsafe-inline' 'wasm-unsafe-eval'; connect-src 'self' https://assets.chess-studio.shadowops.dpdns.org; worker-src 'self' blob:; img-src 'self' data:; style-src 'self' 'unsafe-inline'";
async function enforceProtectedPolicy(context) {
  const target = new URL(indexUrl);
  await context.route(url => url.origin === target.origin && url.pathname === target.pathname, async route => {
    if (route.request().resourceType() !== 'document') return route.continue();
    const response = await route.fetch();
    await route.fulfill({ response, headers: {
      ...response.headers(), 'content-security-policy': protectedCsp,
    }});
  });
}

await mkdir(outputDir, { recursive: true });
const browser = await chromium.launch({ headless: true });
const context = await browser.newContext({
  viewport, isMobile: true, hasTouch: true, deviceScaleFactor: 1,
});
await enforceProtectedPolicy(context);
const page = await context.newPage();
const pageErrors = [];
page.on('pageerror', (error) => pageErrors.push(String(error)));
await page.addInitScript(() => {
  window.__pawnActionEvents = [];
  window.addEventListener('message', (event) => {
    if (event.data?.source === 'pawn-slug-godot') {
      window.__pawnActionEvents.push(String(event.data.type || ''));
    }
  });
});

async function boot({ reload = false } = {}) {
  if (reload) {
    await page.reload({ waitUntil: 'domcontentloaded', timeout: 45_000 });
  } else {
    await page.goto(indexUrl, { waitUntil: 'domcontentloaded', timeout: 45_000 });
  }
  await page.waitForSelector('canvas.is-ready', { state: 'visible', timeout: 60_000 });
  await page.waitForFunction(
    () => window.__pawnActionEvents?.includes('ready'),
    null, { timeout: 60_000 },
  );
  const status = await page.evaluate(() => ({
    touch: navigator.maxTouchPoints,
    width: innerWidth,
    height: innerHeight,
    events: window.__pawnActionEvents,
  }));
  if (status.touch < 1 || status.width <= status.height) {
    throw new Error('Invalid mobile landscape context: ' + JSON.stringify(status));
  }
  return status;
}

// Real Chrome compositor touch input, held through Godot physics ticks.
// Positions reflect the three supported Godot content-stretch projections.
// Never inject fake Godot actions: the 'player-fired' bridge event is required.
async function fireViaTouch() {
  const client = await context.newCDPSession(page);
  const w = viewport.width;
  const h = viewport.height;
  const scale = h / 720;
  const letterbox = (w - 1280 * scale) / 2;
  const targets = [
    { x: w - 90, y: h - 88, layout: 'viewport' },
    { x: letterbox + (1280 - 90) * scale, y: h - 88 * scale, layout: 'letterbox' },
    { x: w - 90 * scale, y: h - 88 * scale, layout: 'expanded' },
  ];
  try {
    for (const target of targets) {
      const before = await page.evaluate(() =>
        window.__pawnActionEvents.filter((type) => type === 'player-fired').length);
      await client.send('Input.dispatchTouchEvent', {
        type: 'touchStart',
        touchPoints: [{ id: 1, x: Math.round(target.x), y: Math.round(target.y) }],
      });
      try {
        await page.waitForTimeout(650);
      } finally {
        await client.send('Input.dispatchTouchEvent', {
          type: 'touchEnd', touchPoints: [],
        });
      }
      const after = await page.evaluate(() =>
        window.__pawnActionEvents.filter((type) => type === 'player-fired').length);
      if (after > before) return { target, shots: after - before };
    }
    throw new Error('Held touchscreen FIRE never emitted player-fired from Godot');
  } finally {
    await client.detach();
  }
}


/* Real Chromium touch beyond FIRE: the actual Godot grenade signal must fire.
 * Positions cover viewport, 16:9 letterbox and expanded canvas layouts. */
async function grenadeViaTouch() {
  const client = await context.newCDPSession(page);
  const w = viewport.width;
  const h = viewport.height;
  const scale = h / 720;
  const letterbox = (w - 1280 * scale) / 2;
  const targets = [
    { x: w - 84, y: h - 173, layout: 'viewport' },
    { x: letterbox + 1196 * scale, y: 547 * scale, layout: 'letterbox' },
    { x: w - 84 * scale, y: h - 173 * scale, layout: 'expanded' },
  ];
  try {
    for (const target of targets) {
      const before = await page.evaluate(() => ({
        grenades: window.__pawnActionEvents.filter((type) => type === 'grenade-thrown').length,
        shots: window.__pawnActionEvents.filter((type) => type === 'player-fired').length,
      }));
      await client.send('Input.dispatchTouchEvent', {
        type: 'touchStart',
        touchPoints: [{ id: 1, x: Math.round(target.x), y: Math.round(target.y) }],
      });
      try {
        await page.waitForTimeout(380);
      } finally {
        await client.send('Input.dispatchTouchEvent', {
          type: 'touchEnd', touchPoints: [],
        });
      }
      const after = await page.evaluate(() => ({
        grenades: window.__pawnActionEvents.filter((type) => type === 'grenade-thrown').length,
        shots: window.__pawnActionEvents.filter((type) => type === 'player-fired').length,
      }));
      if (after.grenades > before.grenades) {
        // Prior layout probes may hit an unrelated control; only a touch
        // that actually throws a grenade is evidence about GR isolation.
        if (after.shots !== before.shots) {
          throw new Error('Touch GR also fired an unintended bullet: ' +
            JSON.stringify({ before, after, target }));
        }
        return { target, throws: after.grenades - before.grenades,
          unwantedShots: 0 };
      }
    }
    throw new Error('Held touchscreen GR never emitted grenade-thrown from Godot');
  } finally {
    await client.detach();
  }
}

// Hybrid touchscreen + physical mouse: an actual browser mouse must still
// fire on the canvas, even when the virtual mobile buttons are active.
// This detects the earlier regression where _mouse_can_fire() blocked all
// mouse input whenever TouchControls.is_touch_enabled() was true.
async function mouseFireOnTouchDevice() {
  await page.locator('canvas').focus();
  const center = { x: Math.round(viewport.width * 0.50),
    y: Math.round(viewport.height * 0.40) };
  const before = await page.evaluate(() =>
    window.__pawnActionEvents.filter((type) => type === 'player-fired').length);
  await page.mouse.move(center.x, center.y);
  await page.mouse.down({ button: 'left' });
  try {
    await page.waitForTimeout(350);
  } finally {
    await page.mouse.up({ button: 'left' });
  }
  const after = await page.evaluate(() =>
    window.__pawnActionEvents.filter((type) => type === 'player-fired').length);
  if (after <= before) {
    throw new Error('Physical mouse click cannot fire on a touch-capable device');
  }
  return { point: center, shots: after - before, touchEnabled: true };
}

// Read the actual browser compositor pixels, not just the canvas CSS box:
// a canvas can fill the page while Godot renders internal black bars.
async function assertRenderedEdges(targetPage, name) {
  const shot = await targetPage.screenshot({path: outputDir + '/' + name + '.png'});
  const edges = await targetPage.evaluate(async (data) => {
    const img = new Image();
    img.src = 'data:image/png;base64,' + data;
    await img.decode();
    const sample = document.createElement('canvas');
    sample.width = img.width;
    sample.height = img.height;
    const ctx = sample.getContext('2d');
    ctx.drawImage(img, 0, 0);
    const lit = (x, y) => {
      const p = ctx.getImageData(Math.round(x), Math.round(y), 1, 1).data;
      return Math.max(p[0], p[1], p[2]) > 8;
    };
    const fractions = [0.2, 0.35, 0.5, 0.65, 0.8];
    return {
      left: fractions.filter(f => lit(3, f * (img.height - 1))).length,
      right: fractions.filter(f => lit(img.width - 4, f * (img.height - 1))).length,
      top: fractions.filter(f => lit(f * (img.width - 1), 3)).length,
      bottom: fractions.filter(f => lit(f * (img.width - 1), img.height - 4)).length,
    };
  }, shot.toString('base64'));
  if (Object.values(edges).some(count => count < 2)) {
    throw new Error('Unrendered viewport edge: ' + name + ' ' + JSON.stringify(edges));
  }
  return {phase: name, edges};
}

const results = { schema: 1, viewport, phases: [] };
try {
  results.phases.push({ phase: 'cold', ...await boot() });
  results.phases.push(await assertRenderedEdges(page, 'mobile-landscape-ready'));

  results.phases.push({ phase: 'touch-fire', ...await fireViaTouch() });
  await page.screenshot({ path: outputDir + '/mobile-landscape-fire.png' });

  results.phases.push({ phase: 'touch-grenade', ...await grenadeViaTouch() });
  await page.screenshot({ path: outputDir + '/mobile-landscape-grenade.png' });

  results.phases.push({ phase: 'mouse-fire-on-touch-device',
    ...await mouseFireOnTouchDevice() });

  results.phases.push({ phase: 'reload', ...await boot({ reload: true }) });
  results.phases.push({ phase: 'touch-fire-after-reload', ...await fireViaTouch() });
  await page.screenshot({ path: outputDir + '/mobile-landscape-reload.png' });

  // A desktop window must fill wide and tall layouts, including live resize.
  const desktopContext = await browser.newContext({ viewport: {width: 1600, height: 800}, deviceScaleFactor: 1 });
  await enforceProtectedPolicy(desktopContext);
  try {
    const desktopPage = await desktopContext.newPage();
    desktopPage.on('pageerror', error => pageErrors.push(String(error)));
    await desktopPage.goto(indexUrl, {waitUntil: 'domcontentloaded', timeout: 45_000});
    await desktopPage.waitForSelector('canvas.is-ready', {state: 'visible', timeout: 60_000});
    results.phases.push(await assertRenderedEdges(desktopPage, 'desktop-wide-ready'));
    await desktopPage.setViewportSize({width: 1000, height: 800});
    await desktopPage.waitForTimeout(500);
    results.phases.push(await assertRenderedEdges(desktopPage, 'desktop-tall-resize'));
  } finally {
    await desktopContext.close();
  }

  // Godot opens its mobile Web window fullscreen. Chromium rejects resizing
  // that window in place, so use a fresh real portrait mobile context.
  const portraitContext = await browser.newContext({
    viewport: { width: 390, height: 844 },
    isMobile: true, hasTouch: true, deviceScaleFactor: 1,
  });
  await enforceProtectedPolicy(portraitContext);
  const portraitPage = await portraitContext.newPage();
  portraitPage.on('pageerror', (error) => pageErrors.push(String(error)));
  await portraitPage.goto(indexUrl, { waitUntil: 'domcontentloaded', timeout: 45_000 });
  await portraitPage.waitForSelector('canvas.is-ready', { state: 'visible', timeout: 60_000 });
  await portraitPage.screenshot({ path: outputDir + '/mobile-portrait-rotate.png' });
  const portrait = await portraitPage.evaluate(() => {
    const notice = document.getElementById('rotate-notice');
    return {
      width: innerWidth,
      height: innerHeight,
      orientationBlocked: document.documentElement.classList.contains('pawn-action-portrait'),
      noticeVisible: Boolean(notice && getComputedStyle(notice).display !== 'none'),
      noticeOnTop: Boolean(document.elementFromPoint(innerWidth / 2, innerHeight / 2)?.closest('#rotate-notice')),
      fullscreenElement: document.fullscreenElement?.id || null,
      noticeText: notice?.textContent?.replace(/\s+/g, ' ').trim() || '',
      canvasTouchDisabled: getComputedStyle(document.getElementById('canvas')).pointerEvents === 'none',
    };
  });
  await portraitContext.close();
  if (
    portrait.width >= portrait.height ||
    !portrait.orientationBlocked ||
    !portrait.noticeVisible ||
    !portrait.noticeOnTop ||
    portrait.fullscreenElement !== null ||
    !portrait.noticeText.includes('GIRA EL MÓVIL') ||
    !portrait.canvasTouchDisabled
  ) {
    throw new Error('Portrait touch guidance not active: ' + JSON.stringify(portrait));
  }
  results.phases.push({ phase: 'portrait', ...portrait });

  if (pageErrors.length > 0) {
    throw new Error('Mobile JS errors: ' + JSON.stringify(pageErrors));
  }
  console.log(JSON.stringify(results));
} catch (error) {
  results.error = String(error);
  console.error(results.error);
  await page.screenshot({ path: outputDir + '/mobile-failure.png' }).catch(() => {});
  process.exitCode = 1;
} finally {
  results.pageErrors = pageErrors;
  await writeFile(
    outputDir + '/mobile-web-smoke.json',
    JSON.stringify(results, null, 2) + '\n',
  );
  await browser.close();
}
