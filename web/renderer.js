'use strict';

const sessionList = document.getElementById('session-list');
const newSessionBtn = document.getElementById('new-session');
const cwdSelect = document.getElementById('cwd-select');
const chooseDirBtn = document.getElementById('choose-dir');
const cwdCurrentEl = document.getElementById('cwd-current');
const terminalHost = document.getElementById('terminal-host');
const inputEl = document.getElementById('command-input');
const sendBtn = document.getElementById('send-btn');
const recordBtn = document.getElementById('record-btn');
const retryBtn = document.getElementById('retry-btn');
const resizeHandle = document.getElementById('input-resize-handle');

let userInputHeight = null;

const HOME = window.term.homedir;
const sessions = new Map();
let activeId = null;
let counter = 0;

const defaultDirs = [
  { label: '~ (Home)', path: HOME },
  { label: '~/Documents', path: `${HOME}/Documents` },
  { label: '~/Desktop', path: `${HOME}/Desktop` },
  { label: '~/Downloads', path: `${HOME}/Downloads` },
];

function loadSavedDirs() {
  try {
    const raw = localStorage.getItem('savedDirs');
    return raw ? JSON.parse(raw) : [];
  } catch {
    return [];
  }
}

function saveSavedDir(p) {
  if (!p) return;
  const saved = loadSavedDirs().filter((x) => x !== p);
  saved.unshift(p);
  while (saved.length > 10) saved.pop();
  localStorage.setItem('savedDirs', JSON.stringify(saved));
}

function shortenPath(p) {
  if (!p) return '';
  return p.startsWith(HOME) ? '~' + p.slice(HOME.length) : p;
}

function renderDirOptions(selectedPath) {
  cwdSelect.innerHTML = '';
  const placeholder = document.createElement('option');
  placeholder.value = '';
  placeholder.textContent = 'Change to…';
  placeholder.disabled = true;
  placeholder.selected = !selectedPath;
  cwdSelect.appendChild(placeholder);

  const ogCommon = document.createElement('optgroup');
  ogCommon.label = 'Common';
  for (const d of defaultDirs) {
    const o = document.createElement('option');
    o.value = d.path;
    o.textContent = d.label;
    if (d.path === selectedPath) o.selected = true;
    ogCommon.appendChild(o);
  }
  cwdSelect.appendChild(ogCommon);

  const saved = loadSavedDirs();
  if (saved.length) {
    const og = document.createElement('optgroup');
    og.label = 'Recent';
    for (const p of saved) {
      const o = document.createElement('option');
      o.value = p;
      o.textContent = shortenPath(p);
      if (p === selectedPath) o.selected = true;
      og.appendChild(o);
    }
    cwdSelect.appendChild(og);
  }
}

