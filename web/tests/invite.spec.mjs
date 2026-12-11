// Test de bout en bout de la page d'invitation (Playwright, iPhone émulé).
import { createRequire } from 'node:module';
const { chromium, devices } = createRequire(import.meta.url)('playwright');
import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';

const base = process.env.BASE_URL;
const codes = JSON.parse(readFileSync(process.env.CODES_FILE, 'utf8').trim());
const shots = process.env.SHOTS_DIR;
const results = [];
const check = async (name, fn) => {
  try { await fn(); results.push(['OK  ', name]); } catch (e) { results.push(['FAIL', name + ' → ' + e.message]); }
};

const browser = await chromium.launch();
const ctx = await browser.newContext({ ...devices['iPhone 15'], permissions: ['clipboard-read', 'clipboard-write'] });
// Le domaine Supabase est redirigé vers le serveur local (qui exécute la vraie fonction SQL).
await ctx.route('https://mock.supabase.test/**', async (route) => {
  const r = route.request();
  const u = new URL(r.url());
  const resp = await fetch(base + u.pathname, { method: r.method(), headers: r.headers(), body: r.postData() });
  await route.fulfill({ status: resp.status, headers: Object.fromEntries(resp.headers), body: await resp.text() });
});
const page = await ctx.newPage();
const errors = [];
page.on('pageerror', (e) => errors.push(e.message));
page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });

await check('lien valide : invitant, défi, boutons', async () => {
  const dashed = codes.good.slice(0, 5).toLowerCase() + '-' + codes.good.slice(5).toLowerCase();
  await page.goto(`${base}/invite/${dashed}?utm_source=whatsapp`);
  await page.waitForSelector('#details:not([hidden])', { timeout: 5000 });
  assert.equal(await page.textContent('#title'), 'alice te défie au réveil !');
  assert.equal(await page.textContent('#comp-title'), 'Réveil de champions');
  assert.match(await page.textContent('#comp-time'), /^07:15 · en semaine/);
  assert.equal(await page.textContent('#comp-mission'), 'Mission : 20 pompes');
  assert.equal(await page.textContent('#comp-players'), '1 joueur inscrit');
  assert.equal(await page.getAttribute('#open', 'href'), `debout://invite/${codes.good}`);
  assert.equal(await page.getAttribute('#install', 'href'), 'https://apps.apple.com/app/id1234567890');
  const banner = await page.getAttribute('meta[name="apple-itunes-app"]', 'content');
  assert.match(banner, /^app-id=1234567890, app-argument=http:\/\/127\.0\.0\.1:\d+\/invite\//);
  if (shots) await page.screenshot({ path: `${shots}/invite-valide.png`, fullPage: true });
});

await check('« Installer » copie le lien pour le coller après installation', async () => {
  await page.evaluate(() => { document.getElementById('install').href = '#'; });  // ne pas quitter la page
  await page.click('#install');
  await page.waitForSelector('#copied:not([hidden])');
  const clip = await page.evaluate(() => navigator.clipboard.readText());
  assert.equal(clip, `${new URL(base).origin}/invite/${codes.good}`);
});

await check('lien révoqué : message clair', async () => {
  await page.goto(`${base}/invite/${codes.revoked}`);
  await page.waitForSelector('#error:not([hidden])');
  assert.match(await page.textContent('#error'), /désactivé par son créateur/);
  assert.equal(await page.isHidden('#actions'), true);
});

await check('code inexistant', async () => {
  await page.goto(`${base}/invite/ABCDEFGHJK`);
  await page.waitForSelector('#error:not([hidden])');
  assert.match(await page.textContent('#error'), /n'existe pas/);
});

await check('chemin invalide (injection) rejeté sans appel serveur', async () => {
  await page.goto(`${base}/invite/%27%3Bdrop%20table`);
  await page.waitForSelector('#error:not([hidden])');
  assert.match(await page.textContent('#error'), /pas un lien d'invitation/);
});

await check('titre piégé affiché comme du texte (pas de XSS)', async () => {
  await page.goto(`${base}/invite/${codes.evil}`);
  await page.waitForSelector('#details:not([hidden])');
  assert.equal(await page.textContent('#comp-title'), '<img src=x onerror="window.__xss=1">');
  assert.equal(await page.evaluate(() => window.__xss), undefined);
  assert.equal(await page.textContent('#comp-mission'), 'Mission : la tienne, au choix');
});

await check('lien ami', async () => {
  await page.goto(`${base}/friend/abcd-efgh`);
  await page.waitForSelector('#actions:not([hidden])');
  assert.equal(await page.getAttribute('#open', 'href'), 'debout://friend/ABCDEFGH');
});

await check('serveur injoignable : le lien reste utilisable', async () => {
  const p2 = await ctx.newPage();
  await p2.route('https://mock.supabase.test/**', (r) => r.abort());
  await p2.goto(`${base}/invite/${codes.good}`);
  await p2.waitForSelector('#actions:not([hidden])');
  assert.match(await p2.textContent('#subtitle'), /reste utilisable/);
  await p2.close();
});

await check('apple-app-site-association : JSON valide, sans redirection', async () => {
  const r = await fetch(`${base}/.well-known/apple-app-site-association`, { redirect: 'manual' });
  assert.equal(r.status, 200);
  assert.equal(r.headers.get('content-type'), 'application/json');
  const j = await r.json();
  assert.deepEqual(j.applinks.details[0].appIDs, ['ABCDE12345.com.test.debout']);
  assert.ok(j.applinks.details[0].components.some((c) => c['/'] === '/invite/*'));
});

await check('page confidentialité', async () => {
  await page.goto(`${base}/privacy`);
  assert.match(await page.textContent('h1'), /confidentialité/);
  assert.match(await page.content(), /Aucune photo n'est envoyée/);
  assert.doesNotMatch(await page.content(), /\{\{/);
});

await check('aucune erreur JavaScript (CSP comprise)', async () => {
  assert.deepEqual(errors.filter((e) => !/Failed to load resource|ERR_FAILED/.test(e)), []);
});

await browser.close();
for (const [s, n] of results) console.log(s, n);
const failed = results.filter(([s]) => s === 'FAIL').length;
console.log(failed ? `${failed} ÉCHEC(S)` : `TOUS LES TESTS WEB SONT PASSÉS (${results.length})`);
process.exit(failed ? 1 : 0);
