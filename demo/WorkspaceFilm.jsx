import React, {memo} from 'react';
import {interpolate, interpolateColors, useCurrentFrame, useVideoConfig} from 'remotion';

export const fps = 60;
export const seconds = 16;
export const chapters = [
  {name: 'Switch workspaces', copy: 'Click an app icon to switch. You can also scroll over the bar.', start: 0, still: 2.3},
  {name: 'Hold Super', copy: 'The numbers appear beside the icons. Each workspace name stays in place.', start: 5.5, still: 7.8},
  {name: 'Open the scratchpad', copy: 'Click its separate button to show your notes. Click again to hide them.', start: 10.5, still: 12.9},
];
const accent = '#f8b99a', ink = '#242336', light = '#faf3e8';
const mono = 'ui-monospace, "DejaVu Sans Mono", monospace';
const serif = 'Georgia, "DejaVu Serif", serif';
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'};
function ease(t, a, b) {
  const p = interpolate(t, [a, b], [0, 1], clamp);
  return p * p * (3 - 2 * p);
}
function span(t, a, b, c, d) { return ease(t, a, b) - ease(t, c, d); }
const mix = (a, b, p) => a + (b - a) * p;

// A fixed star chart avoids randomness and keeps seeking identical to playback.
const Wallpaper = memo(function Wallpaper({w, h}) {
  return <g>
    <defs>
      <linearGradient id="sky" x1="0" y1="0" x2="1" y2="1" gradientUnits="objectBoundingBox"><stop stopColor="#222b48"/><stop offset=".54" stopColor="#595375"/><stop offset="1" stopColor="#c48a81"/></linearGradient>
      <linearGradient id="ridge" x2="1" y2=".2"><stop stopColor="#3b405d"/><stop offset="1" stopColor="#86677b"/></linearGradient>
      <pattern id="paper-grid" width="16" height="16" patternUnits="userSpaceOnUse"><path d="M16 0H0V16" fill="none" stroke="#8c89ac" opacity=".13"/></pattern>
    </defs>
    <rect width={w} height={h} fill="url(#sky)"/>
    <svg width={w} height={h} viewBox="0 0 1000 370" preserveAspectRatio="none">
      <g fill="none" stroke="#dec5c6" strokeWidth=".8" opacity=".27" transform="rotate(-19 680 134)">
        {[125, 160, 197, 235].map(r => <ellipse key={r} cx="697" cy="125" rx={r * 2.6} ry={r}/>)}
      </g>
      <g fill="#f9e6d8">{Array.from({length: 60}, (_, i) => <circle key={i} cx={(i * 317 + 29) % 997} cy={(i * i * 31 + 59) % 353} r={i % 7 === 0 ? 1.45 : .75} opacity={.28 + (i % 4) * .12}/>)}</g>
      <path d="M0 328Q153 310 265 299T550 274Q735 289 830 247T1000 221V370H0Z" fill="url(#ridge)"/>
      <path d="M0 306Q116 318 215 335T491 328Q692 303 806 315T1000 286V370H0Z" fill="#363b56" opacity=".72"/>
      <path d="M0 348Q119 338 240 349T528 354Q734 338 845 343T1000 321V370H0Z" fill="#30354f"/>
    </svg>
    <g fill="#ffe9ce" transform={`translate(${w - (w > 600 ? 108 : 46)} ${h * .38})`}><path d="M0 -15A16 16 0 1 0 15 5 16 16 0 0 1 0 -15Z"/><path d="m22 -14 1 3 3 1-3 1-1 3-1-3-3-1 3-1Z" opacity=".8"/></g>
  </g>;
});

function Icon({app}) {
  if (app === 'Web') return <g><circle cx="12" cy="12" r="11" fill="#88bbef"/><circle cx="12" cy="12" r="8" fill="#5082c3"/><path d="m17.8 5.7-3.2 9-8.5 3.7 3.4-9Z" fill="#fff2df"/><path d="m17.8 5.7-5.7 6.5-2.6-2.8Z" fill="#f77872"/></g>;
  if (app === 'Term') return <g><rect x="1" y="2" width="22" height="20" rx="5" fill="#374656" stroke="#97beb6"/><path d="m6 8 4 4-4 4m7 0h5" fill="none" stroke="#c0e1cc" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round"/></g>;
  if (app === 'Chat') return <g><path d="M2 10a10 10 0 0 1 20 0c0 6-5 10-11 10l-7 3 1-6a9 9 0 0 1-3-7Z" fill="#b7a5f0"/><path d="M7 11h10m-10 4h7" stroke="#544378" strokeWidth="1.8" strokeLinecap="round"/></g>;
  return <g><rect x="3" y="2" width="18" height="21" rx="4" fill="#f1cf85"/><path d="M8 3v19m3-14h6m-6 5h6" fill="none" stroke="#795f49" strokeWidth="1.4"/></g>;
}

