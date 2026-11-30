(() => {
  const player = document.querySelector('hyperframes-player');
  const play = document.querySelector('.play'), slider = document.querySelector('.transport input');
  const clock = document.querySelector('.clock'), chapters = [...document.querySelectorAll('.chapter')];
  const reduced = matchMedia('(prefers-reduced-motion: reduce)');
  const stamp = s => `0:${String(Math.floor(s)).padStart(2,'0')}`;
  // Ask the player each time. Its "ended" event can arrive after a replay has
  // started, so a remembered flag would leave the button stuck on Replay.
  const atEnd = () => player.paused && player.currentTime >= player.duration;

  function update() {
    const duration = player.duration, position = player.currentTime;
    if (!(duration > 0)) return;
    slider.value = position;
    clock.value = `${stamp(position)} / ${stamp(duration)}`;
    slider.setAttribute('aria-valuetext', `${stamp(position)} of ${stamp(duration)}`);
    const mode = atEnd() ? 'Replay' : player.paused ? 'Play' : 'Pause';
    play.textContent = mode;
    play.setAttribute('aria-label', `${mode} demo`);
    const active = chapters.findLast(c => Number(c.dataset.start) <= position);
    for (const chapter of chapters) {
      if (chapter === active) chapter.setAttribute('aria-current', 'step');
      else chapter.removeAttribute('aria-current');
    }
  }
  function seek(time) {
    // A playing film keeps playing from the new spot, except at the end.
    player.seek(time, {keepPlaying: time < player.duration});
    update();
  }
  player.addEventListener('ready', () => {
    play.disabled = slider.disabled = false;
    slider.max = player.duration;
    update();
    if (!reduced.matches) player.play();
  }, {once:true});
  for (const event of ['timeupdate', 'play', 'pause', 'ended']) player.addEventListener(event, update);
  player.addEventListener('error', e => {
    const status = document.querySelector('#status');
    status.hidden = false;
    status.textContent = `The demo could not load: ${e.detail.message}`;
  });
  play.addEventListener('click', () => {
    if (atEnd()) player.seek(0);
    if (player.paused) player.play();
    else player.pause();
  });
  slider.addEventListener('input', () => seek(slider.valueAsNumber));
  for (const chapter of chapters) chapter.addEventListener('click', () => {
    if (player.ready) seek(Number(chapter.dataset[player.paused ? 'still' : 'start']));
  });
  reduced.addEventListener('change', () => { if (reduced.matches) player.pause(); });
  player.setAttribute('srcdoc', JSON.parse(document.querySelector('#composition').textContent));
})();
