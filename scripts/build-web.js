// Veb-ilova fayllarini www/ papkaga yig'adi — undan sayt, Windows (Electron) va Android (Capacitor) ilovalari quriladi.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const out = path.join(root, 'www');
const FILES = ['index.html', 'styles.css', 'app.js', 'icons.js', 'backend.js', 'config.js', 'manifest.webmanifest', 'sw.js', 'icons', 'vendor'];

fs.rmSync(out, { recursive: true, force: true });
fs.mkdirSync(out);
for (const f of FILES) fs.cpSync(path.join(root, f), path.join(out, f), { recursive: true });

// Versiya: yig'ilgan vaqt va commit. Har bir yangi versiyada sw.js o'zgaradi —
// shunda o'rnatilgan ilova yangilanish borligini sezadi.
const now = new Date();
const pad = (n) => String(n).padStart(2, '0');
const stamp = `${now.getUTCFullYear()}.${pad(now.getUTCMonth() + 1)}.${pad(now.getUTCDate())}-${pad(now.getUTCHours())}${pad(now.getUTCMinutes())}`;
const version = `${stamp}${process.env.GITHUB_SHA ? '-' + process.env.GITHUB_SHA.slice(0, 7) : ''}`;
fs.writeFileSync(path.join(out, 'version.js'), `window.BT_VERSION = ${JSON.stringify(version)};\n`);
const swPath = path.join(out, 'sw.js');
fs.writeFileSync(swPath, fs.readFileSync(swPath, 'utf8')
  .replace("const CACHE = 'biznes-tizim-dev';", `const CACHE = 'biznes-tizim-${version}';`)
  .replace("'./app.js',", "'./app.js', './version.js',"));
// Windows ilovasi saytdan yangi versiyani yuklab olishi uchun fayllar ro'yxati
const list = [];
(function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) walk(full);
    else list.push(path.relative(out, full).split(path.sep).join('/'));
  }
})(out);
list.push('files.json');
fs.writeFileSync(path.join(out, 'files.json'), JSON.stringify(list.sort()));

// ---------- Ikkinchi biznes: «Konstrukt» (www/konstrukt/) ----------
// Xuddi shu dastur — faqat o'z serveri (sites/konstrukt/config.js), nomi va ilova belgisi bilan.
// Har bir yangilanish ikkala biznesga birdaniga tushadi.
const tizim = path.join(out, 'konstrukt');
fs.mkdirSync(tizim);
for (const f of fs.readdirSync(out)) {
  if (f === 'konstrukt' || f === 'files.json') continue;
  fs.cpSync(path.join(out, f), path.join(tizim, f), { recursive: true });
}
fs.copyFileSync(path.join(root, 'sites/konstrukt/config.js'), path.join(tizim, 'config.js'));
const edit = (file, fn) => { const p = path.join(tizim, file); fs.writeFileSync(p, fn(fs.readFileSync(p, 'utf8'))); };
edit('index.html', (t) => t.replaceAll('Biznes Tizim', 'Konstrukt').replace("localStorage.getItem('biznes-tizim-theme')", "localStorage.getItem('tb:biznes-tizim-theme')"));
edit('app.js', (t) => t.replaceAll('Biznes Tizim', 'Konstrukt')
  .replace("company: { name: 'KAO Mebel',", "company: { name: 'Konstrukt',")
  .replace('KAO Mebel yetkazish buyurtmalari', 'Yetkazish buyurtmalari')
  .replaceAll('/start@kaomebel_uz_bot', '/start'));
edit('manifest.webmanifest', (t) => t.replaceAll('Biznes Tizim', 'Konstrukt').replace('"lang": "uz",', '"lang": "uz",\n  "id": "./konstrukt",'));
edit('sw.js', (t) => t.replace(`const CACHE = 'biznes-tizim-${version}';`, `const CACHE = 'konstrukt-app-${version}';`));
const tlist = [];
(function walk(dir) {
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) walk(full);
    else tlist.push(path.relative(tizim, full).split(path.sep).join('/'));
  }
})(tizim);
tlist.push('files.json');
fs.writeFileSync(path.join(tizim, 'files.json'), JSON.stringify(tlist.sort()));
// Avvalgi havola (/tizim/) — yangisiga o'tkazadi
fs.mkdirSync(path.join(out, 'tizim'));
fs.writeFileSync(path.join(out, 'tizim', 'index.html'), '<!doctype html><meta charset="utf-8"><meta http-equiv="refresh" content="0; url=../konstrukt/"><script>location.replace("../konstrukt/")</script><a href="../konstrukt/">Konstrukt</a>');
console.log('www/konstrukt/ tayyor (Konstrukt)');
console.log('www/ tayyor, versiya', version);
