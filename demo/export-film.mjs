import {createElement} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import {Thumbnail} from '@remotion/player';
import {DOMParser} from '@xmldom/xmldom';
import {WorkspaceFilm, fps, seconds} from './WorkspaceFilm.jsx';

// Only artwork and changed SVG values leave the build. No renderer code is embedded.
export function exportFilm(width, height) {
  const parser = new DOMParser();
  const tracks = new Map();
  let svg, priorMarkup, initial;
  for (let frame = 0; frame < fps * seconds; frame++) {
    const html = renderToStaticMarkup(createElement(Thumbnail, {
      component: WorkspaceFilm, frameToDisplay: frame, fps, durationInFrames: fps * seconds,
      compositionWidth: width, compositionHeight: height,
    }));
    const start = html.indexOf('<svg '), end = html.lastIndexOf('</svg>');
    if (start < 0 || end < start) throw Error(`Remotion returned no SVG for frame ${frame}`);
    const markup = html.slice(start, end + 6);
    if (markup === priorMarkup) continue;
    priorMarkup = markup;
    const nodes = Array.from(parser.parseFromString(markup, 'image/svg+xml').getElementsByTagName('*'));
    const values = nodes.map(node => {
      const attributes = Object.fromEntries(Array.from(node.attributes, a => [a.name, a.value]));
      if (node.childNodes.length === 1 && node.firstChild.nodeType === 3) attributes['#text'] = node.textContent;
      return attributes;
    });
    if (!frame) { svg = markup; initial = values; continue; }
    if (nodes.length !== initial.length) throw Error('Animated SVG nodes must keep their identity');
    for (const [i, attrs] of values.entries()) {
      for (const [name, value] of Object.entries(attrs)) {
        const id = `${i}:${name}`;
        let track = tracks.get(id);
        if (!track) {
          if (initial[i][name] === value) continue;
          track = {i, name, frames: [0], values: [initial[i][name]]};
          tracks.set(id, track);
        }
        if (track.values.at(-1) !== value) { track.frames.push(frame); track.values.push(value); }
      }
    }
  }
  return {svg, tracks: [...tracks.values()]};
}
