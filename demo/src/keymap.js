// Keyboard model: a 65% ANSI layout drawn on the cat's desk, plus the mapping
// from real input (web KeyboardEvent.code and macOS virtual keycodes) to the
// drawn key that should light up, its bubble label and the paw that hits it.
//
// This file is the single source of truth. tools/export-data.mjs writes it to
// art/data/keyboard.json so the macOS app can load the same table.

/** Drawn keys, row by row (row 0 = number row, nearest the cat). [id, widthUnits] */
export const ROWS = [
  [['grave', 1], ['1', 1], ['2', 1], ['3', 1], ['4', 1], ['5', 1], ['6', 1], ['7', 1], ['8', 1], ['9', 1], ['0', 1], ['minus', 1], ['equal', 1], ['backspace', 2], ['del', 1]],
  [['tab', 1.5], ['q', 1], ['w', 1], ['e', 1], ['r', 1], ['t', 1], ['y', 1], ['u', 1], ['i', 1], ['o', 1], ['p', 1], ['lbracket', 1], ['rbracket', 1], ['backslash', 1.5], ['pgup', 1]],
  [['caps', 1.75], ['a', 1], ['s', 1], ['d', 1], ['f', 1], ['g', 1], ['h', 1], ['j', 1], ['k', 1], ['l', 1], ['semicolon', 1], ['quote', 1], ['return', 2.25], ['pgdn', 1]],
  [['lshift', 2.25], ['z', 1], ['x', 1], ['c', 1], ['v', 1], ['b', 1], ['n', 1], ['m', 1], ['comma', 1], ['period', 1], ['slash', 1], ['rshift', 1.75], ['up', 1], ['end', 1]],
  [['lctrl', 1.25], ['lopt', 1.25], ['lcmd', 1.25], ['space', 6.25], ['rcmd', 1], ['ropt', 1], ['fn', 1], ['left', 1], ['down', 1], ['right', 1]],
];
export const UNITS_WIDE = 16;

/** Keys typed by the user's LEFT hand in touch typing. Everything else is right hand, except 'space' (thumb). */
export const LEFT_HAND = new Set([
  'grave', '1', '2', '3', '4', '5',
  'tab', 'q', 'w', 'e', 'r', 't',
  'caps', 'a', 's', 'd', 'f', 'g',
  'lshift', 'z', 'x', 'c', 'v', 'b',
  'lctrl', 'lopt', 'lcmd',
]);
export const THUMB = new Set(['space']);

/** Cap colour classes. 'accent' caps use theme.keyAccent, 'mod' caps use theme.keyMod. */
export const ACCENT = new Set(['grave', 'return']);
export const MOD = new Set(['backspace', 'del', 'tab', 'backslash', 'pgup', 'caps', 'pgdn', 'lshift', 'rshift', 'up', 'end', 'lctrl', 'lopt', 'lcmd', 'rcmd', 'ropt', 'fn', 'left', 'down', 'right']);

