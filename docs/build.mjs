// Builds docs/informe.pdf. Each {{archivo|titulo}} becomes the text or image in docs/evidencias, or a "PENDIENTE" box.
import os from 'node:os';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath, pathToFileURL } from 'node:url';

const dir = path.dirname(fileURLToPath(import.meta.url));
const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
let pending = 0;
const html = fs.readFileSync(path.join(dir, 'informe.html'), 'utf8').replace(/\{\{([^|}]+)\|([^}]+)\}\}/g, (_, file, title) => {
  const f = path.join(dir, 'evidencias', file);
  if (!fs.existsSync(f)) { pending++; return `<div class="pend"><b>PENDIENTE:</b> ${title.split('?')[0]} (docs/evidencias/${file})</div>`; }
  if (/\.(png|jpe?g)$/i.test(file)) return `<figure><img src="${pathToFileURL(f)}"><figcaption>${title}</figcaption></figure>`;
  const max = Number(new URLSearchParams(title.split('?')[1]).get('n') ?? 24);
  const lines = fs.readFileSync(f, 'utf8').trimEnd().split(/\r?\n/);
  const cut = lines.length > max ? [...lines.slice(0, max), `... (completo en evidencias/${file})`] : lines;
  return `<div class="ev"><b>${title.split('?')[0]}</b><pre>${esc(cut.map((l) => l.slice(0, 260)).join('\n'))}</pre></div>`;
});
const out = path.join(dir, 'informe.build.html');
fs.writeFileSync(out, html);
const edge = process.env.BROWSER_BIN ?? 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe';
execFileSync(edge, ['--headless', '--disable-gpu', `--user-data-dir=${fs.mkdtempSync(path.join(os.tmpdir(), 'pdf-'))}`, '--no-pdf-header-footer', `--print-to-pdf=${path.join(dir, 'informe.pdf')}`, pathToFileURL(out).href], { stdio: 'ignore' });
console.log(`informe.pdf generado; evidencias pendientes: ${pending}`);
