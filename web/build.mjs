// Construit le site statique d'invitation dans web/dist à partir de variables d'environnement.
// Usage : DEBOUT_TEAM_ID=… DEBOUT_BUNDLE_ID=… SUPABASE_HOST=… SUPABASE_ANON_KEY=… node web/build.mjs
// Aucune clé secrète : la clé anon est publique par conception (protégée par la RLS).
import { mkdirSync, readdirSync, readFileSync, writeFileSync, copyFileSync, statSync, existsSync, rmSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const src = join(here, 'src');
const out = process.env.OUT_DIR || join(here, 'dist');
const env = (k, d = '') => (process.env[k] || d).trim();

const teamID = env('DEBOUT_TEAM_ID');
const bundleID = env('DEBOUT_BUNDLE_ID');
const appStoreID = env('DEBOUT_APP_STORE_ID');
const missing = ['DEBOUT_TEAM_ID', 'DEBOUT_BUNDLE_ID', 'SUPABASE_HOST', 'SUPABASE_ANON_KEY'].filter((k) => !env(k));
if (missing.length) {
  console.error(`Variables manquantes : ${missing.join(', ')}`);
  process.exit(1);
}
if (env('SUPABASE_ANON_KEY').startsWith('sb_secret_') || /service_role/.test(Buffer.from((env('SUPABASE_ANON_KEY').split('.')[1] || ''), 'base64').toString())) {
  console.error('ERREUR : SUPABASE_ANON_KEY est une clé service_role. Utilise la clé « anon » (publique).');
  process.exit(1);
}

rmSync(out, { recursive: true, force: true });
const copy = (from, to) => {
  for (const name of readdirSync(from)) {
    const a = join(from, name), b = join(to, name);
    if (statSync(a).isDirectory()) { mkdirSync(b, { recursive: true }); copy(a, b); }
    else copyFileSync(a, b);
  }
};
mkdirSync(out, { recursive: true });
copy(src, out);

const config = {
  supabaseHost: env('SUPABASE_HOST'),
  supabaseAnonKey: env('SUPABASE_ANON_KEY'),
  appStoreId: appStoreID || null,
  appStoreURL: appStoreID ? `https://apps.apple.com/app/id${appStoreID}` : null,
  testFlightURL: env('DEBOUT_TESTFLIGHT_URL') || null,
};
writeFileSync(join(out, 'config.js'), `window.DEBOUT_CONFIG = ${JSON.stringify(config, null, 2)};\n`);

// Fichier d'association Apple (Universal Links). Servi en application/json, sans redirection.
const aasa = {
  applinks: {
    details: [{
      appIDs: [`${teamID}.${bundleID}`],
      components: [
        { '/': '/invite/*', comment: 'Invitation à un défi' },
        { '/': '/i/*', comment: 'Invitation (lien court)' },
        { '/': '/friend/*', comment: 'Ajout d’ami' },
      ],
    }],
  },
};
mkdirSync(join(out, '.well-known'), { recursive: true });
writeFileSync(join(out, '.well-known', 'apple-app-site-association'), JSON.stringify(aasa, null, 2));

// CSP : seul le serveur Supabase du projet est joignable depuis les pages.
const headers = join(out, '_headers');
writeFileSync(headers, readFileSync(headers, 'utf8').replace('https://*.supabase.co', `https://${config.supabaseHost}`));

const privacy = join(out, 'privacy.html');
writeFileSync(privacy, readFileSync(privacy, 'utf8')
  .replaceAll('{{CONTACT}}', env('DEBOUT_CONTACT_EMAIL', 'contact@exemple.fr'))
  .replaceAll('{{PUBLISHER}}', env('DEBOUT_PUBLISHER', 'l’éditeur de Debout'))
  .replaceAll('{{UPDATED}}', env('DEBOUT_PRIVACY_DATE', new Date().toISOString().slice(0, 10))));

for (const f of ['icon.png', 'og.png']) {
  const icon = join(here, '..', 'Debout', 'Resources', 'Assets.xcassets', 'AppIcon.appiconset', 'icon-1024.png');
  if (existsSync(icon)) copyFileSync(icon, join(out, f));
}
console.log(`Site construit dans ${out}`);