// [webCode, macVirtualKeycode, drawnKeyId, bubbleLabel]
// macVirtualKeycode = Carbon kVK_* constant (HIToolbox/Events.h). null = no mac equivalent.
// Labels are US-ANSI fallbacks; the mac app should prefer the live layout's
// character via UCKeyTranslate for printable keys (see MACOS_IMPLEMENTATION.md).
export const INPUT_MAP = [
  ['Backquote', 0x32, 'grave', '`'],
  ['Escape', 0x35, 'grave', 'esc'],
  ['IntlBackslash', 0x0a, 'grave', '§'],
  ['Digit1', 0x12, '1', '1'], ['Digit2', 0x13, '2', '2'], ['Digit3', 0x14, '3', '3'], ['Digit4', 0x15, '4', '4'], ['Digit5', 0x17, '5', '5'],
  ['Digit6', 0x16, '6', '6'], ['Digit7', 0x1a, '7', '7'], ['Digit8', 0x1c, '8', '8'], ['Digit9', 0x19, '9', '9'], ['Digit0', 0x1d, '0', '0'],
  ['Minus', 0x1b, 'minus', '-'], ['Equal', 0x18, 'equal', '='],
  ['Backspace', 0x33, 'backspace', '⌫'],
  ['Delete', 0x75, 'del', '⌦'], ['Insert', 0x72, 'del', 'ins'], ['Home', 0x73, 'del', 'home'],
  ['Tab', 0x30, 'tab', '⇥'],
  ['KeyQ', 0x0c, 'q', 'Q'], ['KeyW', 0x0d, 'w', 'W'], ['KeyE', 0x0e, 'e', 'E'], ['KeyR', 0x0f, 'r', 'R'], ['KeyT', 0x11, 't', 'T'],
  ['KeyY', 0x10, 'y', 'Y'], ['KeyU', 0x20, 'u', 'U'], ['KeyI', 0x22, 'i', 'I'], ['KeyO', 0x1f, 'o', 'O'], ['KeyP', 0x23, 'p', 'P'],
  ['BracketLeft', 0x21, 'lbracket', '['], ['BracketRight', 0x1e, 'rbracket', ']'], ['Backslash', 0x2a, 'backslash', '\\'],
  ['PageUp', 0x74, 'pgup', '⇞'],
  ['CapsLock', 0x39, 'caps', '⇪'],
  ['KeyA', 0x00, 'a', 'A'], ['KeyS', 0x01, 's', 'S'], ['KeyD', 0x02, 'd', 'D'], ['KeyF', 0x03, 'f', 'F'], ['KeyG', 0x05, 'g', 'G'],
  ['KeyH', 0x04, 'h', 'H'], ['KeyJ', 0x26, 'j', 'J'], ['KeyK', 0x28, 'k', 'K'], ['KeyL', 0x25, 'l', 'L'],
  ['Semicolon', 0x29, 'semicolon', ';'], ['Quote', 0x27, 'quote', "'"],
  ['Enter', 0x24, 'return', '⏎'], ['NumpadEnter', 0x4c, 'return', '⏎'],
  ['PageDown', 0x79, 'pgdn', '⇟'],
  ['ShiftLeft', 0x38, 'lshift', '⇧'],
  ['KeyZ', 0x06, 'z', 'Z'], ['KeyX', 0x07, 'x', 'X'], ['KeyC', 0x08, 'c', 'C'], ['KeyV', 0x09, 'v', 'V'], ['KeyB', 0x0b, 'b', 'B'],
  ['KeyN', 0x2d, 'n', 'N'], ['KeyM', 0x2e, 'm', 'M'], ['Comma', 0x2b, 'comma', ','], ['Period', 0x2f, 'period', '.'], ['Slash', 0x2c, 'slash', '/'],
  ['ShiftRight', 0x3c, 'rshift', '⇧'],
  ['ArrowUp', 0x7e, 'up', '↑'], ['End', 0x77, 'end', 'end'],
  ['ControlLeft', 0x3b, 'lctrl', '⌃'], ['AltLeft', 0x3a, 'lopt', '⌥'], ['MetaLeft', 0x37, 'lcmd', '⌘'],
  ['Space', 0x31, 'space', 'space'],
  ['MetaRight', 0x36, 'rcmd', '⌘'], ['AltRight', 0x3d, 'ropt', '⌥'], ['ControlRight', 0x3e, 'fn', '⌃'], ['Fn', 0x3f, 'fn', 'fn'],
  ['ArrowLeft', 0x7b, 'left', '←'], ['ArrowDown', 0x7d, 'down', '↓'], ['ArrowRight', 0x7c, 'right', '→'],
  // Function row folds onto the number row (65% boards have no F-row).
  ['F1', 0x7a, '1', 'F1'], ['F2', 0x78, '2', 'F2'], ['F3', 0x63, '3', 'F3'], ['F4', 0x76, '4', 'F4'], ['F5', 0x60, '5', 'F5'], ['F6', 0x61, '6', 'F6'],
  ['F7', 0x62, '7', 'F7'], ['F8', 0x64, '8', 'F8'], ['F9', 0x65, '9', 'F9'], ['F10', 0x6d, '0', 'F10'], ['F11', 0x67, 'minus', 'F11'], ['F12', 0x6f, 'equal', 'F12'],
  ['F13', 0x69, 'del', 'F13'], ['F14', 0x6b, 'del', 'F14'], ['F15', 0x71, 'del', 'F15'],
  // Numpad folds onto the main block.
  ['Numpad0', 0x52, '0', '0'], ['Numpad1', 0x53, '1', '1'], ['Numpad2', 0x54, '2', '2'], ['Numpad3', 0x55, '3', '3'], ['Numpad4', 0x56, '4', '4'],
  ['Numpad5', 0x57, '5', '5'], ['Numpad6', 0x58, '6', '6'], ['Numpad7', 0x59, '7', '7'], ['Numpad8', 0x5b, '8', '8'], ['Numpad9', 0x5c, '9', '9'],
  ['NumpadDecimal', 0x41, 'period', '.'], ['NumpadMultiply', 0x43, '8', '*'], ['NumpadAdd', 0x45, 'equal', '+'], ['NumpadSubtract', 0x4e, 'minus', '-'],
  ['NumpadDivide', 0x4b, 'slash', '/'], ['NumpadEqual', 0x51, 'equal', '='], ['NumLock', 0x47, 'del', 'clear'],
  // JIS extras.
  ['IntlYen', 0x5d, 'backslash', '¥'], ['IntlRo', 0x5e, 'slash', '_'], ['NumpadComma', 0x5f, 'comma', ','], ['Lang2', 0x66, 'lcmd', '英数'], ['Lang1', 0x68, 'rcmd', 'かな'],
];

export const BY_WEB = new Map(INPUT_MAP.map(([w, m, k, l]) => [w, { key: k, label: l }]));
export const BY_MAC = new Map(INPUT_MAP.filter((r) => r[1] != null).map(([w, m, k, l]) => [m, { key: k, label: l }]));

/**
 * Which paw should hit a drawn key. 'L' / 'R' are the USER's hands.
 * The renderer mirrors: user's left hand = the paw on the left of the screen.
 */
export function handFor(keyId) {
  if (THUMB.has(keyId)) return 'thumb';
  return LEFT_HAND.has(keyId) ? 'L' : 'R';
}
