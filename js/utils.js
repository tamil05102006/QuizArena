/**
 * QuizArena Shared UI Utilities
 * Theme toggling, toasts, modals, CSV export, QR SVG generator,
 * safe HTML escaping, and Smart Bulk Paste MCQ parser.
 */
(function () {
  function escapeHtml(value) {
    return String(value ?? '')
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function formatDuration(seconds) {
    const s = Math.max(0, Math.round(seconds || 0));
    const m = Math.floor(s / 60);
    const rem = s % 60;
    return `${m}m ${String(rem).padStart(2, '0')}s`;
  }

  function formatTimer(seconds) {
    const s = Math.max(0, Math.floor(seconds || 0));
    const m = Math.floor(s / 60);
    const rem = s % 60;
    return `${String(m).padStart(2, '0')}:${String(rem).padStart(2, '0')}`;
  }

  function formatDate(isoOrDate) {
    const d = isoOrDate ? new Date(isoOrDate) : new Date();
    if (Number.isNaN(d.getTime())) return String(isoOrDate);
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
  }

  function applyTheme(theme) {
    const root = document.documentElement;
    if (theme === 'light') {
      root.classList.remove('dark');
    } else {
      root.classList.add('dark');
    }
    try {
      const state = window.QuizArenaStore.getState();
      if (state.theme !== theme) {
        window.QuizArenaStore.update((s) => { s.theme = theme; });
      }
    } catch {}
  }

  function initThemeToggle() {
    try {
      const state = window.QuizArenaStore.getState();
      applyTheme(state.theme === 'light' ? 'light' : 'dark');
    } catch {
      document.documentElement.classList.add('dark');
    }

    document.querySelectorAll('#theme-toggle, [data-theme-toggle]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const isDark = document.documentElement.classList.contains('dark');
        const next = isDark ? 'light' : 'dark';
        applyTheme(next);
        toast(`Switched to ${next === 'dark' ? 'Dark' : 'Light'} Mode`, 'info');
      });
    });
  }

  function ensureToastContainer() {
    let el = document.getElementById('qa-toast-container');
    if (!el) {
      el = document.createElement('div');
      el.id = 'qa-toast-container';
      el.className = 'fixed bottom-5 right-5 z-50 flex flex-col gap-2 max-w-sm w-full pointer-events-none no-print px-4 sm:px-0';
      document.body.appendChild(el);
    }
    return el;
  }

  function toast(message, type = 'success') {
    const container = ensureToastContainer();
    const styles = {
      success: 'border-success/50 bg-light-surface-container-lowest dark:bg-dark-surface-container-high text-light-on-surface dark:text-dark-on-surface',
      warning: 'border-warning/50 bg-light-surface-container-lowest dark:bg-dark-surface-container-high text-light-on-surface dark:text-dark-on-surface',
      error: 'border-danger/50 bg-light-surface-container-lowest dark:bg-dark-surface-container-high text-light-on-surface dark:text-dark-on-surface',
      info: 'border-accent/50 bg-light-surface-container-lowest dark:bg-dark-surface-container-high text-light-on-surface dark:text-dark-on-surface',
    };
    const icons = {
      success: 'check_circle',
      warning: 'warning',
      error: 'error',
      info: 'info',
    };
    const iconColor = {
      success: 'text-success',
      warning: 'text-warning',
      error: 'text-danger',
      info: 'text-accent',
    };

    const el = document.createElement('div');
    el.className = `qa-toast pointer-events-auto flex items-center gap-2.5 px-4 py-3 rounded-md border shadow-lg text-sm font-medium ${styles[type] || styles.info}`;
    el.innerHTML = `<span class="material-symbols-outlined text-title-md shrink-0 ${iconColor[type] || 'text-accent'}" aria-hidden="true">${icons[type] || 'info'}</span><span class="flex-1">${escapeHtml(message)}</span>`;
    container.appendChild(el);

    setTimeout(() => {
      el.style.opacity = '0';
      el.style.transform = 'translateY(8px)';
      el.style.transition = 'opacity 180ms ease, transform 180ms ease';
      setTimeout(() => el.remove(), 200);
    }, 3200);
  }

  function downloadCsv(filename, headers, rows) {
    const csvEscape = (v) => {
      const s = String(v ?? '');
      if (/[",\n\r]/.test(s)) return `"${s.replace(/"/g, '""')}"`;
      return s;
    };
    const lines = [headers.map(csvEscape).join(',')];
    rows.forEach((r) => lines.push(r.map(csvEscape).join(',')));
    const blob = new Blob(['\uFEFF' + lines.join('\r\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    URL.revokeObjectURL(url);
    toast(`Exported ${filename}`, 'success');
  }

  function showModal(title, bodyHtml, actions = []) {
    const existing = document.getElementById('qa-modal-root');
    if (existing) existing.remove();

    const root = document.createElement('div');
    root.id = 'qa-modal-root';
    root.className = 'fixed inset-0 z-50 flex items-center justify-center p-4 bg-black/60 no-print';
    root.innerHTML = `
      <div class="qa-modal-panel w-full max-w-lg rounded-xl bg-light-surface-container-lowest dark:bg-dark-surface-container border border-light-outline-variant dark:border-dark-outline-variant shadow-2xl overflow-hidden">
        <div class="px-6 py-4 border-b border-light-outline-variant dark:border-dark-outline-variant flex items-center justify-between gap-4">
          <h3 class="font-headline text-title-lg text-light-on-surface dark:text-dark-on-surface">${escapeHtml(title)}</h3>
          <button type="button" data-modal-close class="w-8 h-8 rounded-md flex items-center justify-center hover:bg-light-surface-container dark:hover:bg-dark-surface-container-high text-light-on-surface-variant dark:text-dark-on-surface-variant" aria-label="Close modal">
            <span class="material-symbols-outlined text-title-md">close</span>
          </button>
        </div>
        <div class="p-6 text-body-md text-light-on-surface dark:text-dark-on-surface max-h-[70vh] overflow-y-auto">${bodyHtml}</div>
        <div id="qa-modal-actions" class="px-6 py-4 border-t border-light-outline-variant dark:border-dark-outline-variant bg-light-surface-container-low dark:bg-dark-surface-container-lowest flex flex-wrap justify-end gap-2"></div>
      </div>
    `;

    document.body.appendChild(root);

    const close = () => root.remove();
    root.querySelector('[data-modal-close]').addEventListener('click', close);
    root.addEventListener('click', (e) => { if (e.target === root) close(); });

    const actionsEl = root.querySelector('#qa-modal-actions');
    if (!actions.length) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'px-4 py-2 rounded-md bg-light-primary dark:bg-dark-primary text-light-on-primary dark:text-dark-on-primary font-label text-label-md';
      btn.textContent = 'Close';
      btn.addEventListener('click', close);
      actionsEl.appendChild(btn);
    } else {
      actions.forEach((act) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = act.variant === 'primary'
          ? 'px-4 py-2 rounded-md bg-light-primary dark:bg-dark-primary text-light-on-primary dark:text-dark-on-primary font-label text-label-md hover:opacity-90'
          : act.variant === 'danger'
          ? 'px-4 py-2 rounded-md bg-danger text-white font-label text-label-md hover:opacity-90'
          : 'px-4 py-2 rounded-md bg-light-surface-container-high dark:bg-dark-surface-container-high border border-light-outline-variant dark:border-dark-outline-variant font-label text-label-md';
        btn.textContent = act.label;
        btn.addEventListener('click', () => {
          const shouldClose = act.onClick ? act.onClick(root, close) : true;
          if (shouldClose !== false) close();
        });
        actionsEl.appendChild(btn);
      });
    }

    return { root, close };
  }

  /**
   * Deterministic visual QR-style SVG badge derived from certificate ID
   * (crisp vector graphics suitable for both dark/light themes & print PDF).
   */
  function generateQrSvg(text, size = 76) {
    const cells = 15;
    let hash = 2166136261;
    for (let i = 0; i < text.length; i++) {
      hash ^= text.charCodeAt(i);
      hash = Math.imul(hash, 16777619);
    }
    const isFinder = (r, c) =>
      (r < 5 && c < 5) || (r < 5 && c >= cells - 5) || (r >= cells - 5 && c < 5);
    const finderOn = (r, c) => {
      const lr = r < 5 ? r : r - (cells - 5);
      const lc = c < 5 ? c : c - (cells - 5);
      const rr = r >= cells - 5 ? lr : r;
      const cc = c >= cells - 5 ? lc : c;
      if (rr === 0 || rr === 4 || cc === 0 || cc === 4) return true;
      if (rr === 2 && cc === 2) return true;
      return false;
    };

    const rects = [];
    for (let r = 0; r < cells; r++) {
      for (let c = 0; c < cells; c++) {
        let filled = false;
        if (isFinder(r, c)) {
          filled = finderOn(r, c);
        } else {
          hash ^= (r * 31 + c * 17 + 7);
          hash = Math.imul(hash, 16777619);
          filled = (Math.abs(hash) % 10) > 4;
        }
        if (filled) {
          rects.push(`<rect x="${c}" y="${r}" width="1" height="1" rx="0.12" fill="currentColor"/>`);
        }
      }
    }
    return `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="-1 -1 ${cells + 2} ${cells + 2}" class="rounded-sm bg-white text-[#1D1A22] p-1 border border-light-outline-variant" role="img" aria-label="QR Code for ${escapeHtml(text)}">${rects.join('')}</svg>`;
  }

  /**
   * Smart Bulk Paste MCQ Parser (Strict & Multi-Format)
   * - Supports blank-line-separated AND consecutively numbered questions (even with no blank line)
   * - Supports A), A., A:, A-, (A), [A], inline multi-option lines, and up to 6 options (A–F)
   * - Never invents fake placeholder options or silently defaults answerIndex to 0 (Option A)
   * - Matches explicit answer keys (Answer:/Ans:/Correct Answer:/Key:/inline * or (correct))
   *   and matches answer text exactly against parsed options without letter-prefix bugs
   * - Supports a separate trailing "Answer Key:" section (e.g. "1. B  2. D" or line-by-line)
   */
  function parseBulkQuestionsWithReport(rawText) {
    const LETTERS = ['A', 'B', 'C', 'D', 'E', 'F'];
    const normalizeText = (s) => String(s || '').replace(/\s+/g, ' ').trim();
    const stripInlineCorrectMarker = (text) => {
      let isCorrect = false;
      let cleaned = String(text || '').trim();
      // Leading * or checkmark
      if (/^[\*✓✔✅]\s*/.test(cleaned)) {
        isCorrect = true;
        cleaned = cleaned.replace(/^[\*✓✔✅]\s*/, '').trim();
      }
      // Trailing *, (correct), [correct], (ans), ✓, ✔, ✅
      if (/(?:\s*[\*✓✔✅]|\s*[\(\[]\s*(?:correct(?:\s+answer)?|ans|right)\s*[\)\]])\s*$/i.test(cleaned)) {
        isCorrect = true;
        cleaned = cleaned.replace(/(?:\s*[\*✓✔✅]|\s*[\(\[]\s*(?:correct(?:\s+answer)?|ans|right)\s*[\)\]])\s*$/i, '').trim();
      }
      return { text: cleaned, isCorrect };
    };

    const fullText = String(rawText || '').replace(/\r\n?/g, '\n').replace(/\u00A0/g, ' ').trim();
    if (!fullText) return { valid: [], invalid: [], all: [] };

    // 1. Extract optional trailing "Answer Key:" section if present
    const answerKeyMap = {};
    let bodyText = fullText;
    const keySectionMatch = fullText.match(/(?:^|\n)\s*(?:answer\s*key|answers?\s*list|answers)\s*[:\-]?\s*\n([\s\S]+)$/i);
    if (keySectionMatch) {
      const keyBody = keySectionMatch[1].trim();
      // Only treat as trailing key section if it does NOT look like full questions with options
      const looksLikeKey = !/(?:^|\n)\s*[\(\[]?[A-Fa-f][\)\]\.\:\-]\s+.{3,}/.test(keyBody) ||
        /^\s*(?:Q?\d+\s*[\.\)\:\-]\s*[A-Fa-f](?:\s*[,;\|\s]|$))+/i.test(keyBody);
      if (looksLikeKey) {
        bodyText = fullText.slice(0, keySectionMatch.index).trim();
        const pairs = keyBody.matchAll(/(?:^|[,;\|\s])Q?(\d+)\s*[\.\)\:\-=]\s*[\(\[]?\s*(?:option\s+|opt\s+)?([A-Fa-f])\s*[\)\]\.]?(?=$|[,;\|\s])/gim);
        for (const m of pairs) {
          answerKeyMap[parseInt(m[1], 10)] = m[2].toUpperCase();
        }
      }
    }

    // 2. Helper to split a single line if it packs multiple options (e.g. "A) One  B) Two  C) Three  D) Four")
    function splitInlineOptions(line) {
      // Only split lines that actually start with option A (never split question prose that mentions A)/B))
      if (!/^\*?\s*[\(\[]?A[\)\]\.\:]\s+/i.test(line)) return [line];
      const hits = [...line.matchAll(/(?:^|\s{2,}|\t|\s+(?=\*?[\(\[]?[A-Fa-f][\)\]\.\:]\s))(?:\*?\s*[\(\[]?([A-Fa-f])[\)\]\.\:]\s+)/g)];
      // Check sequential A, B... starting from first hit
      if (hits.length >= 2) {
        const firstLetter = hits[0][1].toUpperCase();
        const secondLetter = hits[1][1].toUpperCase();
        if (LETTERS.indexOf(firstLetter) === 0 && LETTERS.indexOf(secondLetter) === 1) {
          const out = [];
          for (let h = 0; h < hits.length; h++) {
            const start = hits[h].index;
            const end = h + 1 < hits.length ? hits[h + 1].index : line.length;
            const seg = line.slice(start, end).trim();
            if (seg) out.push(seg);
          }
          return out;
        }
      }
      return [line];
    }

    // 3. Split bodyText into question blocks (supports blank lines OR consecutive numbered questions)
    const rawLines = bodyText.split('\n');
    const blocks = [];
    let cur = [];
    let curHasOption = false;
    let curHasAnswer = false;
    const isQuestionStart = (ln) => /^(?:Q\.?\s*)?\d+\s*[\.\)\:\-]\s+\S/i.test(ln);
    const isOptionLine = (ln) => /^\*?\s*[\(\[]?[A-Fa-f][\)\]\.\:\-]\s+\S/.test(ln);
    const isAnswerLine = (ln) => /^(?:correct\s+answer|correct\s+option|right\s+answer|answer\s+key|answer|ans|correct|key|sol|solution)\s*(?:[:\-=\.]|\bis\b)\s*.+/i.test(ln);

    for (const rawLine of rawLines) {
      const line = rawLine.trim();
      if (!line) {
        if (cur.length) {
          blocks.push(cur);
          cur = [];
          curHasOption = false;
          curHasAnswer = false;
        }
        continue;
      }
      // Start a new block even without blank line when a numbered question follows options or an answer
      if (cur.length && isQuestionStart(line) && (curHasOption || curHasAnswer)) {
        blocks.push(cur);
        cur = [];
        curHasOption = false;
        curHasAnswer = false;
      }
      cur.push(line);
      if (isOptionLine(line)) curHasOption = true;
      if (isAnswerLine(line)) curHasAnswer = true;
    }
    if (cur.length) blocks.push(cur);

    // 4. Resolve explicit answer text/letter strictly (returns -1 if unmatched or ambiguous!)
    function resolveAnswerIndex(rawAns, optionsList) {
      if (!rawAns) return { index: -1, raw: '' };
      const cleaned = rawAns.trim().replace(/^[\(\[]\s*/, '').replace(/\s*[\)\]]$/, '').trim();
      if (!cleaned) return { index: -1, raw: rawAns };

      // Case A: Exact letter reference only: "B", "b)", "Option B", "Choice C", "Opt D"
      const letterOnly = cleaned.match(/^(?:option|opt|choice)?\s*[\(\[]?([A-Fa-f])[\)\]\.]?$/i);
      if (letterOnly) {
        const idx = LETTERS.indexOf(letterOnly[1].toUpperCase());
        return { index: idx, raw: letterOnly[1].toUpperCase(), mode: 'letter' };
      }

      // Case B: Letter followed by option text, e.g. "B) Stack" or "B. Stack"
      const letterWithText = cleaned.match(/^[\(\[]?([A-Fa-f])[\)\]\.\:\-]\s+(.+)$/);
      if (letterWithText) {
        const idx = LETTERS.indexOf(letterWithText[1].toUpperCase());
        const optTxt = normalizeText(letterWithText[2]).toLowerCase();
        if (idx >= 0 && optionsList[idx] && normalizeText(optionsList[idx]).toLowerCase() === optTxt) {
          return { index: idx, raw: letterWithText[1].toUpperCase(), mode: 'letter+text' };
        }
        // Fallback: check exact text match among all options before trusting letter
        const textMatch = optionsList.findIndex((o) => o && normalizeText(o).toLowerCase() === optTxt);
        if (textMatch >= 0) return { index: textMatch, raw: cleaned, mode: 'text' };
        return { index: idx, raw: letterWithText[1].toUpperCase(), mode: 'letter' };
      }

      // Case C: Exact text match against parsed options (prevents "Binary" -> "B", "Apple" -> "A" bugs!)
      const normAns = normalizeText(cleaned).toLowerCase();
      const exactIdx = optionsList.findIndex((o) => o && normalizeText(o).toLowerCase() === normAns);
      if (exactIdx >= 0) {
        return { index: exactIdx, raw: cleaned, mode: 'text' };
      }

      // Case D: Explicit numeric option index like "Option 2" or "Choice 3"
      const numOpt = cleaned.match(/^(?:option|opt|choice)\s+(\d+)$/i);
      if (numOpt) {
        const idx = parseInt(numOpt[1], 10) - 1;
        return { index: idx >= 0 && idx < optionsList.length ? idx : -1, raw: cleaned, mode: 'number' };
      }

      return { index: -1, raw: cleaned, mode: 'unmatched' };
    }

    const valid = [];
    const invalid = [];
    const all = [];
    const stamp = Date.now();

    blocks.forEach((blockLines, bIdx) => {
      // Expand inline multi-option lines
      const expanded = [];
      for (const ln of blockLines) {
        expanded.push(...splitInlineOptions(ln));
      }

      // Question number extraction (for matching trailing Answer Key section)
      const qNumMatch = expanded[0].match(/^(?:Q\.?\s*)?(\d+)\s*[\.\)\:\-]\s*/i);
      const qNumber = qNumMatch ? parseInt(qNumMatch[1], 10) : (bIdx + 1);

      const questionParts = [];
      const options = [];
      const inlineCorrectIndices = [];
      let rawAnswerStr = '';
      let marks = 2;
      let readingOptions = false;
      let lastOptIdx = -1;

      for (let i = 0; i < expanded.length; i++) {
        let line = expanded[i].trim();
        if (!line) continue;

        // Marks extraction
        const marksLineMatch = line.match(/^(?:marks?|points?|pts?)\s*[:\-=]\s*(\d+)/i);
        if (marksLineMatch) {
          marks = Math.max(1, parseInt(marksLineMatch[1], 10) || 2);
          continue;
        }
        const inlineMarksMatch = line.match(/[\(\[]\s*(\d+)\s*(?:marks?|pts?|points?)\s*[\)\]]\s*$/i);
        if (inlineMarksMatch && i === 0) {
          marks = Math.max(1, parseInt(inlineMarksMatch[1], 10) || 2);
          line = line.replace(inlineMarksMatch[0], '').trim();
        }

        // Answer key line
        const ansLineMatch = line.match(/^(?:correct\s+answer|correct\s+option|right\s+answer|answer\s+key|answer|ans|correct|key|sol|solution)\s*(?:[:\-=\.]|\bis\b)\s*(.+)$/i);
        if (ansLineMatch && readingOptions) {
          rawAnswerStr = ansLineMatch[1].trim();
          continue;
        }

        // Option line (supports A), A., A:, A-, (A), [A], optional leading *)
        const optMatch = line.match(/^([\*✓✔✅]\s*)?[\(\[]?([A-Fa-f])[\)\]\.\:\-]\s*(.+)$/);
        if (optMatch && (i > 0 || questionParts.length > 0)) {
          const leadStar = Boolean(optMatch[1]);
          const letter = optMatch[2].toUpperCase();
          const optIdx = LETTERS.indexOf(letter);
          if (optIdx >= 0) {
            const cleanedOpt = stripInlineCorrectMarker(optMatch[3]);
            // Guard: make sure first line with "A. ..." isn't skipped if it's actually an option after question text
            if (options[optIdx] !== undefined && questionParts.length === 0) {
              questionParts.push(line);
              continue;
            }
            options[optIdx] = cleanedOpt.text;
            lastOptIdx = optIdx;
            readingOptions = true;
            if (leadStar || cleanedOpt.isCorrect) {
              if (!inlineCorrectIndices.includes(optIdx)) inlineCorrectIndices.push(optIdx);
            }
            continue;
          }
        }

        // Before options start -> part of question text
        if (!readingOptions) {
          const strippedQ = i === 0
            ? line.replace(/^(?:Q\.?\s*)?\d+\s*[\.\)\:\-]\s*/i, '').trim()
            : line;
          if (strippedQ) questionParts.push(strippedQ);
        } else if (lastOptIdx >= 0 && !ansLineMatch) {
          // Multi-line continuation of previous option (only if not another answer line)
          const contCleaned = stripInlineCorrectMarker(line);
          options[lastOptIdx] = `${options[lastOptIdx]} ${contCleaned.text}`.trim();
          if (contCleaned.isCorrect && !inlineCorrectIndices.includes(lastOptIdx)) {
            inlineCorrectIndices.push(lastOptIdx);
          }
        }
      }

      const questionText = questionParts.join(' ').trim();
      // Preserve option order cleanly without inserting fake placeholder text
      const denseOptions = [];
      let maxIdx = -1;
      for (let k = 0; k < options.length; k++) {
        if (options[k] !== undefined && String(options[k]).trim() !== '') maxIdx = k;
      }
      for (let k = 0; k <= maxIdx; k++) {
        denseOptions.push(options[k] !== undefined ? String(options[k]).trim() : '');
      }

      // Resolve correct answer strictly (NO auto-defaulting to Option A!)
      let answerIndex = -1;
      let answerSource = '';
      const errors = [];

      if (rawAnswerStr) {
        const resolved = resolveAnswerIndex(rawAnswerStr, denseOptions);
        answerIndex = resolved.index;
        answerSource = resolved.raw || rawAnswerStr;
      } else if (inlineCorrectIndices.length === 1) {
        answerIndex = inlineCorrectIndices[0];
        answerSource = LETTERS[answerIndex] + ' (marked)';
      } else if (inlineCorrectIndices.length > 1) {
        errors.push(`Multiple options marked as correct (${inlineCorrectIndices.map((i) => LETTERS[i]).join(', ')}). Specify exactly one.`);
      } else if (answerKeyMap[qNumber]) {
        const keyLetter = answerKeyMap[qNumber];
        answerIndex = LETTERS.indexOf(keyLetter);
        answerSource = keyLetter + ' (answer key)';
      }

      // Strict validation checks
      if (!questionText) {
        errors.push('Missing question text.');
      }
      const nonEmptyCount = denseOptions.filter(Boolean).length;
      if (nonEmptyCount < 2) {
        errors.push(`At least 2 options are required (detected ${nonEmptyCount}).`);
      }
      const missingOptLabels = denseOptions
        .map((v, i) => (!v ? LETTERS[i] : null))
        .filter(Boolean);
      if (missingOptLabels.length) {
        errors.push(`Missing option text for: ${missingOptLabels.join(', ')}.`);
      }
      if (inlineCorrectIndices.length <= 1) {
        if (answerIndex < 0) {
          errors.push(
            rawAnswerStr
              ? `Answer "${rawAnswerStr}" did not match any parsed option.`
              : 'Missing correct answer key (add e.g. "Answer: B" or mark with *).'
          );
        } else if (answerIndex >= denseOptions.length || !denseOptions[answerIndex]) {
          errors.push(
            `Answer "${answerSource}" does not match parsed options (${LETTERS.slice(0, denseOptions.length).join('–')}).`
          );
        }
      }

      const item = {
        id: 'q-bulk-' + stamp + '-' + bIdx,
        number: qNumber,
        text: questionText,
        options: denseOptions,
        answerIndex,
        marks,
        answerSource,
        isValid: errors.length === 0,
        errors,
      };
      all.push(item);
      if (item.isValid) valid.push(item);
      else invalid.push(item);
    });

    return { valid, invalid, all };
  }

  function parseBulkQuestions(rawText) {
    return parseBulkQuestionsWithReport(rawText).valid;
  }

  function registerPwa() {
    if ('serviceWorker' in navigator && location.protocol.startsWith('http')) {
      navigator.serviceWorker.register('./sw.js').catch(() => {});
    }
  }

  async function hashPassword(password, salt) {
    const useSalt = salt || Math.random().toString(36).slice(2) + Date.now().toString(36);
    const enc = new TextEncoder().encode(`${useSalt}:${password}`);
    if (window.crypto && window.crypto.subtle) {
      const buf = await window.crypto.subtle.digest('SHA-256', enc);
      const hex = Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, '0')).join('');
      return `${useSalt}$${hex}`;
    }
    return `${useSalt}$${btoa(String(password))}`;
  }

  async function verifyPassword(password, storedHash) {
    if (!storedHash || !storedHash.includes('$')) return false;
    const salt = storedHash.split('$')[0];
    const check = await hashPassword(password, salt);
    return check === storedHash;
  }

  function applyWebsiteBranding(branding) {
    try {
      const b = branding || (window.QuizArenaStore && window.QuizArenaStore.getState().branding) || {};
      const logoUrl = (b.siteLogoUrl || '').trim();
      const siteName = (b.siteName || 'QuizArena').trim() || 'QuizArena';

      document.querySelectorAll('a[href="./index.html"] > div:first-child, [data-brand-logo]').forEach((box) => {
        if (!box.dataset.defaultIconHtml) {
          box.dataset.defaultIconHtml = box.innerHTML;
        }
        if (logoUrl) {
          box.innerHTML = `<img src="${escapeHtml(logoUrl)}" alt="${escapeHtml(siteName)}" class="w-full h-full object-cover rounded-md">`;
          box.classList.add('overflow-hidden');
        } else {
          box.innerHTML = box.dataset.defaultIconHtml;
          box.classList.remove('overflow-hidden');
        }
      });

      document.querySelectorAll('a[href="./index.html"] span.font-headline, [data-brand-name]').forEach((el) => {
        if (el.textContent.trim() === 'QuizArena' || el.dataset.brandApplied === '1') {
          el.textContent = siteName;
          el.dataset.brandApplied = '1';
        }
      });

      if (logoUrl) {
        let link = document.querySelector('link[rel="icon"]');
        if (!link) {
          link = document.createElement('link');
          link.rel = 'icon';
          document.head.appendChild(link);
        }
        link.href = logoUrl;
      }
    } catch {}
  }

  function compressImageToDataUrl(file, maxDim = 256, mime = 'image/png') {
    return new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onerror = () => reject(new Error('Could not read file.'));
      reader.onload = () => {
        const img = new Image();
        img.onerror = () => reject(new Error('Invalid image file.'));
        img.onload = () => {
          const scale = Math.min(1, maxDim / Math.max(img.width, img.height));
          const w = Math.max(1, Math.round(img.width * scale));
          const h = Math.max(1, Math.round(img.height * scale));
          const canvas = document.createElement('canvas');
          canvas.width = w;
          canvas.height = h;
          const ctx = canvas.getContext('2d');
          ctx.drawImage(img, 0, 0, w, h);
          try {
            resolve(canvas.toDataURL(mime, 0.88));
          } catch {
            resolve(reader.result);
          }
        };
        img.src = reader.result;
      };
      reader.readAsDataURL(file);
    });
  }

  function isAdminRestricted(admin) {
    if (!admin) return true;
    if (admin.isRestricted === true) return true;
    if (admin.status === 'Expired' || admin.status === 'Suspended' || admin.status === 'Blocked') return true;
    if (Number(admin.daysLeft) <= 0) return true;
    return false;
  }

  window.QuizArenaUI = {
    escapeHtml,
    formatDuration,
    formatTimer,
    formatDate,
    applyTheme,
    initThemeToggle,
    applyWebsiteBranding,
    compressImageToDataUrl,
    isAdminRestricted,
    toast,
    downloadCsv,
    showModal,
    generateQrSvg,
    parseBulkQuestions,
    parseBulkQuestionsWithReport,
    registerPwa,
    hashPassword,
    verifyPassword,
  };

  document.addEventListener('DOMContentLoaded', () => {
    initThemeToggle();
    applyWebsiteBranding();
    registerPwa();
  });
})();
