(() => {
  const {fps, seconds, chapters, layouts} = JSON.parse(document.querySelector('#timeline').textContent);
  const viewport = document.querySelector('.viewport'), play = document.querySelector('.play');
  const slider = document.querySelector('.transport input'), clock = document.querySelector('.clock').firstChild;
  const buttons = Array.from(document.querySelectorAll('.chapter'));
  const compact = matchMedia('(max-width: 680px)'), reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const last = seconds * fps - 1;
  let frame = 0, startTime = 0, playing = false, request = 0, tracks = [];

  function paint(next) {
    for (const track of tracks) {
      const {node, name, frames, values} = track;
      let k = track.k;
      while (k + 1 < frames.length && frames[k + 1] <= next) k++;
      while (k > 0 && frames[k] > next) k--;
      if (k === track.k) continue;
      if (name === '#text') node.textContent = values[k];
      else node.setAttribute(name, values[k]);
      track.k = k;
    }
    frame = next;
    slider.value = next;
    slider.style.setProperty('--played', `${100 * next / last}%`);
    const time = next === last ? seconds : Math.floor(next / fps);
    const stamp = `0:${String(time).padStart(2, '0')}`;
    clock.nodeValue = `${stamp} `;
    slider.setAttribute('aria-valuetext', `${stamp} of 0:${seconds}`);
    const active = chapters.findLastIndex(c => c.start * fps <= next);
    buttons.forEach((b, i) => { if (active === i) b.setAttribute('aria-current','step'); else b.removeAttribute('aria-current'); });
    const mode = playing ? 'Pause' : frame === last ? 'Replay' : 'Play';
    play.textContent = mode;
    play.setAttribute('aria-label', `${mode} demo`);
  }
  function layout() {
    const index = Number(compact.matches);
    const svg = document.querySelector(`#layout-${index}`).content.firstElementChild.cloneNode(true);
    viewport.replaceChildren(svg);
    const nodes = [svg, ...svg.querySelectorAll('*')];
    tracks = layouts[index].map(t => ({...t, node:nodes[t.i], k:0}));
    paint(frame);
  }
  function seek(next) { startTime = performance.now() - next * 1000/fps; paint(next); }
  function tick(now) {
    const next = Math.min(last, Math.max(0, Math.floor((now - startTime) * fps/1000)));
    if (next === last) playing = false;
    if (next !== frame || !playing) paint(next);
    if (playing) request = requestAnimationFrame(tick);
  }
  function toggle() {
    playing = !playing;
    cancelAnimationFrame(request);
    seek(playing && frame === last ? 0 : frame);
    if (playing) request = requestAnimationFrame(tick);
  }
  play.addEventListener('click', toggle);
  slider.addEventListener('input', () => seek(slider.valueAsNumber));
  buttons.forEach((b, i) => b.addEventListener('click', () => seek(Math.round(fps * (playing ? chapters[i].start : chapters[i].still)))));
  compact.addEventListener('change', layout);
  reduced.addEventListener('change', () => { if (reduced.matches && playing) toggle(); });
  layout();
  if (!reduced.matches) toggle();
})();
