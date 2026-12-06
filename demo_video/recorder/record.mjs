// Records the REVLINE Admin registration + login flows on revline.web.app.
// Approved by the user (2026-12-04): ONE dedicated demo registration on production.
// Passwords are typed by the user in the browser window; this script never reads,
// logs or types a password value (it only checks the field's length to know when to continue).
import { chromium } from 'playwright';
import fs from 'node:fs';
import path from 'node:path';

const BASE = 'https://revline.web.app/console/#';
const OUT = path.resolve(process.env.DRY ? '../raw-dry' : '../raw');
fs.mkdirSync(OUT, { recursive: true });

const DEMO = {
  center: 'Atlas Auto Care',
  slogan: 'Precision service, every time',
  owner: 'Omar Hassan',
  phone: '+20 100 000 0000',
  email: 'demo-atlas-20261204@example.com',
  address: 'Nasr City, Cairo',
};
const W = 1920, H = 1080;
const only = process.argv[2]; // 'register' | 'login' | undefined (both)

const say = (m) => console.log(`[${new Date().toLocaleTimeString()}] ${m}`);

async function session(browser, name, run) {
  const ctx = await browser.newContext({
    viewport: { width: W, height: H },
    recordVideo: { dir: OUT, size: { width: W, height: H } },
  });
  const page = await ctx.newPage();
  const t0 = Date.now();
  const events = [];
  const log = (type, data = {}) => events.push({ t: (Date.now() - t0) / 1000, type, ...data });
  let mouse = { x: W / 2, y: H / 2 };

  const enableSemantics = async () => {
    await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
    await page.waitForTimeout(600);
  };
  const box = async (loc) => {
    for (let i = 0; ; i++) {
      try { await loc.first().waitFor({ state: 'visible', timeout: 6000 }); break; }
      catch (e) { if (i >= 4) throw e; await enableSemantics(); }
    }
    const b = await loc.first().boundingBox();
    return { x: b.x + b.width / 2, y: b.y + b.height / 2, w: b.width, h: b.height, bx: b.x, by: b.y };
  };
  const moveTo = async (pt, label) => {
    log('move', { from: mouse, to: { x: pt.x, y: pt.y }, label });
    await page.mouse.move(pt.x, pt.y, { steps: 28 });
    mouse = { x: pt.x, y: pt.y };
    await page.waitForTimeout(220);
  };
  const click = async (loc, label) => {
    const b = await box(loc);
    await moveTo(b, label);
    log('click', { x: b.x, y: b.y, label, rect: [b.bx, b.by, b.w, b.h] });
    await page.mouse.click(b.x, b.y);
    await page.waitForTimeout(350);
    return b;
  };
  const field = (label) => page.locator(`input[aria-label="${label}"], textarea[aria-label="${label}"]`);
  const button = (label) => page.getByRole('button', { name: label, exact: true });
  const typeText = async (text, label) => {
    log('type', { label, text });
    await page.keyboard.type(text, { delay: 75 });
    await page.waitForTimeout(400);
  };
  const waitForUserPassword = async (label) => {
    if (process.env.DRY) { await page.screenshot({ path: 'dry-' + label.split(' ')[0] + '-' + Date.now() + '.png' }); throw new Error('DRY stop at password'); }
    log('pw-wait-start', { label });
    say(`>>> Please type the ${label} password in the browser window now (the field is focused). Do not press Enter.`);
    let last = -1, stableSince = Date.now();
    const deadline = Date.now() + 15 * 60 * 1000;
    while (Date.now() < deadline) {
      const len = await page.evaluate(() => {
        const el = document.activeElement;
        return el && 'value' in el ? el.value.length : 0;
      });
      if (len !== last) { last = len; stableSince = Date.now(); }
      if (len >= 6 && Date.now() - stableSince > 2500) break;
      await page.waitForTimeout(250);
    }
    if (last < 6) throw new Error('Timed out waiting for the password.');
    log('pw-wait-end', { label });
    say('Password entered, continuing.');
  };
  const hold = async (ms, label) => { log('hold', { label, ms }); await page.waitForTimeout(ms); };

  try {
    await run({ page, click, field, button, typeText, waitForUserPassword, hold, enableSemantics, log, box, moveTo });
  } finally {
    const vp = await page.video().path();
    await ctx.close();
    const dest = path.join(OUT, `${name}.webm`);
    for (let i = 0; i < 40; i++) { try { fs.renameSync(vp, dest); break; } catch { await new Promise(r => setTimeout(r, 500)); } }
    fs.writeFileSync(path.join(OUT, `${name}.events.json`), JSON.stringify({ width: W, height: H, events }, null, 2));
    say(`Saved ${dest}`);
  }
}

