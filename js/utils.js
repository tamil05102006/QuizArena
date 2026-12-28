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
   * Smart Bulk Paste MCQ Parser
   * Parses numbered questions with A)-D) or A.-D. options and Answer:/Ans: line.
   */
  function parseBulkQuestions(rawText) {
    const blocks = String(rawText || '')
      .replace(/\r\n/g, '\n')
      .trim()
      .split(/\n\s*\n+/);
    const parsed = [];
    const letters = ['A', 'B', 'C', 'D'];

    blocks.forEach((block, idx) => {
      const lines = block.split('\n').map((l) => l.trim()).filter(Boolean);
      if (lines.length < 3) return;
      const questionText = lines[0].replace(/^(?:Q?\d+[\.\):\-]\s*)/i, '').trim();
      const options = [];
      let answerIndex = 0;
      let marks = 2;

      for (let i = 1; i < lines.length; i++) {
        const line = lines[i];
        const optMatch = line.match(/^([A-Da-d])[\)\.\:]\s*(.+)$/);
        const ansMatch = line.match(/^(?:Answer|Ans|Correct)\s*[:\-]\s*([A-Da-d])/i);
        const marksMatch = line.match(/^Marks?\s*[:\-]\s*(\d+)/i);
        if (optMatch) {
          const letterIdx = letters.indexOf(optMatch[1].toUpperCase());
          if (letterIdx >= 0) options[letterIdx] = optMatch[2].trim();
        } else if (ansMatch) {
          answerIndex = Math.max(0, letters.indexOf(ansMatch[1].toUpperCase()));
        } else if (marksMatch) {
          marks = Math.max(1, parseInt(marksMatch[1], 10) || 2);
        }
      }

      if (questionText && options.filter(Boolean).length >= 2) {
        parsed.push({
          id: 'q-bulk-' + Date.now() + '-' + idx,
          text: questionText,
          options: [0, 1, 2, 3].map((i) => options[i] || `Option ${letters[i]}`),
          answerIndex: Math.min(answerIndex, 3),
          marks,
        });
      }
    });

    return parsed;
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
