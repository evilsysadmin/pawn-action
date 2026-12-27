import { createRequire } from 'node:module';
import { mkdir, writeFile, readFile, mkdtemp, rm } from 'node:fs/promises';
import { createServer } from 'node:https';
import { execFileSync } from 'node:child_process';
import { X509Certificate, createHash } from 'node:crypto';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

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
// Godot may catch a JS eval failure without emitting pageerror. Never let
// the protected document silently lose art or other bridge functionality.
page.on('console', message => {
  if (/refused to evaluate a string|unsafe-eval.*content security policy|content security policy.*unsafe-eval/i.test(message.text())) {
    pageErrors.push('Forbidden JS evaluation: ' + message.text());
  }
});
await page.addInitScript(() => {
  // Isolate touchscreen mechanics from real combat during this one mobile
  // capture. The separate persistence and gameplay runs keep the full squad.
  window.__pawnSlugVisualProbeX = 110;
  window.__pawnSlugVisualProbeCalmRadius = 1800;
  window.__pawnActionEvents = [];
  window.__pawnActionEvalViolations = [];
  window.addEventListener('securitypolicyviolation', event => {
    if (event.blockedURI === 'eval') window.__pawnActionEvalViolations.push(event.effectiveDirective);
  });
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
    bridgeOrigin: window.pawnActionBridge?.currentOrigin(),
    evalViolations: window.__pawnActionEvalViolations,
  }));
  if (status.bridgeOrigin !== new URL(indexUrl).origin || status.evalViolations.length) {
    throw new Error('Protected origin bridge failed: ' + JSON.stringify(status));
  }
  if (status.touch < 1 || status.width <= status.height) {
    throw new Error('Invalid mobile landscape context: ' + JSON.stringify(status));
  }
  return status;
}

// The runtime now has a single expanded, aspect-preserving projection.
// Derive control centers from the actual canvas CSS size and the authored
// logical bottom/right offsets. Never probe old layouts: a wrong touch can
// toggle pause or change weapon before the intended action.
async function expandedTarget(right, bottom) {
  const box = await page.locator('canvas').boundingBox();
  if (!box || box.width <= 0 || box.height <= 0) throw new Error('Missing canvas geometry');
  const scale = Math.min(box.width / 1280, box.height / 720);
  return {x: Math.round(box.x + box.width - right * scale),
    y: Math.round(box.y + box.height - bottom * scale), layout: 'expanded'};
}

async function holdTouch(target, duration) {
  const client = await context.newCDPSession(page);
  try {
    await client.send('Input.dispatchTouchEvent', {
      type: 'touchStart', touchPoints: [{id: 1, x: target.x, y: target.y}],
    });
    try {
      await page.waitForTimeout(duration);
    } finally {
      await client.send('Input.dispatchTouchEvent', {type: 'touchEnd', touchPoints: []});
    }
  } finally {
    await client.detach();
  }
}

async function actionCounts() {
  return page.evaluate(() => ({
    grenades: window.__pawnActionEvents.filter(type => type === 'grenade-thrown').length,
    shots: window.__pawnActionEvents.filter(type => type === 'player-fired').length,
  }));
}

async function waitForPlayerRespawn() {
  // The squad can kill Matthias during the real-browser capture. A dead player
  // must not fire: wait for an actual respawn instead of racing that state.
  await page.waitForFunction(() => {
    const events = window.__pawnActionEvents || [];
    return events.lastIndexOf('player-death') <= events.lastIndexOf('player-respawn');
  }, null, {timeout: 15_000});
}

async function fireViaTouch() {
  await waitForPlayerRespawn();
  const target = await expandedTarget(90, 88);
  const before = await actionCounts();
  await holdTouch(target, 650);
  const after = await actionCounts();
  if (after.shots <= before.shots || after.grenades !== before.grenades) {
    throw new Error('Expanded FIRE touch failed: ' + JSON.stringify({target, before, after}));
  }
  return {target, shots: after.shots - before.shots};
}