function shellEscape(p) {
  return `'${String(p).replace(/'/g, `'\\''`)}'`;
}

function changeActiveCwd(path) {
  if (!path || !activeId) return;
  const s = sessions.get(activeId);
  if (!s) return;
  window.term.write(activeId, ` cd ${shellEscape(path)}\r`);
}

cwdSelect.addEventListener('change', () => {
  const p = cwdSelect.value;
  if (!p) return;
  changeActiveCwd(p);
  cwdSelect.blur();
});

chooseDirBtn.addEventListener('click', async () => {
  const p = await window.term.chooseDirectory();
  if (!p) return;
  saveSavedDir(p);
  renderDirOptions(p);
  changeActiveCwd(p);
});

newSessionBtn.addEventListener('click', () => {
  createSession();
});

function ensureFit(s) {
  // Skip hidden / zero-sized containers — fitting them computes garbage dimensions
  // and corrupts the pty's view of the terminal width.
  if (!s.container.offsetWidth || !s.container.offsetHeight) return;
  try {
    // xterm's resize resets the normal buffer's viewport to the top of the
    // scrollback, which reads as a jump to the top every time the input
    // textarea grows a line. Capture where the viewport was before the fit so
    // we can put it back afterward.
    const buf = s.term.buffer && s.term.buffer.active;
    const wasAtBottom = buf ? buf.viewportY >= buf.baseY : true;
    const savedViewportY = buf ? buf.viewportY : 0;
    s.fitAddon.fit();
    const { cols, rows } = s.term;
    if (!cols || !rows) return;
    if (s.id) window.term.resize(s.id, cols, rows);
    // Restore the scroll position. If the user was at the bottom (incl.
    // full-screen TUIs like claude code / vim on the alternate buffer), snap
    // back to the bottom. Otherwise jump back to the line they were reading so
    // the resize doesn't yank them to the top.
    if (wasAtBottom) {
      s.term.scrollToBottom();
    } else {
      s.term.scrollToLine(savedViewportY);
    }
  } catch {
    /* ignore */
  }
}

async function createSession(opts = {}) {
  counter += 1;
  const tempName = `Terminal ${counter}`;

  const container = document.createElement('div');
  container.className = 'terminal-container';
  container.style.display = 'none';
  terminalHost.appendChild(container);

  const term = new Terminal({
    fontFamily: 'Menlo, ui-monospace, monospace',
    fontSize: 15,
    theme: {
      background: '#fbf6e8',
      foreground: '#1a1a1a',
      cursor: '#d4af37',
      cursorAccent: '#fbf6e8',
      selectionBackground: 'rgba(212,175,55,0.32)',
      selectionForeground: '#1a1a1a',
      black: '#000000',
      red: '#990000',
      green: '#00803e',
      yellow: '#806600',
      blue: '#0000b2',
      magenta: '#b200b2',
      cyan: '#00868b',
      white: '#a0a0a0',
      brightBlack: '#555555',
      brightRed: '#e50000',
      brightGreen: '#00a800',
      brightYellow: '#b8860b',
      brightBlue: '#0000ff',
      brightMagenta: '#e500e5',
      brightCyan: '#00aaaf',
      brightWhite: '#7a7a7a',
    },
    cursorBlink: true,
    scrollback: 10000,
    allowProposedApi: true,
    macOptionIsMeta: true,
    rightClickSelectsWord: true,
  });

  const fitAddon = new FitAddon.FitAddon();
  term.loadAddon(fitAddon);
  term.open(container);

  const listItem = document.createElement('li');
  listItem.className = 'session-item';
  const labelSpan = document.createElement('span');
  labelSpan.className = 'session-label';
  labelSpan.textContent = tempName;
  labelSpan.title = 'Double-click to rename';
  listItem.appendChild(labelSpan);
  const closeBtn = document.createElement('button');
  closeBtn.className = 'session-close';
  closeBtn.textContent = '×';
  closeBtn.title = 'Close session';
  listItem.appendChild(closeBtn);
  sessionList.appendChild(listItem);

  const session = {
    id: null,
    term,
    fitAddon,
    container,
    listItem,
    labelSpan,
    cwd: opts.cwd || HOME,
    name: tempName,
    customName: false,
    onDataOff: null,
    onExitOff: null,
    history: [],
    historyIndex: -1,
    historyDraft: '',
    composing: '',
  };

  closeBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    if (session.id) closeSession(session.id);
    else cleanupOrphan(session);
  });
  listItem.addEventListener('click', () => {
    if (session.id) activate(session.id);
  });
  labelSpan.addEventListener('dblclick', (e) => {
    e.stopPropagation();
    e.preventDefault();
    beginRename(session);
  });

  container.style.display = '';
  fitAddon.fit();
  const cols = term.cols;
  const rows = term.rows;

  let id;
  try {
    id = await window.term.spawn({ cwd: session.cwd, cols, rows });
  } catch (err) {
    container.style.display = 'none';
    labelSpan.textContent = 'Error';
    term.write(`\r\n\x1b[31mFailed to spawn shell: ${err && err.message ? err.message : err}\x1b[0m\r\n`);
    return;
  }

  session.id = id;
  sessions.set(id, session);
  updateSessionLabel(session);

  term.parser.registerOscHandler(7, (data) => {
    try {
      const m = data.match(/^file:\/\/[^/]*(\/.*)$/);
      if (m) {
        const decoded = decodeURIComponent(m[1]);
        session.cwd = decoded;
        if (activeId === session.id) updateCwdDisplay(decoded);
        updateSessionLabel(session);
      }
    } catch {
      /* ignore */
    }
    return false;
  });

  session.onDataOff = window.term.onData(id, (data) => {
    term.write(data);
  });
  session.onExitOff = window.term.onExit(id, () => {
    closeSession(id);
  });

  term.onData((data) => {
    if (session.id) window.term.write(session.id, data);
  });
  term.onResize(({ cols, rows }) => {
    if (session.id) window.term.resize(session.id, cols, rows);
  });

  activate(id);
}

function activate(id) {
  if (activeId === id) {
    const s = sessions.get(id);
    if (s) {
      ensureFit(s);
      inputEl.focus();
    }
    return;
  }
  if (activeId) {
    const prev = sessions.get(activeId);
    if (prev) prev.composing = inputEl.value;
  }
  activeId = id;
  for (const s of sessions.values()) {
    const isActive = s.id === id;
    s.container.style.display = isActive ? '' : 'none';
    s.listItem.classList.toggle('active', isActive);
  }
  const s = sessions.get(id);
  if (s) {
    inputEl.value = s.composing || '';
    autoResizeInput();
    inputEl.disabled = false;
    sendBtn.disabled = false;
    requestAnimationFrame(() => {
      ensureFit(s);
      inputEl.focus();
    });
    updateCwdDisplay(s.cwd);
  }
}

function cleanupOrphan(session) {
  if (session.onDataOff) session.onDataOff();
  if (session.onExitOff) session.onExitOff();
  try { session.term.dispose(); } catch {}
  session.container.remove();
  session.listItem.remove();
}

function closeSession(id) {
  const s = sessions.get(id);
  if (!s) return;
  if (s.onDataOff) s.onDataOff();
  if (s.onExitOff) s.onExitOff();
  window.term.kill(id);
  try { s.term.dispose(); } catch {}
  s.container.remove();
  s.listItem.remove();
  sessions.delete(id);
  if (activeId === id) {
    activeId = null;
    const next = sessions.keys().next().value;
    if (next) {
      activate(next);
    } else {
      updateCwdDisplay(null);
      inputEl.value = '';
      inputEl.disabled = true;
      sendBtn.disabled = true;
      autoResizeInput();
    }
  }
}

function updateCwdDisplay(cwd) {
  if (!cwd) {
    cwdCurrentEl.textContent = '';
    cwdCurrentEl.title = '';
    return;
  }
  cwdCurrentEl.textContent = shortenPath(cwd);
  cwdCurrentEl.title = cwd;
}

function updateSessionLabel(session) {
  if (session.customName) {
    session.labelSpan.textContent = session.name;
    session.labelSpan.title = session.cwd || session.name;
    return;
  }
  const cwd = session.cwd || '';
  const short = shortenPath(cwd);
  const tail = short.split('/').filter(Boolean).pop() || short || session.name;
  session.labelSpan.textContent = tail;
  session.labelSpan.title = cwd;
}

function beginRename(session) {
  if (session.labelSpan.querySelector('input')) return;
  const current = session.labelSpan.textContent;
  const input = document.createElement('input');
  input.type = 'text';
  input.className = 'session-rename-input';
  input.value = current;
  input.spellcheck = false;
  input.autocapitalize = 'off';
  input.autocomplete = 'off';
  session.labelSpan.textContent = '';
  session.labelSpan.appendChild(input);
  requestAnimationFrame(() => {
    input.focus();
    input.select();
  });

  let finished = false;
  const commit = (save) => {
    if (finished) return;
    finished = true;
    if (save) {
      const next = input.value.trim();
      if (next.length) {
        session.name = next;
        session.customName = true;
      }
    }
    updateSessionLabel(session);
  };

  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') {
      e.preventDefault();
      commit(true);
    } else if (e.key === 'Escape') {
      e.preventDefault();
      commit(false);
    }
    e.stopPropagation();
  });
  input.addEventListener('blur', () => commit(true));
  input.addEventListener('click', (e) => e.stopPropagation());
  input.addEventListener('dblclick', (e) => e.stopPropagation());
}

let resizeTimer = null;
window.addEventListener('resize', () => {
  if (resizeTimer) clearTimeout(resizeTimer);
  resizeTimer = setTimeout(() => {
    // Only fit the active session — hidden containers have zero size and
    // fitting them collapses the pty width.
    const s = activeId ? sessions.get(activeId) : null;
    if (s) ensureFit(s);
  }, 60);
});

// The textarea auto-grows as the user types, which shrinks terminal-host.
// We deliberately do NOT re-fit the terminal on that growth. Re-fitting sends
// a new row count to the pty (SIGWINCH), and a full-screen TUI like Claude
// Code repaints on SIGWINCH — resetting its own scroll position, which reads
// as the terminal "jumping to the top" every time you reach a new line in the
// input box. Since #terminal-host is overflow:hidden, letting the input box
// grow simply clips the bottom rows behind it while composing; when you send
// and the box collapses, the full view comes back, with no resize at all.
//
// Genuine size changes are still handled: window resizes by the window
// 'resize' listener below, and deliberate input-box resizing by the resize
// handle's own fit calls.

document.addEventListener('keydown', (e) => {
  if ((e.metaKey || e.ctrlKey) && e.key === 't') {
    e.preventDefault();
    createSession();
  } else if ((e.metaKey || e.ctrlKey) && e.key === 'w') {
    if (activeId) {
      e.preventDefault();
      closeSession(activeId);
    }
  }
});

function autoResizeInput() {
  if (userInputHeight !== null) {
    inputEl.style.height = userInputHeight + 'px';
    inputEl.style.maxHeight = userInputHeight + 'px';
    return;
  }
  inputEl.style.maxHeight = '200px';
  inputEl.style.height = 'auto';
  const h = Math.min(200, Math.max(38, inputEl.scrollHeight));
  inputEl.style.height = h + 'px';
}

function cursorOnFirstLine(el) {
  return el.value.substring(0, el.selectionStart).indexOf('\n') === -1;
}

function cursorOnLastLine(el) {
  return el.value.substring(el.selectionEnd).indexOf('\n') === -1;
}

function sendInput() {
  if (!activeId) return;
  const s = sessions.get(activeId);
  if (!s) return;
  const text = inputEl.value;
  if (text.length) {
    // If the TUI has bracketed paste mode on (Claude Code, zsh, bash with
    // readline 7+, etc.), wrap the body in the BPM markers. The TUI then
    // treats the whole body as an atomic paste instead of a stream of
    // keystrokes — which fixes both the "long text gets truncated" case
    // (Ink dropped chars when overwhelmed) and the "sometimes sends,
    // sometimes pastes" case (the 60ms gap was racy). The \r is sent
    // AFTER the close marker so it's an unambiguous Enter keystroke.
    const bracketed = !!(s.term.modes && s.term.modes.bracketedPasteMode);
    if (bracketed) {
      // Strip any literal close-marker from the body so a pasted
      // "\x1b[201~" can't prematurely terminate the paste.
      const safe = text.replace(/\x1b\[201~/g, '');
      window.term.write(activeId, '\x1b[200~' + safe + '\x1b[201~');
      setTimeout(() => {
        if (activeId) window.term.write(activeId, '\r');
      }, 20);
    } else {
      const body = text.replace(/\n/g, '\r');
      window.term.write(activeId, body);
      setTimeout(() => {
        if (activeId) window.term.write(activeId, '\r');
      }, 60);
    }
    if (text.trim().length && s.history[s.history.length - 1] !== text) {
      s.history.push(text);
      if (s.history.length > 200) s.history.shift();
    }
  } else {
    window.term.write(activeId, '\r');
  }
  s.historyIndex = -1;
  s.historyDraft = '';
  s.composing = '';
  inputEl.value = '';
  autoResizeInput();
  inputEl.focus();
}

inputEl.addEventListener('input', autoResizeInput);

inputEl.addEventListener('keydown', (e) => {
  // Cmd+Enter sends. Plain Enter falls through to the textarea so it inserts
  // a newline. Ctrl+Enter also sends as a convenience.
  if (e.key === 'Enter' && (e.metaKey || e.ctrlKey)) {
    e.preventDefault();
    sendInput();
    return;
  }
  if (e.ctrlKey && !e.metaKey && (e.key === 'c' || e.key === 'C')) {
    if (activeId && !window.getSelection().toString()) {
      e.preventDefault();
      window.term.write(activeId, '\x03');
      return;
    }
  }
  if (e.ctrlKey && !e.metaKey && (e.key === 'd' || e.key === 'D')) {
    if (activeId && inputEl.value === '') {
      e.preventDefault();
      window.term.write(activeId, '\x04');
      return;
    }
  }
  if (e.key === 'ArrowUp' && !e.shiftKey && !e.metaKey && !e.altKey) {
    if (!activeId) return;
    const s = sessions.get(activeId);
    if (!s || !s.history.length) return;
    if (cursorOnFirstLine(inputEl)) {
      e.preventDefault();
      if (s.historyIndex === -1) s.historyDraft = inputEl.value;
      s.historyIndex = s.historyIndex === -1
        ? s.history.length - 1
        : Math.max(0, s.historyIndex - 1);
      inputEl.value = s.history[s.historyIndex];
      autoResizeInput();
      requestAnimationFrame(() => {
        const end = inputEl.value.length;
        inputEl.setSelectionRange(end, end);
      });
    }
    return;
  }
  if (e.key === 'ArrowDown' && !e.shiftKey && !e.metaKey && !e.altKey) {
    if (!activeId) return;
    const s = sessions.get(activeId);
    if (!s || s.historyIndex === -1) return;
    if (cursorOnLastLine(inputEl)) {
      e.preventDefault();
      s.historyIndex += 1;
      if (s.historyIndex >= s.history.length) {
        s.historyIndex = -1;
        inputEl.value = s.historyDraft || '';
      } else {
        inputEl.value = s.history[s.historyIndex];
      }
      autoResizeInput();
      requestAnimationFrame(() => {
        const end = inputEl.value.length;
        inputEl.setSelectionRange(end, end);
      });
    }
    return;
  }
});

sendBtn.addEventListener('click', () => {
  sendInput();
});

// ----- Voice recording (local Moonshine) -----

let recordingState = 'idle'; // 'idle' | 'recording' | 'transcribing'
// Tracks the last inserted transcript so the retry button can replace it
// in place when the user re-runs transcription.
let lastTranscript = null; // { text, start, end }

function setRecordingState(next) {
  recordingState = next;
  recordBtn.classList.toggle('recording', next === 'recording');
  recordBtn.classList.toggle('transcribing', next === 'transcribing');
  if (next === 'recording') {
    recordBtn.title = 'Stop recording and transcribe';
  } else if (next === 'transcribing') {
    recordBtn.title = 'Transcribing…';
    recordBtn.disabled = true;
  } else {
    recordBtn.title = 'Record voice (Moonshine)';
    recordBtn.disabled = false;
  }
}

function insertAtCursor(text) {
  if (!text) return null;
  const start = inputEl.selectionStart ?? inputEl.value.length;
  const end = inputEl.selectionEnd ?? inputEl.value.length;
  const before = inputEl.value.slice(0, start);
  const after = inputEl.value.slice(end);
  // Add a space separator if cursor is mid-word and we're inserting in place.
  const sep = before.length && !/\s$/.test(before) ? ' ' : '';
  inputEl.value = before + sep + text + after;
  const insertStart = before.length + sep.length;
  const insertEnd = insertStart + text.length;
  inputEl.setSelectionRange(insertEnd, insertEnd);
  autoResizeInput();
  inputEl.focus();
  return { text, start: insertStart, end: insertEnd };
}

function showRetry(show) {
  retryBtn.hidden = !show;
}

recordBtn.addEventListener('click', async () => {
  if (recordingState === 'idle') {
    try {
      // Starting a new recording invalidates the previous retry target.
      lastTranscript = null;
      showRetry(false);
      await window.term.startRecording();
      setRecordingState('recording');
    } catch (err) {
      console.error('startRecording failed', err);
      alert('Could not start recording: ' + (err && err.message ? err.message : err));
    }
    return;
  }
  if (recordingState === 'recording') {
    setRecordingState('transcribing');
    try {
      const text = await window.term.stopRecordingAndTranscribe();
      if (text) {
        lastTranscript = insertAtCursor(text);
        showRetry(true);
      }
    } catch (err) {
      console.error('transcription failed', err);
      alert('Transcription failed: ' + (err && err.message ? err.message : err));
    } finally {
      setRecordingState('idle');
    }
  }
});

retryBtn.addEventListener('click', async () => {
  if (!lastTranscript) {
    showRetry(false);
    return;
  }
  retryBtn.disabled = true;
  retryBtn.classList.add('transcribing');
  const originalTitle = retryBtn.title;
  retryBtn.title = 'Retrying transcription…';
  try {
    // Re-run transcription on the same clip. Moonshine ignores the argument
    // (it's deterministic and has no temperature knob); kept for API parity.
    const newText = await window.term.retryLastTranscription(0.4);
    if (!newText) return;

    const { text: oldText, start, end } = lastTranscript;
    const current = inputEl.value;
    // If the original transcript is still sitting at the same position
    // untouched, replace it in place. Otherwise just drop the new text at
    // the cursor — user has edited and a silent replacement would be worse.
    if (current.slice(start, end) === oldText) {
      inputEl.value = current.slice(0, start) + newText + current.slice(end);
      const newEnd = start + newText.length;
      inputEl.setSelectionRange(newEnd, newEnd);
      lastTranscript = { text: newText, start, end: newEnd };
      autoResizeInput();
      inputEl.focus();
    } else {
      lastTranscript = insertAtCursor(newText);
    }
  } catch (err) {
    console.error('retry failed', err);
    alert('Retry failed: ' + (err && err.message ? err.message : err));
  } finally {
    retryBtn.disabled = false;
    retryBtn.classList.remove('transcribing');
    retryBtn.title = originalTitle;
  }
});


terminalHost.addEventListener('mousedown', (e) => {
  setTimeout(() => {
    const s = activeId ? sessions.get(activeId) : null;
    if (s) s.term.focus();
  }, 0);
});

function findDragTarget(el) {
  while (el && el !== document.documentElement) {
    if (el.classList) {
      if (el.classList.contains('no-drag')) return null;
      if (el.classList.contains('drag-region')) return el;
    }
    el = el.parentElement;
  }
  return null;
}

document.addEventListener('mousedown', (e) => {
  if (e.button !== 0) return;
  if (e.target && (e.target.tagName === 'BUTTON' || e.target.tagName === 'SELECT' || e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
  if (!findDragTarget(e.target)) return;
  if (e.detail >= 2) return;
  const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.term;
  if (handler) {
    handler.postMessage({ action: 'send', method: 'startWindowDrag', args: [] });
  }
}, true);

document.addEventListener('dblclick', (e) => {
  if (e.button !== 0) return;
  if (e.target && (e.target.tagName === 'BUTTON' || e.target.tagName === 'SELECT' || e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
  if (!findDragTarget(e.target)) return;
  const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.term;
  if (handler) {
    handler.postMessage({ action: 'send', method: 'titleBarDoubleClick', args: [] });
  }
});

let inputResizeState = null;

resizeHandle.addEventListener('pointerdown', (e) => {
  if (e.button !== 0) return;
  e.preventDefault();
  e.stopPropagation();
  resizeHandle.setPointerCapture(e.pointerId);
  resizeHandle.classList.add('dragging');
  inputResizeState = {
    startY: e.clientY,
    startHeight: inputEl.offsetHeight,
  };
  document.body.style.cursor = 'ns-resize';
});

resizeHandle.addEventListener('pointermove', (e) => {
  if (!inputResizeState) return;
  const delta = inputResizeState.startY - e.clientY;
  const maxH = Math.max(120, Math.floor(window.innerHeight * 0.7));
  const newHeight = Math.max(36, Math.min(maxH, inputResizeState.startHeight + delta));
  userInputHeight = newHeight;
  inputEl.style.height = newHeight + 'px';
  inputEl.style.maxHeight = newHeight + 'px';
  const s = activeId ? sessions.get(activeId) : null;
  if (s) {
    try { s.fitAddon.fit(); } catch {}
  }
});

function endInputResize(e) {
  if (!inputResizeState) return;
  inputResizeState = null;
  resizeHandle.classList.remove('dragging');
  document.body.style.cursor = '';
  if (e && e.pointerId !== undefined) {
    try { resizeHandle.releasePointerCapture(e.pointerId); } catch {}
  }
  const s = activeId ? sessions.get(activeId) : null;
  if (s) ensureFit(s);
}

resizeHandle.addEventListener('pointerup', endInputResize);
resizeHandle.addEventListener('pointercancel', endInputResize);

resizeHandle.addEventListener('dblclick', () => {
  userInputHeight = null;
  inputEl.style.maxHeight = '';
  inputEl.style.height = '';
  autoResizeInput();
  const s = activeId ? sessions.get(activeId) : null;
  if (s) ensureFit(s);
});

function selectionFromTerminal() {
  if (!activeId) return '';
  const s = sessions.get(activeId);
  if (!s) return '';
  const sel = s.term.getSelection();
  if (sel) return sel;
  const docSel = window.getSelection().toString();
  return docSel || '';
}

function flattenForCopy(text) {
  return text.replace(/\r?\n/g, ' ').replace(/[ \t]+/g, ' ').trim();
}

function fallbackCopy(text) {
  const ta = document.createElement('textarea');
  ta.value = text;
  ta.style.position = 'fixed';
  ta.style.left = '-9999px';
  ta.style.top = '-9999px';
  document.body.appendChild(ta);
  ta.focus();
  ta.select();
  try { document.execCommand('copy'); } catch {}
  document.body.removeChild(ta);
}

// Only bail out for our own input fields (command-input textarea, session rename input,
// directory dropdown). xterm.js focuses its own .xterm-helper-textarea when the terminal
// is active — that should NOT block the flatten-copy behavior.
function isOurInputFocused() {
  const ae = document.activeElement;
  if (!ae) return false;
  if (ae.id === 'command-input') return true;
  if (ae.classList && ae.classList.contains('session-rename-input')) return true;
  if (ae.tagName === 'SELECT') return true;
  return false;
}

document.addEventListener('copy', (e) => {
  if (isOurInputFocused()) return;
  const text = selectionFromTerminal();
  if (!text) return;
  e.preventDefault();
  e.clipboardData.setData('text/plain', flattenForCopy(text));
});

document.addEventListener('keydown', (e) => {
  if (e.metaKey && e.shiftKey && (e.key === 'c' || e.key === 'C')) {
    if (isOurInputFocused()) return;
    const text = selectionFromTerminal();
    if (!text) return;
    e.preventDefault();
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).catch(() => fallbackCopy(text));
    } else {
      fallbackCopy(text);
    }
  }
}, true);

renderDirOptions();
autoResizeInput();
createSession();