const MapWindow = memo(function MapWindow() {
  const stars = [[207,85],[244,70],[285,92],[311,48],[265,118],[232,104]];
  return <g>
    <rect width="350" height="147" rx="12" fill="#232638" stroke="#d4cce3" strokeOpacity=".4"/>
    <rect x="1" y="1" width="348" height="145" rx="12" fill="url(#paper-grid)"/>
    <path d="M1 27h348" stroke="#4d4c64"/><g fill="#c1becf">{[12,20,28].map(x=><circle key={x} cx={x} cy="14" r="2"/>)}</g>
    <text x="175" y="18" textAnchor="middle" fontSize="9.5" fill="#d6d1df" fontFamily={mono}>atlas.local / charts</text>
    <text x="21" y="59" fill="#d8a789" fontSize="9" letterSpacing="2" fontFamily={mono}>NIGHT ATLAS</text>
    <text x="19" y="98" fill={light} fontFamily={serif} fontStyle="italic" fontSize="33">Cygnus</text>
    <text x="22" y="123" fill="#c1bdd0" fontSize="10.5" fontFamily={mono}>20h 37m   +42°</text>
    <path d="m207 85 37-15 41 22 26-44m-26 44-20 26-33-14" stroke="#dcb795" strokeWidth="1.1" fill="none"/>
    {stars.map(([x,y],i)=><g key={x}><circle cx={x} cy={y} r={i===2?7:4.4} fill="#f3c996" opacity=".13"/><circle cx={x} cy={y} r={i===2?2.7:1.7} fill="#ffe7be"/></g>)}
  </g>;
});
const Terminal = memo(function Terminal() {
  return <g fontFamily={mono}><rect width="350" height="147" rx="12" fill="#222731" stroke="#a7c8c1" strokeOpacity=".5"/>
    <path d="M0 28h350" stroke="#414750"/><text x="17" y="19" fontSize="11" fill="#b4cdc1">&gt;_</text><text x="175" y="18" fontSize="10" textAnchor="middle" fill="#c8d3ce">Terminal</text>
    <text x="20" y="62" fontSize="15" fill="#adcfb7">~/atlas <tspan fill={light}>$ ls charts</tspan></text>
    <text x="20" y="88" fontSize="14" fill="#c7ccd8">cygnus.svg    lyra.svg</text>
    <text x="20" y="117" fontSize="15" fill="#adcfb7">$</text><rect x="38" y="104" width="8" height="15" rx="1" fill={accent}/>
  </g>;
});
const ScratchNote = memo(function ScratchNote() {
  return <g><rect x="2" y="7" width="237" height="121" rx="10" fill="#191828" opacity=".24"/><rect width="238" height="120" rx="10" fill="#f4e2bd"/>
    <path d="M19 9v102" stroke="#cc957e"/><text x="32" y="27" fontFamily={mono} fill="#806246" fontSize="9" letterSpacing="1.5">SCRATCHPAD</text>
    <text x="30" y="59" fontFamily={serif} fontStyle="italic" fill="#473b3e" fontSize="25">Observation log</text>
    <path d="M30 71h180m-180 23h180" stroke="#bca98a" opacity=".6"/><text x="32" y="88" fontSize="12" fill="#624e48" fontFamily={mono}>21:40   Look for Deneb</text>
  </g>;
});