async function grenadeViaTouch() {
  const target = await expandedTarget(84, 173);
  const before = await actionCounts();
  await holdTouch(target, 380);
  const after = await actionCounts();
  if (after.grenades <= before.grenades || after.shots !== before.shots) {
    throw new Error('Expanded GR touch failed: ' + JSON.stringify({target, before, after}));
  }
  return {target, throws: after.grenades - before.grenades, unwantedShots: 0};
}

// Real browser multi-touch: two independent contacts must reach the actual
// exported Godot runtime; cancelling the gesture must release both holds.
async function simultaneousFireAndGrenade() {
  const fire = await expandedTarget(90, 88);
  const grenade = await expandedTarget(84, 173);
  const before = await actionCounts();
  const client = await context.newCDPSession(page);
  let after;
  try {
    await client.send('Input.dispatchTouchEvent', {
      type: 'touchStart', touchPoints: [{id: 1, x: fire.x, y: fire.y},
        {id: 2, x: grenade.x, y: grenade.y}],
    });
    try {
      await page.waitForFunction(counts => {
        const events = window.__pawnActionEvents;
        return events.filter(e => e === 'player-fired').length > counts.shots &&
          events.filter(e => e === 'grenade-thrown').length > counts.grenades;
      }, before, {timeout: 5000});
      after = await actionCounts();
    } finally {
      await client.send('Input.dispatchTouchEvent', {type: 'touchCancel', touchPoints: []});
    }
  } finally {
    await client.detach();
  }
  // Allow the event bridge to deliver anything already emitted, then prove
  // no further shot occurs with the fingers cancelled.
  await page.waitForTimeout(250);
  const settled = await actionCounts();
  await page.waitForTimeout(700);
  const idle = await actionCounts();
  if (idle.shots !== settled.shots || idle.grenades !== settled.grenades) {
    throw new Error('Cancelled multi-touch left a held action: ' + JSON.stringify({settled, idle}));
  }
  const recovered = await fireViaTouch();
  return {fire, grenade, shots: after.shots - before.shots,
    throws: after.grenades - before.grenades, cancelReleased: true,
    recoveryShots: recovered.shots};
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
  const box = await targetPage.evaluate(() => {
    const canvas = document.getElementById('canvas');
    const rect = canvas.getBoundingClientRect();
    return { x: rect.x, y: rect.y, width: rect.width, height: rect.height,
      viewportWidth: innerWidth, viewportHeight: innerHeight,
      bufferWidth: canvas.width, bufferHeight: canvas.height };
  });
  if (Math.abs(box.x) > 1 || Math.abs(box.y) > 1 ||
      Math.abs(box.width - box.viewportWidth) > 1 ||
      Math.abs(box.height - box.viewportHeight) > 1 ||
      Math.abs(box.bufferWidth / box.bufferHeight - box.width / box.height) > 0.02) {
    throw new Error('Canvas does not fill the viewport without distortion: ' + name + ' ' + JSON.stringify(box));
  }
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
  return {phase: name, edges, box};
}

