# Generates Resources/Icon/myna-icon.svg (full detail) and myna-icon-small.svg (for 16 and 32 px).
# Standard library only. Run: python3 scripts/icon/generate-svg.py
import os, random, math, sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'Resources', 'Icon')

def build(SMALL):
    random.seed(7)

    # --- stars (deterministic) ---
    stars=[]
    for _ in range(0 if SMALL else 70):
        x=random.uniform(120,904); y=random.uniform(120,904)
        # keep the centre clear-ish so the planet reads cleanly
        if (x-512)**2+(y-500)**2 < 300**2 and random.random()<0.85: continue
        r=random.choice([1.4,1.6,2,2.4,3,3.6]); o=random.uniform(0.35,0.95)
        stars.append(f'<circle cx="{x:.0f}" cy="{y:.0f}" r="{r}" fill="#fff" opacity="{o:.2f}"/>')
    sparkles=[] if SMALL else [(206,236,15),(822,206,19),(790,804,13),(236,772,11)]
    spark=lambda x,y,s: f'<path transform="translate({x} {y}) scale({s/14})" d="M0,-14 Q1.5,-1.5 14,0 Q1.5,1.5 0,14 Q-1.5,1.5 -14,0 Q-1.5,-1.5 0,-14Z" fill="#fff" opacity="0.92"/>'
    sparkles_svg='\n'.join(spark(*s) for s in sparkles)

    # --- ring geometry (local coords, centred on the planet) ---
    def arc(rx,ry,front):
        return (f'M {rx} 0 A {rx} {ry} 0 0 1 {-rx} 0' if front else f'M {-rx} 0 A {rx} {ry} 0 0 1 {rx} 0')
    rings=[(318,98,46,1.0),(272,82,9,0.8)] if SMALL else [(376,106,9,0.85),(342,96,28,1.0),(306,86,7,0.75)]
    def ring_paths(front, dim):
        out=[]
        for rx,ry,sw,op in rings:
            out.append(f'<path d="{arc(rx,ry,front)}" fill="none" stroke="url(#ringGrad)" stroke-width="{sw}" stroke-linecap="butt" opacity="{op*dim:.2f}"/>')
        return '\n'.join(out)

    # --- planet bands (curved like a cylinder seen from slightly above) ---
    bands=[(-110,44,'d',0.34),(-2,52,'d',0.34),(112,40,'d',0.32)] if SMALL else [(-160,5,'w',0.20),(-112,26,'d',0.30),(-58,6,'w',0.22),(-4,34,'d',0.30),(58,6,'w',0.20),(112,24,'d',0.28),(168,5,'w',0.18)]
    band_svg=[]
    for y,h,k,o in bands:
        col='#5a1050' if k=='d' else '#ffffff'
        band_svg.append(f'<path d="M -150 {y} Q 0 {y+22} 150 {y} L 150 {y+h} Q 0 {y+h+22} -150 {y+h} Z" fill="{col}" opacity="{o}"/>')
    bands_joined='\n'.join(band_svg)

    svg=f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
    <defs>
      <clipPath id="body"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath>
      <clipPath id="capsule"><rect x="-140" y="-215" width="280" height="430" rx="140"/></clipPath>

      <radialGradient id="space" cx="50%" cy="46%" r="75%">
        <stop offset="0" stop-color="#2b1868"/><stop offset="0.5" stop-color="#120a36"/><stop offset="1" stop-color="#030209"/>
      </radialGradient>
      <linearGradient id="planet" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="#ffeaa8"/><stop offset="0.30" stop-color="#ffab63"/><stop offset="0.62" stop-color="#f6568a"/><stop offset="1" stop-color="#b43cc4"/>
      </linearGradient>
      <linearGradient id="shade" x1="0" y1="0" x2="1" y2="0">
        <stop offset="0" stop-color="#1a0838" stop-opacity="0"/><stop offset="0.55" stop-color="#1a0838" stop-opacity="0.05"/><stop offset="1" stop-color="#12062c" stop-opacity="0.62"/>
      </linearGradient>
      <radialGradient id="shine" cx="32%" cy="22%" r="48%">
        <stop offset="0" stop-color="#fff" stop-opacity="0.55"/><stop offset="1" stop-color="#fff" stop-opacity="0"/>
      </radialGradient>
      <linearGradient id="ringGrad" x1="0" y1="0" x2="1" y2="0">
        <stop offset="0" stop-color="#8fe9ff"/><stop offset="0.5" stop-color="#fff3cf"/><stop offset="1" stop-color="#ffb0d8"/>
      </linearGradient>
      <radialGradient id="moon" cx="35%" cy="30%" r="75%">
        <stop offset="0" stop-color="#f2fffb"/><stop offset="0.55" stop-color="#7df0d2"/><stop offset="1" stop-color="#1fa68c"/>
      </radialGradient>
      <linearGradient id="stem" x1="0" y1="0" x2="1" y2="0">
        <stop offset="0" stop-color="#cdb8ff"/><stop offset="0.5" stop-color="#fff3cf"/><stop offset="1" stop-color="#b89bff"/>
      </linearGradient>
      <linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="#fff" stop-opacity="0.16"/><stop offset="0.35" stop-color="#fff" stop-opacity="0"/>
      </linearGradient>
      <filter id="blurL" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="46"/></filter>
      <filter id="blurM" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="22"/></filter>
      <filter id="blurS" x="-100%" y="-100%" width="300%" height="300%"><feGaussianBlur stdDeviation="9"/></filter>
      <filter id="shadow" x="-20%" y="-20%" width="140%" height="150%"><feGaussianBlur stdDeviation="16"/></filter>
    </defs>

    <!-- soft drop shadow under the icon body -->
    <rect x="100" y="118" width="824" height="824" rx="186" fill="#000" opacity="0.38" filter="url(#shadow)"/>

    <g clip-path="url(#body)">
      <rect width="1024" height="1024" fill="url(#space)"/>
      <!-- nebula -->
      <g style="mix-blend-mode:screen">
        <circle cx="760" cy="760" r="230" fill="#ff4f9a" opacity="0.17" filter="url(#blurL)"/>
        <circle cx="260" cy="250" r="220" fill="#38c8d8" opacity="0.18" filter="url(#blurL)"/>
        <circle cx="820" cy="260" r="150" fill="#7a4dff" opacity="0.28" filter="url(#blurL)"/>
      </g>
      <!-- distant orbit lines: the sound waves of the mic, drawn as orbits -->
      <g transform="translate(512 470) rotate(20)" fill="none" stroke="#fff">
        <ellipse rx="452" ry="168" stroke-width="3" opacity="0.10"/>
        <ellipse rx="540" ry="214" stroke-width="3" opacity="0.07"/>
      </g>
      <!-- stars -->
      {chr(10).join(stars)}
      {sparkles_svg}

      <!-- the planet-mic -->
      <g transform="translate(516 482) rotate(20) scale({1.16 if SMALL else 1.04})">
        <!-- warm halo -->
        <ellipse cx="0" cy="0" rx="260" ry="330" fill="#ff7a59" opacity="0.20" filter="url(#blurL)"/>
        <!-- ring, far side -->
        {ring_paths(False, 0.55)}
        <!-- stand: a short stem and a flat foot -->
        <rect x="-9" y="200" width="18" height="92" rx="9" fill="url(#stem)"/>
        <rect x="-84" y="278" width="168" height="20" rx="10" fill="url(#stem)"/>
        <!-- atmosphere glow -->
        <rect x="-150" y="-225" width="300" height="450" rx="150" fill="#ff9d7a" opacity="0.55" filter="url(#blurS)"/>
        <!-- capsule / planet -->
        <g>
          <rect x="-140" y="-215" width="280" height="430" rx="140" fill="url(#planet)"/>
          <g clip-path="url(#capsule)">
            {bands_joined}
            <rect x="-140" y="-215" width="280" height="430" fill="url(#shade)"/>
            <rect x="-140" y="-215" width="280" height="430" fill="url(#shine)"/>
          </g>
          <rect x="-139" y="-214" width="278" height="428" rx="139" fill="none" stroke="#fff" stroke-opacity="0.22" stroke-width="2"/>
        </g>
        <!-- ring, near side -->
        {ring_paths(True, 1.0)}
      </g>

      <!-- moon on a faint orbit -->
      <g transform="translate(516 482) rotate(20) scale({1.16 if SMALL else 1.04})">
        <circle cx="{250 if SMALL else 282}" cy="{-150 if SMALL else -128}" r="40" fill="#5ff2cf" opacity="0.65" filter="url(#blurM)"/>
        <circle cx="{250 if SMALL else 282}" cy="{-150 if SMALL else -128}" r="{36 if SMALL else 29}" fill="url(#moon)"/>
      </g>

      <!-- glass sheen -->
      <rect x="100" y="100" width="824" height="824" fill="url(#sheen)"/>
    </g>
    <rect x="101" y="101" width="822" height="822" rx="185" fill="none" stroke="#fff" stroke-opacity="0.14" stroke-width="2"/>
    </svg>'''
    return svg


for small in (False, True):
    name = 'myna-icon-small.svg' if small else 'myna-icon.svg'
    with open(os.path.join(OUT, name), 'w') as f:
        f.write(build(small))
    print('wrote', name)