const browser = await chromium.launch({ headless: !!process.env.DRY || only === 'register-nowrite', args: ['--window-position=0,0', '--window-size=1940,1200'] });

if (!only || only === 'register' || only === 'register-nowrite') {
  const NOWRITE = only === 'register-nowrite';
  await session(browser, 'register', async (s) => {
    const { page, click, field, button, typeText, waitForUserPassword, hold, enableSemantics, log } = s;
    await page.goto(`${BASE}/register`, { waitUntil: 'networkidle' });
    await page.waitForTimeout(3000);
    await enableSemantics();
    log('chapter', { name: 'register-step1' });
    await hold(1500, 'intro');
    await click(field('Center name'), 'Center name');
    await typeText(DEMO.center, 'Center name');
    await hold(900, 'code-preview');
    await click(field('Slogan'), 'Slogan');
    await typeText(DEMO.slogan, 'Slogan');
    // Owner name field is pre-filled in the app; replace it with the demo owner.
    await click(page.locator('flt-semantics input').nth(2), 'Owner name');
    await page.keyboard.press('Control+A');
    await page.keyboard.press('Backspace');
    await typeText(DEMO.owner, 'Owner name');
    await click(field('Phone number'), 'Phone');
    await typeText(DEMO.phone, 'Phone');
    await hold(1200, 'review-step1');
    await click(button('Continue'), 'Continue');
    await page.waitForTimeout(900);
    await enableSemantics();
    log('chapter', { name: 'register-step2' });
    await click(field('Work email'), 'Work email');
    await typeText(DEMO.email, 'Work email');
    await click(field('Password (min 6 chars)'), 'Password');
    if (NOWRITE) {
      // Throwaway form value: never submitted, never used to sign in (the flow stops before any write).
      log('type', { label: 'Password', text: '••••••••' });
      await page.keyboard.type('xxxxxxxx', { delay: 75 });
      await page.waitForTimeout(400);
    } else {
      await waitForUserPassword('demo account');
    }
    await click(field('Address'), 'Address');
    await typeText(DEMO.address, 'Address');
    await hold(1200, 'review-step2');
    await click(button('Create Center'), 'Create Center');
    log('chapter', { name: 'service-code' });
    await page.waitForTimeout(3200); // code generation animation
    await enableSemantics();
    await hold(1500, 'code-locked');
    if (NOWRITE) {
      // Stop here: hover the confirm button but do NOT click it (no account, no trial, no DB write).
      const b = await s.box(button('Confirm & Open Console'));
      await s.moveTo(b, 'Confirm & Open Console (hover only)');
      log('hover', { x: b.x, y: b.y, label: 'Confirm & Open Console', rect: [b.bx, b.by, b.w, b.h] });
      await hold(3500, 'confirm-hover');
      return;
    }
    // The one approved write: creates the demo account + 3-day trial.
    await click(button('Confirm & Open Console'), 'Confirm & Open Console');
    await page.getByText('Open my dashboard').first().waitFor({ timeout: 45000 }).catch(async () => {
      await enableSemantics();
      await button('Open my dashboard').first().waitFor({ timeout: 30000 });
    });
    log('chapter', { name: 'trial-started' });
    await page.waitForTimeout(800);
    await enableSemantics();
    await hold(7000, 'trial-screen');
    await click(button('Open my dashboard'), 'Open my dashboard');
    log('chapter', { name: 'dashboard-after-register' });
    await hold(6000, 'dashboard');
  });
}

if (!only || only === 'login') {
  await session(browser, 'login', async (s) => {
    const { page, click, field, button, typeText, waitForUserPassword, hold, enableSemantics, log } = s;
    await page.goto(`${BASE}/login`, { waitUntil: 'networkidle' });
    await page.waitForTimeout(3000);
    await enableSemantics();
    log('chapter', { name: 'login' });
    await hold(1500, 'intro');
    await click(field('Email address'), 'Email address');
    await typeText(DEMO.email, 'Email address');
    await click(field('Password'), 'Password');
    await waitForUserPassword('demo account (same as before)');
    await hold(600, 'review-login');
    await click(button('Sign In'), 'Sign In');
    await page.waitForURL(/\/app\/dashboard/, { timeout: 45000 });
    log('chapter', { name: 'dashboard-after-login' });
    await hold(7000, 'dashboard');
  });
}

await browser.close();
say('All recordings done.');