// Run the actual Web export at a wholly intercepted staging origin. This
// checks the staging-only runtime path under CSP, without contacting staging,
// using credentials, or pretending a fixture is approved sprite artwork.
async function assertProtectedCrouchRequests() {
  const local = new URL(indexUrl);
  const origin = 'https://staging.pawnaction.shadowops.dpdns.org';
  const weapons = ['pistol', 'machinegun', 'shotgun', 'panzerfaust'];
  const cdnOrigin = 'https://assets.chess-studio.shadowops.dpdns.org';
  const atlasDirectory = '/pawn-slug-godot/releases/f9134382bb1adb60/pawn_slug_godot_atlases_v2/';
  // Mirrors the production V6_ATLAS_SHA256 in matthias_art.gd.
  const atlasDigests = {
    pistol: 'f07fa7f1493e27ebbe7d5734e9389e08e69d911ff53a5365048dc15cfd44bfbf',
    machinegun: 'cd3dcb3bde1dba13e5251873ab7dc28054d24671f0fcf5a1952f3c27f9733cbb',
    shotgun: '58e32c39e21a1aab121eb7cfe59ddb146de1f61416db63a4191ac7adedcbcf65',
    panzerfaust: '26823f87f27ea4fa60fe4173137e9135215c37dc3bf955ab0cd0ffbb192f7c90',
  };
  const atlases = new Map(await Promise.all(weapons.map(async weapon => {
    const path = atlasDirectory + 'matthias_' + weapon + '_godot_strict_8x11_256_v6.png';
    const response = await fetch(cdnOrigin + path, {redirect: 'error', signal: AbortSignal.timeout(45_000)});
    if (!response.ok) throw new Error('Canonical fixture atlas ' + weapon + ': HTTP ' + response.status);
    const bytes = Buffer.from(await response.arrayBuffer());
    if (createHash('sha256').update(bytes).digest('hex') !== atlasDigests[weapon]) {
      throw new Error('Canonical fixture atlas hash mismatch: ' + weapon);
    }
    return [path, bytes];
  })));
  const servedAtlases = new Set();
  const paths = weapons.map(w => '/art/matthias/crouch-walk-v6/' + w + '.png');
  const target = new URL(local.pathname + '?stage=industrial_front_v1', origin);
  if (local.protocol !== 'http:' || local.hostname !== '127.0.0.1') {
    throw new Error('Protected crouch fixture requires a local HTTP export');
  }
  const fixtureDir = await mkdtemp(join(tmpdir(), 'pawn-crouch-ci-'));
  let fixture, isolatedBrowser;
  const requested = new Set();
  const cookieSeen = new Set();
  const failed = new Set();
  const errors = [];
  try {
    // Playwright routing does not cover every Chromium subsystem (notably
    // AudioWorklet). Resolve the production-shaped hostname to a private
    // loopback TLS server in a separate browser process. Only this fixture
    // and its digest-verified CDN mirror resolve. Nothing reaches staging.
    const host = new URL(origin).hostname;
    const cdnHost = new URL(cdnOrigin).hostname;
    const keyPath = join(fixtureDir, 'key.pem');
    const certPath = join(fixtureDir, 'cert.pem');
    execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes',
      '-days', '1', '-subj', '/CN=' + host, '-addext', 'subjectAltName=DNS:' + host + ',DNS:' + cdnHost,
      '-keyout', keyPath, '-out', certPath], {stdio: 'ignore'});
    const cert = await readFile(certPath);
    const pin = createHash('sha256').update(new X509Certificate(cert).publicKey.export({
      type: 'spki', format: 'der',
    })).digest('base64');
    fixture = createServer({key: await readFile(keyPath), cert}, async (req, res) => {
      try {
        if (!req.url?.startsWith('/') || req.url.startsWith('//')) {
          res.writeHead(400).end();
          return;
        }
        if (req.headers.host === cdnHost) {
          const atlas = req.method === 'GET' ? atlases.get(req.url) : undefined;
          if (!atlas) {
            res.writeHead(404).end();
            return;
          }
          servedAtlases.add(req.url);
          res.writeHead(200, {
            'access-control-allow-origin': origin,
            'content-type': 'image/png',
            'content-length': atlas.length,
          }).end(atlas);
          return;
        }
        if (req.headers.host !== host) {
          res.writeHead(400).end();
          return;
        }
        const url = new URL(req.url, origin);
        if (url.origin !== origin) {
          res.writeHead(400).end();
          return;
        }
        if (paths.includes(url.pathname) && !url.search && req.method === 'GET') {
          requested.add(url.pathname);
          if ((req.headers.cookie || '').split(';').some(v => v.trim() === 'pawn_crouch_ci=fixture')) {
            cookieSeen.add(url.pathname);
          }
          res.writeHead(401, {'content-type': 'application/json'}).end('{"error":"authentication_required"}');
          return;
        }
        if (url.pathname.startsWith('/art/')) {
          res.writeHead(404).end();
          return;
        }
        if (req.method !== 'GET' && req.method !== 'HEAD') {
          res.writeHead(405).end();
          return;
        }
        // Only local CI output; no cookies, credentials or other request
        // headers forwarded, and no redirect may escape the loopback export.
        const source = new URL(local.origin);
        source.pathname = url.pathname;
        source.search = url.search;
        const response = await fetch(source.href, {method: req.method, redirect: 'manual'});
        if (response.status >= 300 && response.status < 400) {
          throw new Error('Unexpected local export redirect: ' + url.pathname);
        }
        const headers = {};
        for (const name of ['content-type', 'cross-origin-opener-policy',
          'cross-origin-embedder-policy', 'cross-origin-resource-policy']) {
          if (response.headers.has(name)) headers[name] = response.headers.get(name);
        }
        if (url.pathname === local.pathname) headers['content-security-policy'] = protectedCsp;
        const body = Buffer.from(await response.arrayBuffer());
        res.writeHead(response.status, headers).end(body);
      } catch (error) {
        errors.push('Local fixture: ' + String(error));
        if (!res.headersSent) res.writeHead(502);
        res.end();
      }
    });
    await new Promise((resolve, reject) => {
      fixture.once('error', reject);
      fixture.listen(0, '127.0.0.1', resolve);
    });
    const loopback = '127.0.0.1:' + fixture.address().port;
    isolatedBrowser = await chromium.launch({headless: true, args: [
      '--no-proxy-server',
      '--host-resolver-rules=MAP ' + host + ' ' + loopback + ', MAP ' + cdnHost + ' ' + loopback + ', MAP * ~NOTFOUND',
      '--ignore-certificate-errors-spki-list=' + pin,
    ]});
    const isolated = await isolatedBrowser.newContext({
      viewport: {width: 1280, height: 720}, serviceWorkers: 'block',
    });
    // Non-secret sentinel only, scoped to this disposable context.
    await isolated.addCookies([{ name: 'pawn_crouch_ci', value: 'fixture', url: origin, secure: true, httpOnly: true, sameSite: 'Strict' }]);
    const run = await isolated.newPage();
    await run.addInitScript(() => {
      window.__crouchCiEvents = [];
      window.__crouchCiEvalViolations = [];
      window.addEventListener('message', e => {
        if (e.data?.source === 'pawn-slug-godot') window.__crouchCiEvents.push(e.data.type);
      });
      window.addEventListener('securitypolicyviolation', e => {
        if (e.blockedURI === 'eval') window.__crouchCiEvalViolations.push(e.effectiveDirective);
      });
    });
    run.on('pageerror', e => errors.push(String(e)));
    run.on('console', message => {
      const match = /^Matthias crouch-walk unavailable: weapon=(pistol|machinegun|shotgun|panzerfaust) result=\d+ http=401$/.exec(message.text());
      if (match) failed.add(match[1]);
      if (/refused to evaluate a string|unsafe-eval.*content security policy|content security policy.*unsafe-eval/i.test(message.text())) errors.push('Forbidden JS evaluation');
    });
    const responses = paths.map(p => run.waitForResponse(r => r.url() === origin + p && r.status() === 401, {timeout: 120000}));
    try {
      await Promise.all([run.goto(target.href, {waitUntil:'domcontentloaded', timeout:45000}), ...responses]);
    } catch (error) {
      throw new Error('Protected crouch transport did not complete: ' + JSON.stringify({
        servedAtlases: [...servedAtlases], requested: [...requested], errors,
      }), {cause: error});
    }
    await run.waitForSelector('canvas.is-ready', {state:'visible', timeout:60000});
    await run.waitForFunction(() => window.__crouchCiEvents.includes('ready'), null, {timeout:60000});
    // Wait for Godot's HTTPRequest completion callbacks, not merely network I/O.
    for (let attempt = 0; attempt < 50 && failed.size !== weapons.length; attempt++) await run.waitForTimeout(100);
    const violations = await run.evaluate(() => window.__crouchCiEvalViolations);
    if (servedAtlases.size !== weapons.length || requested.size !== weapons.length ||
        cookieSeen.size !== weapons.length || failed.size !== weapons.length || errors.length || violations.length) {
      throw new Error('Protected crouch transport failed: ' + JSON.stringify({servedAtlases: [...servedAtlases], requested:[...requested], cookieSeen:[...cookieSeen], failed:[...failed], errors, violations}));
    }
    return {phase:'protected-crouch-transport', requested:4, sameOriginCookie:4, rejected401:4, actualWebExport:true, simulatedDelivery:true};
  } finally {
    try {
      await isolatedBrowser?.close();
    } finally {
      if (fixture?.listening) await new Promise(resolve => fixture.close(resolve));
      await rm(fixtureDir, {recursive: true, force: true});
    }
  }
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
  results.phases.push({ phase: 'simultaneous-fire-grenade-cancel',
    ...await simultaneousFireAndGrenade() });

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
    await desktopPage.setViewportSize({width: 1920, height: 1080});
    await desktopPage.waitForTimeout(500);
    results.phases.push(await assertRenderedEdges(desktopPage, 'desktop-full-hd-resize'));
    await desktopPage.setViewportSize({width: 2560, height: 1080});
    await desktopPage.waitForTimeout(500);
    results.phases.push(await assertRenderedEdges(desktopPage, 'desktop-ultrawide-resize'));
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

  // A real active mission must not refund spent grenades after F5.
  // Separate context: no probe, real keyboard input and actual WASM state.
  const persistenceContext = await browser.newContext({ viewport: {width: 1280, height: 720} });
  await enforceProtectedPolicy(persistenceContext);
  try {
    const run = await persistenceContext.newPage();
    run.on('pageerror', error => pageErrors.push(String(error)));
    await run.addInitScript(() => {
      window.__pawnActionEvents = [];
      window.addEventListener('message', event => {
        if (event.data?.source === 'pawn-slug-godot') window.__pawnActionEvents.push(event.data.type);
      });
    });
    const target = new URL(indexUrl);
    target.searchParams.set('stage', 'industrial_front_v1');
    await run.goto(target.toString(), {waitUntil: 'domcontentloaded', timeout: 45_000});
    await run.waitForFunction(() => window.__pawnActionEvents.includes('ready'), null, {timeout: 60_000});
    await run.locator('canvas').focus();
    for (let count = 1; count <= 4; count++) {
      await run.keyboard.press('x', {delay: 100});
      await run.waitForFunction(n => window.__pawnActionEvents.filter(e => e === 'grenade-thrown').length === n, count, {timeout: 5000});
      await run.waitForTimeout(100);
    }
    await run.keyboard.press('Escape');
    await run.waitForTimeout(250);
    const key = 'pawn-action:mission:v1:industrial_front_v1';
    const stored = await run.evaluate(k => sessionStorage.getItem(k)?.length || 0, key);
    if (!stored) throw new Error('No active mission snapshot persisted');
    await run.reload({waitUntil: 'domcontentloaded', timeout: 45_000});
    await run.waitForFunction(() => window.__pawnActionEvents.includes('mission-restored'), null, {timeout: 60_000});
    await run.locator('canvas').focus();
    await run.keyboard.press('x', {delay: 100});
    await run.waitForTimeout(400);
    if (await run.evaluate(() => window.__pawnActionEvents.includes('grenade-thrown'))) {
      throw new Error('F5 refunded a spent grenade');
    }
    // Create a malformed payload without allowing pagehide to overwrite it.
    // Patch storage only for the reload itself, before the next Godot boot.
    await run.addInitScript(k => {
      if (sessionStorage.getItem('pawn-test-corrupt') === '1') {
        sessionStorage.removeItem('pawn-test-corrupt');
        sessionStorage.setItem(k, 'not-a-valid-snapshot');
      }
    }, key);
    await run.evaluate(() => sessionStorage.setItem('pawn-test-corrupt', '1'));
    await run.reload({waitUntil: 'domcontentloaded', timeout: 45_000});
    await run.waitForFunction(() => window.__pawnActionEvents.includes('mission-save-invalid'), null, {timeout: 60_000});
    await run.waitForTimeout(250);
    if (await run.evaluate(k => sessionStorage.getItem(k), key) !== 'not-a-valid-snapshot') {
      throw new Error('Corrupt snapshot silently overwritten');
    }
    await run.screenshot({path: outputDir + '/desktop-incompatible-save.png'});
    await Promise.all([
      run.waitForNavigation({waitUntil: 'domcontentloaded', timeout: 45_000}),
      run.keyboard.press('Enter'),
    ]);
    await run.waitForFunction(() => window.__pawnActionEvents.includes('ready'), null, {timeout: 60_000});
    if (await run.evaluate(() => window.__pawnActionEvents.includes('mission-save-invalid'))) throw new Error('Explicit reset did not recover');
    results.phases.push({phase: 'active-mission-reload', savedBytes: stored, grenadeRefund: false, corruptPreserved: true, explicitReset: true});

    // CI fixture comes from the real Godot final-life damage path above.
    // No special gameplay hooks or fake state in the shipped Web bridge.
    const fixturePath = process.env.PAWN_ACTION_DEFEAT_FIXTURE;
    if (fixturePath) {
      const fixture = (await readFile(fixturePath, 'utf8')).trim();
      if (!fixture) throw new Error('Empty terminal defeat fixture');
      await run.addInitScript(({key, fixture}) => {
        if (sessionStorage.getItem('pawn-test-defeat') === '1') {
          sessionStorage.removeItem('pawn-test-defeat');
          sessionStorage.setItem(key, fixture);
        }
      }, {key, fixture});
      await run.evaluate(() => sessionStorage.setItem('pawn-test-defeat', '1'));
      await run.reload({waitUntil: 'domcontentloaded', timeout: 45_000});
      await run.waitForFunction(() => window.__pawnActionEvents.includes('mission-defeat-ready'), null, {timeout: 60_000});
      await run.screenshot({path: outputDir + '/desktop-defeat-restored.png'});
      await run.keyboard.press('Escape');
      await run.keyboard.press('z', {delay: 100});
      if (await run.evaluate(() => window.__pawnActionEvents.includes('player-fired'))) {
        throw new Error('Terminal mission resumed via Escape');
      }
      // Cinematic Game Over automatically returns to the title. Do not
      // race its timer against navigation: either the defeat scene or the
      // title may already be active by the time a second reload starts.
      // First prove that returning to the title preserves the defeated slot.
      results.phases.push({phase: 'terminal-defeat-restored', actualGodotFixture: true, escapeBlocked: true});
      await run.waitForFunction(() => window.__pawnActionEvents.includes('menu-ready'), null, {timeout: 60_000});
      const terminalSave = await run.evaluate(k => ({
        data: sessionStorage.getItem(k),
        kind: sessionStorage.getItem(k + ':kind'),
        route: sessionStorage.getItem('pawn-action:route:v1'),
      }), key);
      if (!terminalSave.data || terminalSave.kind !== 'defeat' || terminalSave.route !== 'menu') {
        throw new Error('Defeat not preserved when returning to title: ' + JSON.stringify({kind: terminalSave.kind, route: terminalSave.route, hasData: Boolean(terminalSave.data)}));
      }
      results.phases.push({phase: 'terminal-defeat-menu', saved: true});
      await run.reload({waitUntil: 'domcontentloaded', timeout: 45_000});
      await run.waitForFunction(() => window.__pawnActionEvents.includes('menu-ready'), null, {timeout: 60_000});
      if (await run.evaluate(k => window.__pawnActionEvents.includes('ready') || sessionStorage.getItem(k + ':kind') !== 'defeat' || sessionStorage.getItem(k) === null, key)) {
        throw new Error('Reload of title lost defeat or launched gameplay');
      }
      await run.screenshot({path: outputDir + '/front-menu-defeat-retry.png'});
      const readyCount = await run.evaluate(() => window.__pawnActionEvents.filter(e => e === 'ready').length);
      const restoredCount = await run.evaluate(() => window.__pawnActionEvents.filter(e => e === 'mission-restored').length);
      await run.locator('canvas').focus();
      await run.keyboard.press('Enter');
      await run.waitForFunction(n => window.__pawnActionEvents.filter(e => e === 'ready').length > n, readyCount, {timeout: 60_000});
      if (await run.evaluate(({n, key}) => window.__pawnActionEvents.filter(e => e === 'mission-restored').length !== n || sessionStorage.getItem(key + ':kind') === 'defeat', {n: restoredCount, key})) {
        throw new Error('Explicit menu retry retained defeated mission');
      }
      results.phases.push({phase: 'terminal-defeat-reload', actualGodotFixture: true, secondReload: true, escapeBlocked: true, explicitRetry: true});
    } else if (process.env.CI) {
      throw new Error('Missing CI terminal defeat fixture');
    }
    // Test the production storage transport with a real browser Storage
    // implementation and injected failure only for the terminal payload.
    // The Godot defeat fixture above covers the normal gameplay lifecycle.
    // Use an otherwise unused stage slot; never touch the actual active run.
    const fault = await run.evaluate(() => {
      const bridge = window.pawnActionBridge;
      const stage = 'harbor_raid_v1';
      const key = 'pawn-action:mission:v1:' + stage;
      const old = 'active-fixture';
      const payload = 'terminal-fixture';
      const originalSet = Storage.prototype.setItem;
      const seed = bridge.loadMission(stage) === 'missing' && bridge.saveMission(stage, old, 'active');
      let fenced, writeFailed, kind, stored, route, loaded, cleared, fresh;
      try {
        Storage.prototype.setItem = function(k, value) {
          if (k === key && value === payload) throw new DOMException('Injected quota failure', 'QuotaExceededError');
          return originalSet.call(this, k, value);
        };
        fenced = bridge.fenceTerminalMission(stage, 'defeat');
        writeFailed = !bridge.saveMission(stage, payload, 'defeat');
        kind = bridge.missionKind(stage);
        stored = sessionStorage.getItem(key);
        route = bridge.missionBootStage();
        loaded = bridge.loadMission(stage);
        cleared = bridge.discardMission(stage);
        fresh = bridge.loadMission(stage) === 'missing';
      } finally {
        Storage.prototype.setItem = originalSet;
      }
      return {seed, fenced, writeFailed, kind, stored, route, loaded, cleared, fresh};
    });
    if (!fault.seed || !fault.fenced || !fault.writeFailed || fault.kind !== 'defeat' ||
        fault.stored !== 'pawn-action-terminal-pending:defeat' ||
        fault.route !== '' || fault.loaded !== 'saved:pawn-action-terminal-pending:defeat' ||
        !fault.cleared || !fault.fresh) {
      throw new Error('Terminal quota failure left an unsafe resume: ' + JSON.stringify(fault));
    }
    results.phases.push({phase: 'terminal-storage-fault', oldActiveInvalidated: true, explicitRetry: true});
  } finally {
    await persistenceContext.close();
  }

  results.phases.push(await assertProtectedCrouchRequests());

  if (pageErrors.length > 0) {
    throw new Error('Mobile JS errors: ' + JSON.stringify(pageErrors));
  }
  console.log(JSON.stringify(results));
} catch (error) {
  results.error = String(error);
  results.stack = error?.stack || "";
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
