import { readFile, mkdtemp, writeFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { spawnSync } from 'node:child_process';

const fail = message => {
  console.error('FAIL: ' + message);
  process.exitCode = 1;
};
const read = path => readFile(new URL(path, import.meta.url), 'utf8');

const [html, config, sw, edge, manifestText, readme, clubDocs] = await Promise.all([
  read('../index.html'),
  read('../config.js'),
  read('../sw.js'),
  read('../supabase/functions/invite-club-account/index.ts'),
  read('../manifest.webmanifest'),
  read('../README.txt'),
  read('../club-documents.html')
]);

const temp = await mkdtemp(join(tmpdir(), 'fudo-check-'));
try {
  const checkJs = async (name, source, extension = '.js') => {
    const file = join(temp, name + extension);
    await writeFile(file, source, 'utf8');
    const result = spawnSync(process.execPath, ['--check', file], { encoding: 'utf8' });
    if (result.status !== 0) fail(name + ' syntax error:\n' + (result.stderr || result.stdout));
  };

  await checkJs('config', config);
  await checkJs('service-worker', sw);

  let inlineCount = 0;
  const scriptPattern = /<script\b([^>]*)>([\s\S]*?)<\/script>/gi;
  for (const match of html.matchAll(scriptPattern)) {
    const attrs = match[1] || '';
    const source = match[2] || '';
    if (/\bsrc\s*=/.test(attrs) || !source.trim()) continue;
    const type = attrs.match(/\btype\s*=\s*["']([^"']+)["']/i)?.[1]?.toLowerCase();
    if (type && !['text/javascript', 'application/javascript', 'module'].includes(type)) continue;
    inlineCount++;
    await checkJs('inline-' + inlineCount, source, type === 'module' ? '.mjs' : '.js');
  }
  if (inlineCount < 1) fail('No inline JavaScript blocks found in index.html');

  let manifest;
  try { manifest = JSON.parse(manifestText); }
  catch (error) { fail('manifest.webmanifest is not valid JSON: ' + error.message); }

  if (!/window\.SUPABASE_URL\s*=\s*['"]https:\/\//.test(config)) fail('config.js must define a Supabase HTTPS URL');
  if (!/window\.SUPABASE_ANON_KEY\s*=\s*['"][^'"]+['"]/.test(config)) fail('config.js must define a non-empty public/anon key');
  if (/window\.SUPABASE_SERVICE_ROLE_KEY\s*=|window\.SERVICE_ROLE_KEY\s*=|window\.SUPABASE_SECRET_KEY\s*=/.test(config)) {
    fail('A server secret assignment must never be present in config.js');
  }

  for (const token of ['dojo_data', 'get_club_data_for_account', 'club_members']) {
    if (!html.includes(token)) fail('index.html is missing expected Supabase integration token: ' + token);
  }

  if (!/const CACHE\s*=\s*['"]fudo-dojo-manager-v\d+['"]/.test(sw)) fail('Service worker cache must have an explicit version');
  if (!sw.includes('isConfig') || !sw.includes('isDocument')) fail('Service worker must use network-first handling for document and config');
  if (sw.includes('fudo-dojo-manager-v102')) fail('Old v102 service-worker cache key remains');

  if (!edge.includes('SUPABASE_SERVICE_ROLE_KEY') || !edge.includes('SERVICE_ROLE_KEY')) {
    fail('invite-club-account source must support the documented service-role secret names');
  }
  if (!edge.includes('Only the club manager can invite accounts')) fail('Invite function must enforce manager-only invitations');
  if (!edge.includes('APP_URL') || !edge.includes('redirectTo: redirectTo.toString()')) {
    fail('Invite function must send email confirmations back to the deployed app URL');
  }
  const accountAdmin = await read('../supabase/functions/manage-club-accounts/index.ts');
  for (const token of ['OWNER_USER_ID', 'callerData.user.id !== OWNER_USER_ID', 'listUsers', 'resend_confirmation', 'send_reset', 'set_temporary_password', 'updateUserById']) {
    if (!accountAdmin.includes(token)) fail('Account admin function is missing required protection or operation: ' + token);
  }
  if (!html.includes("manage-club-accounts") || !html.includes("Wymaga ustawienia hasła") || !html.includes("Wyślij potwierdzenie")) {
    fail('Manager account panel must display account verification/password status and recovery actions');
  }
  if (/encrypted_password|password_hash|passwordHash/.test(html)) fail('Client app must never read or render stored password hashes');

  if (!html.includes("getSession()") || !html.includes("Link nie utworzył aktywnej sesji")) {
    fail('Password setup must verify an active recovery/invite session and explain missing sessions');
  }
  if (/\$\('periodMonth'\)\.value|\$\('periodMonthField'\)/.test(html)) {
    fail('Initialization must not access removed periodMonth controls');
  }
  if (!html.includes("hasEmailAuthCallback") ||
      !html.includes("requiresPasswordSetup(user)") ||
      !html.includes("fudo_must_set_password") ||
      !html.includes("data:{fudo_must_set_password:false}") ||
      !html.includes("Przed wejściem do aplikacji ustaw własne hasło do konta.") ||
      !html.includes("Do not silently restore a previous session on a normal app launch") ||
      !html.includes("authClient.auth.signOut({scope:'local'})")) {
    fail('Invited accounts must set a password before app access; normal app launches must show login');
  }
  if (!sw.includes("fudo-dojo-manager-v111") ||
      !sw.includes("'./club-documents.html'") ||
      !sw.includes("'./statut.html.gz'") ||
      !sw.includes("'./deklaracja.html.gz'")) {
    fail('PWA shell must cache all club document files');
  }
    if (!html.includes('id="linkedBirth"') ||
      !/id="linkedBirth"[^>]*readonly/.test(html) ||
      !html.includes('Data urodzenia — tylko kierownik może zmienić') ||
      !html.includes('Data urodzenia — zmiana tylko przez kierownika ośrodka') ||
      !html.includes("update_linked_athlete_profile")) {
    fail('Birth dates must be read-only for linked users and editable only by the manager');
  }
  if (!html.includes('data-page="safeguarding"') ||
      !html.includes('id="safeguarding"') ||
      !html.includes('src="./club-documents.html"') ||
      !html.includes('Dokumenty klubu') ||
      !html.includes('Standardy Ochrony Małoletnich') ||
      !html.includes('Statut klubu') ||
      !html.includes('Deklaracja osoby trenującej i RODO')) {
    fail('Club documents section must expose all three member documents');
  }
  if (!clubDocs.includes('data-doc="safeguarding"') ||
      !clubDocs.includes('data-doc="statute"') ||
      !clubDocs.includes('data-doc="declaration"') ||
      !clubDocs.includes('./statut.html.gz') ||
      !clubDocs.includes('./deklaracja.html.gz') ||
      !clubDocs.includes('pusty wzór')) {
    fail('Club documents viewer must include standards, statute and blank declaration template');
  }
  if (!html.includes('data-test-tab="payments"') ||
      !html.includes('data-test-content="payments"') ||
      !html.includes('Opłaty') ||
      !html.includes('nie można tu oznaczać ani cofać wpłat')) {
    fail('Manager test role views must include a read-only payments view');
  }
  if (!edge.includes("fudo_must_set_password: true")) {
    fail('Invite function must mark new accounts as requiring a password');
  }

  if (/Nie ma synchronizacji z innymi urządzeniami|nadal jest zapisywana lokalnie.*Nie jest.*synchronizowana/i.test(readme)) {
    fail('README contains outdated claims that the app has no cloud synchronization');
  }
  if (!readme.includes('Supabase') || !readme.includes('service_role')) fail('README must document Supabase and secret handling');
  for (const token of ['Site URL', 'Redirect URL', 'Email Templates']) {
    if (!readme.includes(token)) fail('README must document Auth email setup: ' + token);
  }

  if (manifest && (!manifest.name || !manifest.start_url)) fail('manifest must include name and start_url');

  if (process.exitCode) {
    console.error('FUDŌ checks failed.');
  } else {
    console.log('FUDŌ checks passed: config.js, sw.js, ' + inlineCount + ' inline script(s), manifest, Supabase wiring, and deployment documentation.');
  }
} finally {
  await rm(temp, { recursive: true, force: true });
}
