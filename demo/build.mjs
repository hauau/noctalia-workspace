import {readFile, writeFile} from 'node:fs/promises';
import {lintHyperframeHtml} from '@hyperframes/core/lint';

const text = path => readFile(path, 'utf8');
const raw = await text('film/index.html');
const lint = await lintHyperframeHtml(raw, {filePath:'film/index.html'});
for (const f of lint.findings) console.log(`${f.severity}: ${f.code}: ${f.message}`);
if (lint.errorCount) throw Error(`Composition failed HyperFrames lint: ${lint.errorCount} errors`);

// Embed the official browser builds, including the iframe runtime. Otherwise
// the web component tries to fetch a runtime when the file opens offline.
const inline = source => source.replace(/<\/script/gi, '<\\/script');
const runtime = await text(new URL(import.meta.resolve('@hyperframes/core/runtime')));
const film = raw.replace('</head>', () => `<script data-hyperframes-preview-runtime>${inline(runtime)}</script></head>`);
const player = await text(new URL('./hyperframes-player.global.js', import.meta.resolve('@hyperframes/player')));
// Every package whose code ends up in the page: the HyperFrames browser builds
// compile in pretext, postcss, nanoid and picocolors.
const licenses = await Promise.all(Object.entries({
  'Workspace Icons demo': 'LICENSE',
  '@hyperframes/core, @hyperframes/player': 'node_modules/@hyperframes/core/LICENSE',
  '@chenglou/pretext': 'node_modules/@chenglou/pretext/LICENSE',
  postcss: 'node_modules/postcss/LICENSE',
  nanoid: 'node_modules/nanoid/LICENSE',
  picocolors: 'node_modules/picocolors/LICENSE',
}).map(async ([name, path]) => `${name}\n\n${await text(path)}`));
const parts = {
  CSS: await text('page.css'), METRICS: await text('performance.html'),
  FILM: JSON.stringify(film).replace(/</g,'\\u003c'), HYPERFRAMES: inline(player),
  TRANSPORT: await text('player.js'), LICENSES: licenses.join('\n\n'),
};
const html = (await text('page.html')).replace(/\{\{([A-Z]+)\}\}/g, (_, name) => parts[name]);
await writeFile('index.html', html);
console.log('Built standalone HyperFrames demo: index.html');
