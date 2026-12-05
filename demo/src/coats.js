// Coats (cat colour schemes) and desk themes (keyboard / mouse / mat colours).
// Exported to art/data/coats.json + art/data/themes.json for the macOS app.
//
// Coat fields
//   base       main fur
//   ink        outline colour (default INK)
//   belly      chest bib + muzzle + chin colour, or null
//   blaze      true = white stripe up the forehead (bicolours)
//   socks      paw colour (null = belly if present, else base)
//   stripes    tabby marking colour, or null
//   patches    [c1, c2] calico / tortie patch colours, or null
//   points     colour-point (Siamese-style) mask/ears/paws/tail colour, or null
//   eyes       iris colour, or [left, right] for odd eyes
//   nose, innerEar, whisker
export const INK = '#2b211d';

export const COATS = [
  { id: 'tuxedo', name: 'Tuxedo', base: '#26221f', belly: '#f8f4ec', eyes: '#a6d36d', nose: '#e58d9b', innerEar: '#7d5560', whisker: '#f3eee6' },
  { id: 'ginger', name: 'Ginger tabby', base: '#f2a453', stripes: '#d7772c', belly: '#fff1de', eyes: '#e8b62e', nose: '#ef8786', innerEar: '#f8baa6', whisker: '#fff8ee' },
  { id: 'brown', name: 'Brown tabby', base: '#a08868', stripes: '#4d3f31', belly: '#f0e6d4', eyes: '#a2c46a', nose: '#c4786b', innerEar: '#d9a597', whisker: '#fbf6ec' },
  { id: 'calico', name: 'Calico', base: '#fcf8f0', patches: ['#ec943d', '#2f2825'], eyes: '#e3b53f', nose: '#f39ca7', innerEar: '#f7c3c6', whisker: '#3a322e' },
  { id: 'tortie', name: 'Tortoiseshell', base: '#2e2521', patches: ['#c9692c', '#8b4a27'], eyes: '#eaa63b', nose: '#5c3c36', innerEar: '#6f4a44', whisker: '#e9e1d6' },
  { id: 'siamese', name: 'Siamese', base: '#f4e8d2', points: '#4c3a30', eyes: '#6bb6ea', nose: '#4c3a30', innerEar: '#6e5446', whisker: '#fbf7f0' },
  { id: 'flame', name: 'Flame point', base: '#fcf3e6', points: '#e98f45', eyes: '#7cc3f0', nose: '#f0a0a0', innerEar: '#f3b393', whisker: '#fffaf2' },
  { id: 'black', name: 'Black', base: '#1f1c1b', ink: '#0c0a09', eyes: '#f4c534', nose: '#3c3433', innerEar: '#45363a', whisker: '#d7d1c9' },
  { id: 'snow', name: 'Snow (odd eyes)', base: '#fcfaf5', eyes: ['#78bff0', '#e9c23d'], nose: '#f6a9b5', innerEar: '#f8c5cc', whisker: '#c9c0b6' },
  { id: 'blue', name: 'Blue', base: '#8794a5', eyes: '#93c86b', nose: '#6b7584', innerEar: '#b39aa4', whisker: '#eef1f5' },
  { id: 'graywhite', name: 'Gray & white', base: '#7d848e', belly: '#f8f6f0', blaze: true, eyes: '#cfd56a', nose: '#f2a1ab', innerEar: '#e7b6bd', whisker: '#fbfaf6' },
  { id: 'gingerwhite', name: 'Ginger & white', base: '#ef9b45', stripes: '#dd8137', belly: '#fdf7ec', blaze: true, eyes: '#a9c95b', nose: '#f39189', innerEar: '#f8bda6', whisker: '#fffaf2' },
  { id: 'cream', name: 'Cream', base: '#f3dbb0', stripes: '#e4bf88', belly: '#fdf5e6', eyes: '#e6a238', nose: '#f2a199', innerEar: '#f6c2b4', whisker: '#fffaf2' },
  { id: 'silver', name: 'Silver tabby', base: '#d5d9dd', stripes: '#6b737b', belly: '#f5f6f7', eyes: '#83c672', nose: '#da8c8d', innerEar: '#e9b8bd', whisker: '#ffffff' },
  { id: 'cocoa', name: 'Cocoa', base: '#6d4b3b', belly: '#efe1cf', eyes: '#e7b53c', nose: '#c98e83', innerEar: '#a5766b', whisker: '#f4ece2' },
];
export const COAT_BY_ID = new Map(COATS.map((c) => [c.id, c]));

/** Fill in derived fields so the renderer never has to null-check. */
export function resolveCoat(c) {
  const eyes = Array.isArray(c.eyes) ? c.eyes : [c.eyes, c.eyes];
  return {
    ink: INK, belly: null, blaze: false, stripes: null, patches: null, points: null,
    ...c,
    eyesLR: eyes,
    socks: c.socks || c.points || c.belly || c.base,
  };
}

// Desk themes: keyboard case & caps, mouse, desk mat, plus UI accents.
export const THEMES = [
  { id: 'oat', name: 'Oat', case: '#efe6d8', caseSide: '#d3c6b3', key: '#fffaf1', keyLip: '#ddd2c1', keyMod: '#e6dccd', keyAccent: '#84c6b1', keyLit: '#ffcf47', mouse: '#fffaf1', mouseSide: '#ddd2c1', mouseLit: '#ffcf47', mat: '#8fa5c6', matStitch: '#eef2f8', bubble: '#fffdf8', bubbleInk: '#2b211d' },
  { id: 'midnight', name: 'Midnight', case: '#30354a', caseSide: '#20243a', key: '#4c536c', keyLip: '#363c52', keyMod: '#424860', keyAccent: '#f2906c', keyLit: '#ffd35c', mouse: '#4c536c', mouseSide: '#363c52', mouseLit: '#ffd35c', mat: '#cdbfa9', matStitch: '#f7f1e6', bubble: '#fffdf8', bubbleInk: '#2b211d' },
  { id: 'matcha', name: 'Matcha', case: '#e4ecd9', caseSide: '#c2cfb2', key: '#fbfdf6', keyLip: '#d4dec7', keyMod: '#e3ead8', keyAccent: '#97bd64', keyLit: '#ffcf47', mouse: '#fbfdf6', mouseSide: '#d4dec7', mouseLit: '#ffcf47', mat: '#c99f8f', matStitch: '#f8ece6', bubble: '#fffdf8', bubbleInk: '#2b211d' },
  { id: 'sakura', name: 'Sakura', case: '#f9e3ea', caseSide: '#e3bfcb', key: '#fff8fa', keyLip: '#ecd3db', keyMod: '#f5dfe6', keyAccent: '#ef93ad', keyLit: '#ffd35c', mouse: '#fff8fa', mouseSide: '#ecd3db', mouseLit: '#ffd35c', mat: '#9fc2b2', matStitch: '#eef7f2', bubble: '#fffdf8', bubbleInk: '#2b211d' },
];
export const THEME_BY_ID = new Map(THEMES.map((t) => [t.id, t]));
