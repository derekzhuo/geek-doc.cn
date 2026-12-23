#!/usr/bin/env node
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const input = process.argv[2] || path.join(path.dirname(new URL(import.meta.url).pathname), 'oxidation.html');
const target = path.resolve(input);
const chrome = process.env.CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'sf-p02-chrome-'));
const child = spawn(chrome, [
  '--headless=new', '--disable-gpu', '--hide-scrollbars',
  '--remote-debugging-port=0', `--user-data-dir=${profile}`,
  '--no-first-run', '--no-default-browser-check', 'about:blank'
], { stdio: ['ignore', 'ignore', 'ignore'] });

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const results = [];
let page;
let ws;
let nextId = 1;
const pending = new Map();
const pageErrors = [];

function cdp(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

async function evaluate(expression) {
  const result = await cdp('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true });
  if (result.exceptionDetails) throw new Error(result.exceptionDetails.text || 'evaluate failed');
  return result.result.value;
}

async function navigate(t = null) {
  const suffix = t === null ? '' : `?t=${encodeURIComponent(t)}`;
  await cdp('Page.navigate', { url: pathToFileURL(target).href + suffix });
  for (let i = 0; i < 40; i++) {
    await sleep(50);
    try {
      if (await evaluate('document.documentElement.getAttribute("data-ready") === "true"')) return;
    } catch {}
  }
  throw new Error('animation did not become ready');
}

async function check(name, fn) {
  try {
    const detail = await fn();
    results.push({ ok: true, line: `PASS ${name}${detail ? `: ${detail}` : ''}` });
  } catch (error) {
    results.push({ ok: false, line: `FAIL ${name}: ${error.message}` });
  }
}

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

try {
  let port = null;
  for (let i = 0; i < 100; i++) {
    try {
      port = fs.readFileSync(path.join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0];
      if (port) break;
    } catch {}
    await sleep(100);
  }
  assert(port, 'DevTools port was not created');

  const list = await (await fetch(`http://localhost:${port}/json/list`)).json();
  page = list.find(item => item.type === 'page');
  assert(page, 'no page target');
  ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.addEventListener('open', resolve, { once: true });
    ws.addEventListener('error', reject, { once: true });
  });
  ws.addEventListener('message', event => {
    const message = JSON.parse(event.data);
    if (message.id && pending.has(message.id)) {
      const item = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) item.reject(new Error(message.error.message));
      else item.resolve(message.result);
    } else if (message.method === 'Runtime.exceptionThrown') {
      pageErrors.push('exception');
    } else if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') {
      pageErrors.push('console error');
    } else if (message.method === 'Log.entryAdded' && message.params.entry.level === 'error') {
      pageErrors.push('log error');
    }
  });
  await cdp('Page.enable');
  await cdp('Runtime.enable');
  await cdp('Log.enable');

  const frames = [
    [0.8, 1], [2.4, 2], [3.1, 2], [5.6, 3],
    [7.5, 4], [8.5, 4], [9.8, 4]
  ];
  for (const [t, stage] of frames) {
    await check(`t=${t}`, async () => {
      await navigate(t);
      const state = await evaluate(`(() => ({
        ready: document.documentElement.dataset.ready,
        stage: Number(document.documentElement.dataset.stage),
        t: Number(document.documentElement.dataset.t),
        h1: document.querySelectorAll('h1').length,
        cw: document.getElementById('c').width,
        ch: document.getElementById('c').height
      }))()`);
      assert(state.ready === 'true', 'not ready');
      assert(state.stage === stage, `stage=${state.stage}, expected ${stage}`);
      assert(Math.abs(state.t - t) < 0.011, `t=${state.t}`);
      assert(state.h1 === 1, `h1=${state.h1}`);
      assert(state.cw === 1080 && state.ch === 608, `canvas=${state.cw}x${state.ch}`);
      return `ready=true, data-stage=${stage}, h1=ok, canvas=1080x608`;
    });
  }

  for (const invalid of ['abc', '-1', 'NaN']) {
    await check(`invalid t=${invalid}`, async () => {
      await navigate(invalid);
      const state = await evaluate('({t: Number(document.documentElement.dataset.t), stage: Number(document.documentElement.dataset.stage), playing: document.documentElement.dataset.playing})');
      assert(state.t === 0 && state.stage === 1 && state.playing === 'false', JSON.stringify(state));
      return 'fallback t=0, paused';
    });
  }

  await check('stage button click', async () => {
    await navigate(0.8);
    const state = await evaluate(`(() => {
      document.querySelector('[data-seek="3"]').click();
      return {t: Number(document.documentElement.dataset.t), stage: Number(document.documentElement.dataset.stage), playing: document.documentElement.dataset.playing};
    })()`);
    assert(state.t === 8.5 && state.stage === 4 && state.playing === 'false', JSON.stringify(state));
    return 'stage=4, t=8.5, paused=yes';
  });

  await check('play/pause', async () => {
    await navigate(8.5);
    const before = await evaluate('Number(document.documentElement.dataset.t)');
    await evaluate('document.getElementById("play").click()');
    await sleep(350);
    const after = await evaluate('Number(document.documentElement.dataset.t)');
    const playing = await evaluate('document.documentElement.dataset.playing');
    await evaluate('document.getElementById("play").click()');
    assert(after > before && after < 9.5, `${before} -> ${after}`);
    assert(playing === 'true', 'not playing');
    return `t advanced ${before.toFixed(3)} -> ${after.toFixed(3)}`;
  });

  await check('keyboard stage navigation and space', async () => {
    await navigate(5.6);
    const state = await evaluate(`(() => {
      document.dispatchEvent(new KeyboardEvent('keydown', {code: 'ArrowRight', bubbles: true, cancelable: true}));
      const afterArrow = Number(document.documentElement.dataset.stage);
      document.dispatchEvent(new KeyboardEvent('keydown', {code: 'Space', bubbles: true, cancelable: true}));
      const playing = document.documentElement.dataset.playing;
      document.dispatchEvent(new KeyboardEvent('keydown', {code: 'Space', bubbles: true, cancelable: true}));
      return {afterArrow, playing};
    })()`);
    assert(state.afterArrow === 4 && state.playing === 'true', JSON.stringify(state));
    return 'ArrowRight stage=4, Space toggles playback';
  });

  await check('visibilitychange', async () => {
    await navigate(3.1);
    await evaluate('document.getElementById("play").click()');
    await evaluate(`(() => {
      Object.defineProperty(document, 'hidden', {configurable: true, get: () => true});
      document.dispatchEvent(new Event('visibilitychange'));
    })()`);
    const before = await evaluate('Number(document.documentElement.dataset.t)');
    await sleep(300);
    const after = await evaluate('Number(document.documentElement.dataset.t)');
    assert(Math.abs(after - before) < 0.001, `${before} -> ${after}`);
    return 'hidden frame remains fixed';
  });

  await check('prefers-reduced-motion', async () => {
    await cdp('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-reduced-motion', value: 'reduce' }] });
    await navigate(null);
    const before = await evaluate('({t: Number(document.documentElement.dataset.t), stage: Number(document.documentElement.dataset.stage), playing: document.documentElement.dataset.playing})');
    await sleep(300);
    const after = await evaluate('({t: Number(document.documentElement.dataset.t), playing: document.documentElement.dataset.playing})');
    assert(before.t === 3.1 && before.stage === 2 && before.playing === 'false', JSON.stringify(before));
    assert(after.t === before.t && after.playing === 'false', JSON.stringify(after));
    return 'static stage=2, playback not auto-started';
  });

  await cdp('Emulation.setEmulatedMedia', { features: [] });
  await check('mobile 390px', async () => {
    await cdp('Emulation.setDeviceMetricsOverride', { width: 390, height: 844, deviceScaleFactor: 1, mobile: true });
    await navigate(5.6);
    const state = await evaluate(`(() => {
      const r = document.getElementById('c').getBoundingClientRect();
      return {innerWidth, scrollWidth: document.documentElement.scrollWidth, width: r.width, height: r.height};
    })()`);
    assert(state.scrollWidth <= state.innerWidth + 1, JSON.stringify(state));
    assert(state.width <= 391 && state.width > 380, JSON.stringify(state));
    assert(Math.abs(state.height - state.width * 608 / 1080) < 1, JSON.stringify(state));
    return `no horizontal overflow, canvas=${Math.round(state.width)}x${Math.round(state.height)}`;
  });

  await check('console', async () => {
    assert(pageErrors.length === 0, `${pageErrors.length} browser errors`);
    return 'no JavaScript exceptions, console errors, or error-level log entries';
  });
} catch (error) {
  results.push({ ok: false, line: `FAIL harness: ${error.message}` });
} finally {
  for (const result of results) console.log(result.line);
  const failed = results.filter(result => !result.ok).length;
  console.log(failed === 0 ? 'ALL_ANIMATION_CHECKS_PASSED' : `ANIMATION_CHECKS_FAILED=${failed}`);
  if (ws) ws.close();
  child.kill('SIGTERM');
  await sleep(200);
  if (child.exitCode === null) child.kill('SIGKILL');
  fs.rmSync(profile, { recursive: true, force: true });
  process.exitCode = failed === 0 ? 0 : 1;
}
