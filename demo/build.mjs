import {exportFilm} from './export-film.mjs';
import {chapters, fps, seconds} from './WorkspaceFilm.jsx';
import {readFile, writeFile} from 'node:fs/promises';

const [css, performance, player, license] = await Promise.all(
  ['page.css', 'performance.html', 'player.js', 'LICENSE'].map(path => readFile(path, 'utf8'))
);
const films = [exportFilm(1000, 332), exportFilm(460, 350)];
const buttons = chapters.map(({name, copy}, i) =>
  `<button class="chapter"><span class="chapter-index">0${i+1}</span><span class="chapter-copy"><strong>${name}</strong><span>${copy}</span></span></button>`
).join('');
await writeFile('index.html', `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="light"><title>Workspace Icons · Noctalia</title><style>${css}</style></head>
<body><main><header><span class="brand"><svg aria-hidden="true" viewBox="0 0 32 32" width="29" height="29"><rect width="32" height="32" rx="9" fill="#2a2941"/><path d="M21 6a10.6 10.6 0 1 0 5 15 10.4 10.4 0 0 1-5-15Z" fill="#f4b494"/><circle cx="24" cy="10" r="1.3" fill="#fff3e3"/></svg>Noctalia</span><span class="slash">/</span><span>Bar plugins</span><span class="platform">Hyprland</span></header>
<section class="intro" aria-labelledby="title"><h1 id="title">Workspace <em>Icons</em></h1><p>Find a Hyprland workspace by its app icon or the name you give it.</p></section>
<section aria-label="Workspace Icons demo"><figure><div class="viewport">${films[0].svg}</div>
<figcaption class="transport"><button class="play" aria-label="Play demo">Play</button><input aria-label="Demo position" type="range" min="0" max="${fps*seconds-1}" step="1" value="0"><span class="clock" aria-hidden="true">0:00 <span>/ 0:${seconds}</span></span></figcaption></figure>
<nav aria-label="Demo chapters" class="chapters">${buttons}</nav></section>${performance}</main>
${films.map(({svg}, i) => `<template id="layout-${i}">${svg}</template>`).join('')}
<script id="timeline" type="application/json">${JSON.stringify({fps, seconds, chapters, layouts: films.map(f => f.tracks)}).replace(/</g,'\\u003c')}</script>
<!-- ${license.trim()} -->
<script>${player}</script></body></html>\n`);