export function WorkspaceFilm() {
  const {width: w, height: h, fps: rate} = useVideoConfig();
  const t = useCurrentFrame() / rate, small = w < 600;
  const term = span(t,1.35,1.63,3.88,4.17);
  const hint = span(t,6.32,6.55,9.32,9.55);
  const pad = span(t,11.55,11.86,14.53,14.82);
  const widths = small ? [82,86,83,39,50] : [101,107,105,48,141];
  const xs = [0]; for (let i=1;i<5;i++) xs.push(xs[i-1]+widths[i-1]+(i===4?18:6));
  const barW=xs[4]+widths[4]+20, bx=(w-barW)/2, by=small?50:46;
  const tx=bx+10+xs[1]+widths[1]*.56, sx=bx+10+xs[4]+widths[4]*.48;
  const enter=ease(t,.44,1.32), travel=ease(t,10.65,11.49);
  const px=mix(mix(w*.69,tx,enter),sx,travel), py=mix(by+102,by+38,enter);
  const pointer=span(t,.35,.58,4.55,4.85)+span(t,10.55,10.81,14.93,15.23);
  const cue=t<5.5?'Scroll': 'Super';
  const cueShow=t<5.5?span(t,3.53,3.77,4.31,4.54):span(t,6.01,6.26,9.62,9.85);
  const noteX=w/2+(small?-88:-21), noteY=small?188:165;
  return <svg viewBox={`0 0 ${w} ${h}`} width={w} height={h} aria-hidden="true" style={{fontFamily:'system-ui,sans-serif'}}>
    <Wallpaper w={w} h={h}/>
    <g fontFamily={mono} fontSize="10" fill="#f5e4d9" letterSpacing="1.6"><circle cx="22" cy="20" r="3" fill={accent}/><text x="33" y="23.5">DESKTOP PREVIEW</text><text textAnchor="end" x={w-19} y="23.5" letterSpacing="1">21:40</text></g>
    <g transform={`translate(${w/2-175} ${small?148:132})`}>
      <rect x="2" y="9" width="350" height="147" rx="12" fill="#141523" opacity=".17"/>
      <g opacity={1-term} transform={`translate(${-12*term} 0)`}><MapWindow/></g>
      <g opacity={term} transform={`translate(${12*(1-term)} 0)`}><Terminal/></g>
    </g>
    <g opacity={pad} transform={`translate(${noteX} ${noteY+11*(1-pad)})`}><ScratchNote/></g>
    <g transform={`translate(${bx} ${by})`}>
      <rect x="0" y="5" width={barW} height="56" rx="25" fill="#1d192d" opacity=".27"/>
      <rect width={barW} height="56" rx="25" fill="#242333" stroke="#a6a0b3" strokeOpacity=".55"/>
      {['Web','Term','Chat','4','Scratchpad'].map((name,i)=>{
        const active=i===0?(1-term)*(1-pad):i===1?term:i===4?pad:0;
        const width=widths[i], isEmpty=i===3,isPad=i===4;
        const iconX=isPad&&small?(width-24)/2:small?10:13;
        const bg=interpolateColors(active,[0,1],[isPad?'#4a4252':'#373547',accent]);
        const fg=interpolateColors(active,[0,1],['#e9e5ed',ink]);
        return <g key={name} transform={`translate(${10+xs[i]} 10)`}>
          <rect width={width} height="36" rx={isPad?12:18} fill={bg}/>
          {!isEmpty&&<g transform={`translate(${iconX} 6) scale(${isPad?.84:1-.36*hint})`}><Icon app={name}/></g>}
          {!isEmpty&&!(isPad&&small)&&<text x={iconX+30} y="24" fontSize={small?15:16} fontWeight="550" fill={fg}>{name}</text>}
          {!isPad&&<g opacity={isEmpty?1:hint} transform={isEmpty?`translate(${width/2+5*hint} ${18+8*hint})`:`translate(${iconX+20} 25)`}>
            <rect x="-8" y="-8" width="16" height="16" rx="4" fill="#252433" stroke="#696477" opacity={hint}/>
            <text textAnchor="middle" dominantBaseline="central" fontFamily={mono} fontSize={isEmpty?16-5*hint:11} fill={light}>{i+1}</text>
          </g>}
        </g>;
      })}
    </g>
    <g opacity={pointer} transform={`translate(${px} ${py})`}>
      {[1.35,11.55,14.53].map(start=>{const p=ease(t,start,start+.42);return <circle key={start} r={3+17*p} fill="none" stroke="#fff3d9" strokeWidth="1.7" opacity={p>0?1-p:0}/>;})}
      <path d="m0 0 3.1 20.2 5.1-6 6.9 6.6 3.1-3.2-6.9-6.6 7.5-2Z" fill="#fff6e7" stroke="#302a3b" strokeWidth="1.6" strokeLinejoin="round"/>
    </g>
    <g opacity={cueShow} transform={`translate(${w/2} ${h-27+3*(1-cueShow)})`}>
      <rect x="-40" y="-15" width="80" height="28" rx="8" fill="#201f31" stroke={hint>.5?accent:'#aca5ba'}/>
      <text textAnchor="middle" y="4.5" fontSize="13" fontFamily={mono} fill={hint>.5?accent:light}>{cue}</text>
    </g>
  </svg>;
}
