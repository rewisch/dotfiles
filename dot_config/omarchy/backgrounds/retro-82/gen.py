import random, re, sys
GRID = '--no-grid' not in sys.argv
OUT = 'arch-retro-82-nogrid' if not GRID else 'arch-retro-82'
random.seed(82)
W, H = 2880, 1800
logo = re.search(r'<path d="([^"]+)" fill-rule', open('/usr/share/pixmaps/archlinux-logo.svg').read()).group(1)

# retro-82 palette
BG, DBG, DDBG, LBG = "#05182e", "#031222", "#020c17", "#0a2540"
FG, LFG = "#f6dcac", "#a7c9c6"
ACC, RED, YEL = "#faa968", "#f85525", "#e97b3c"
GREEN, BLUE, CYAN, MUTED, SEL = "#028391", "#3f8f8a", "#8cbfb8", "#2a6b78", "#134e5a"

HOR = 1250            # horizon
CX, CY, R = 1440, 900, 540   # sun
S = 4.0               # logo scale (256 -> 1024)
TX = CX - 128*S
TY = 1262 - 244*S     # logo base sits just under the horizon line

out = []
a = out.append
a(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}">')
a(f'''<defs>
  <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{DDBG}"/><stop offset="0.55" stop-color="{BG}"/><stop offset="1" stop-color="{LBG}"/>
  </linearGradient>
  <linearGradient id="ground" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{LBG}"/><stop offset="1" stop-color="{DDBG}"/>
  </linearGradient>
  <linearGradient id="sun" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{FG}"/><stop offset="0.35" stop-color="{ACC}"/><stop offset="0.75" stop-color="{YEL}"/><stop offset="1" stop-color="{RED}"/>
  </linearGradient>
  <linearGradient id="logofill" x1="0" y1="0" x2="0" y2="1">
    <stop offset="0" stop-color="{LBG}"/><stop offset="1" stop-color="{DDBG}"/>
  </linearGradient>
  <linearGradient id="gridfade" gradientUnits="userSpaceOnUse" x1="0" y1="{HOR}" x2="0" y2="{H}">
    <stop offset="0" stop-color="{GREEN}" stop-opacity="0.15"/><stop offset="0.35" stop-color="{BLUE}" stop-opacity="0.9"/><stop offset="1" stop-color="{CYAN}" stop-opacity="0.35"/>
  </linearGradient>
  <radialGradient id="sunglow" cx="0.5" cy="0.5" r="0.5">
    <stop offset="0.6" stop-color="{ACC}" stop-opacity="0.55"/><stop offset="1" stop-color="{ACC}" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="vignette" cx="0.5" cy="0.5" r="0.75">
    <stop offset="0.55" stop-color="{DDBG}" stop-opacity="0"/><stop offset="1" stop-color="{DDBG}" stop-opacity="0.75"/>
  </radialGradient>
  <radialGradient id="reflect" gradientUnits="userSpaceOnUse" cx="{CX}" cy="{HOR}" r="{R}" gradientTransform="translate(0,{HOR}) scale(1,0.55) translate(0,-{HOR})">
    <stop offset="0" stop-color="{ACC}" stop-opacity="0.32"/><stop offset="0.6" stop-color="{ACC}" stop-opacity="0.12"/><stop offset="1" stop-color="{ACC}" stop-opacity="0"/>
  </radialGradient>
  <filter id="blur30" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="30"/></filter>
  <filter id="blur14" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="14"/></filter>
  <filter id="blur4" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="4"/></filter>
  <clipPath id="skyclip"><rect x="0" y="0" width="{W}" height="{HOR}"/></clipPath>
  <mask id="sunmask">
    <rect x="0" y="0" width="{W}" height="{H}" fill="white"/>''')
# scan-line stripes over the lower sun, thickening toward the horizon
y = CY + 40
gap, thick = 44, 6
while y < HOR:
    a(f'    <rect x="0" y="{y:.0f}" width="{W}" height="{thick:.0f}" fill="black"/>')
    y += gap + thick
    thick *= 1.28
    gap *= 0.86
a('  </mask>\n</defs>')

# sky + ground
a(f'<rect width="{W}" height="{HOR}" fill="url(#sky)"/>')
a(f'<rect y="{HOR}" width="{W}" height="{H-HOR}" fill="url(#ground)"/>')

# stars
for _ in range(260):
    x, yy = random.uniform(0, W), random.uniform(0, HOR - 80)
    if (x-CX)**2 + (yy-CY)**2 < (R+60)**2: continue
    r = random.choice([1.2, 1.6, 2.2, 2.8])
    op = random.uniform(0.25, 0.9)
    col = random.choice([FG, LFG, CYAN, FG])
    a(f'<circle cx="{x:.0f}" cy="{yy:.0f}" r="{r}" fill="{col}" opacity="{op:.2f}"/>')

# sun glow + sun (clipped to sky, striped)
a(f'<g clip-path="url(#skyclip)">')
a(f'  <circle cx="{CX}" cy="{CY}" r="{R+180}" fill="url(#sunglow)" filter="url(#blur30)"/>')
a(f'  <circle cx="{CX}" cy="{CY}" r="{R}" fill="url(#sun)" mask="url(#sunmask)"/>')
a('</g>')

# horizon glow line
a(f'<rect x="0" y="{HOR-3}" width="{W}" height="6" fill="{CYAN}" opacity="0.9" filter="url(#blur4)"/>')
a(f'<rect x="0" y="{HOR-1}" width="{W}" height="2" fill="{FG}" opacity="0.9"/>')

# perspective grid
if GRID:
  a('<g stroke="url(#gridfade)" stroke-width="2.5" fill="none">')
  N = 14
  for k in range(1, N+1):
    yy = HOR + (H-HOR) * (k/N)**2.1
    a(f'  <line x1="0" y1="{yy:.1f}" x2="{W}" y2="{yy:.1f}"/>')
  for i in range(-16, 17):
    xb = CX + i * 320
    a(f'  <line x1="{CX}" y1="{HOR}" x2="{xb}" y2="{H}"/>')
  a('</g>')
else:
  # calm water: faint sun reflection fading into the dark ground
  a(f'<rect x="0" y="{HOR}" width="{W}" height="{H-HOR}" fill="url(#reflect)"/>')

# Arch logo: outer glow, then dark silhouette with cyan edge
tr = f'translate({TX:.1f},{TY:.1f}) scale({S})'
a(f'<path d="{logo}" transform="{tr}" fill="none" stroke="{CYAN}" stroke-width="16" stroke-linejoin="round" opacity="0.7" filter="url(#blur14)"/>')
a(f'<path d="{logo}" transform="{tr}" fill="url(#logofill)" fill-rule="evenodd"/>')
a(f'<path d="{logo}" transform="{tr}" fill="none" stroke="{CYAN}" stroke-width="1.4" stroke-linejoin="round" opacity="0.95"/>')

# vignette
a(f'<rect width="{W}" height="{H}" fill="url(#vignette)"/>')
a('</svg>')
open(OUT + '.svg', 'w').write('\n'.join(out))
