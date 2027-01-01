/**
 * QuizArena — Futuristic 3D Esports FX Engine
 * Lightweight, zero-build, WebGL-safe, mobile-optimized, reduced-motion aware.
 * Preserves 100% of existing auth, Supabase sync, quiz, leaderboard, and cert logic.
 */
(function () {
  const MUTE_KEY = 'qa_fx_muted';
  const PROG_KEY = 'qa_player_progression_v1';
  const REDUCED = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const IS_LOW_PERF = (navigator.hardwareConcurrency && navigator.hardwareConcurrency <= 4) || window.innerWidth < 768;

  // ---------------- Web Audio Synth SFX (Optional, Mute Toggle) ----------------
  let _audioCtx = null;
  function isMuted() {
    try { return localStorage.getItem(MUTE_KEY) === '1'; } catch { return true; }
  }
  function setMuted(val) {
    try { localStorage.setItem(MUTE_KEY, val ? '1' : '0'); } catch {}
    document.querySelectorAll('[data-qa-mute-btn]').forEach((b) => {
      b.innerHTML = `<span class="material-symbols-outlined text-title-md" aria-hidden="true">${val ? 'volume_off' : 'volume_up'}</span>`;
      b.setAttribute('aria-label', val ? 'Unmute sound effects' : 'Mute sound effects');
    });
  }
  function toggleMute() {
    const next = !isMuted();
    setMuted(next);
    if (!next) playSound('click');
    return next;
  }
  function playSound(kind) {
    if (isMuted()) return;
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (!AC) return;
      if (!_audioCtx) _audioCtx = new AC();
      if (_audioCtx.state === 'suspended') _audioCtx.resume().catch(() => {});
      const now = _audioCtx.currentTime;
      const playTone = (freq, dur, type, vol, slideTo) => {
        const osc = _audioCtx.createOscillator();
        const gain = _audioCtx.createGain();
        osc.type = type || 'sine';
        osc.frequency.setValueAtTime(freq, now);
        if (slideTo) osc.frequency.exponentialRampToValueAtTime(slideTo, now + dur);
        gain.gain.setValueAtTime(vol || 0.06, now);
        gain.gain.exponentialRampToValueAtTime(0.001, now + dur);
        osc.connect(gain);
        gain.connect(_audioCtx.destination);
        osc.start(now);
        osc.stop(now + dur);
      };
      if (kind === 'click') playTone(520, 0.06, 'triangle', 0.04, 680);
      else if (kind === 'launch') playTone(260, 0.25, 'sawtooth', 0.04, 880);
      else if (kind === 'countdown') playTone(660, 0.14, 'sine', 0.06, 660);
      else if (kind === 'go') playTone(880, 0.28, 'triangle', 0.07, 1320);
      else if (kind === 'correct') { playTone(587, 0.12, 'triangle', 0.07); setTimeout(() => playTone(880, 0.2, 'triangle', 0.07), 90); }
      else if (kind === 'wrong') playTone(210, 0.24, 'sawtooth', 0.05, 135);
      else if (kind === 'win') {
        [523, 659, 784, 1046].forEach((f, i) => setTimeout(() => playTone(f, 0.22, 'triangle', 0.065), i * 110));
      }
    } catch {}
  }

  // ---------------- Loading Splash Screen (fast, once per session) ----------------
  function initLoader() {
    if (REDUCED) return;
    try {
      if (sessionStorage.getItem('qa_splash_shown') === '1') return;
      sessionStorage.setItem('qa_splash_shown', '1');
    } catch {}
    const el = document.createElement('div');
    el.id = 'qa-loader-overlay';
    el.setAttribute('aria-hidden', 'true');
    el.innerHTML = `
      <div class="qa-loader-trophy w-16 h-16 rounded-2xl bg-gradient-to-br from-amber-300 via-amber-500 to-amber-700 flex items-center justify-center shadow-2xl border border-amber-200/70">
        <span class="material-symbols-outlined filled text-headline-lg text-[#1F1300]">emoji_events</span>
      </div>
      <div class="font-headline text-headline-md qa-gradient-text tracking-tight">QuizArena</div>
      <div class="qa-loader-bar"><span></span></div>
      <div class="font-label text-label-sm text-slate-400 tracking-wider uppercase">Entering Live Arena</div>
    `;
    document.body.appendChild(el);
    setTimeout(() => {
      el.classList.add('qa-loader-done');
      setTimeout(() => el.remove(), 420);
    }, 560);
  }

  // ---------------- Ambient Arena Beams & Floating Particles ----------------
  function initArenaAtmosphere() {
    document.body.classList.add('qa-arena-bg');
    if (!document.querySelector('.qa-arena-beams')) {
      const beams = document.createElement('div');
      beams.className = 'qa-arena-beams no-print';
      beams.innerHTML = `<div class="qa-beam qa-beam-left"></div><div class="qa-beam qa-beam-right"></div>`;
      document.body.prepend(beams);
    }
    if (REDUCED || document.getElementById('qa-ambient-particles')) return;

    const canvas = document.createElement('canvas');
    canvas.id = 'qa-ambient-particles';
    canvas.className = 'no-print';
    document.body.prepend(canvas);
    const ctx = canvas.getContext('2d');
    if (!ctx) return;

    const count = IS_LOW_PERF ? 22 : 48;
    const palette = ['rgba(56,189,248,0.55)', 'rgba(168,85,247,0.52)', 'rgba(253,224,71,0.48)'];
    let w = (canvas.width = window.innerWidth);
    let h = (canvas.height = window.innerHeight);
    window.addEventListener('resize', () => {
      w = canvas.width = window.innerWidth;
      h = canvas.height = window.innerHeight;
    });

    const pts = Array.from({ length: count }, () => ({
      x: Math.random() * w,
      y: Math.random() * h,
      r: 0.9 + Math.random() * 2.1,
      vx: (Math.random() - 0.5) * 0.28,
      vy: -0.15 - Math.random() * 0.35,
      color: palette[Math.floor(Math.random() * palette.length)],
    }));

    function draw() {
      if (!document.hidden) {
        ctx.clearRect(0, 0, w, h);
        for (const p of pts) {
          p.x += p.vx;
          p.y += p.vy;
          if (p.y < -10) { p.y = h + 10; p.x = Math.random() * w; }
          if (p.x < -10) p.x = w + 10;
          if (p.x > w + 10) p.x = -10;
          ctx.beginPath();
          ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2);
          ctx.fillStyle = p.color;
          ctx.fill();
        }
      }
      requestAnimationFrame(draw);
    }
    requestAnimationFrame(draw);
  }

  // ---------------- Global Click Ripple ----------------
  function initRipples() {
    document.addEventListener('pointerdown', (e) => {
      const btn = e.target.closest('button, a[class*="rounded-md"][class*="bg-"]');
      if (!btn || btn.disabled) return;
      if (REDUCED) return;
      const rect = btn.getBoundingClientRect();
      const size = Math.max(rect.width, rect.height) * 0.65;
      const span = document.createElement('span');
      span.className = 'qa-ripple';
      span.style.width = span.style.height = `${size}px`;
      span.style.left = `${e.clientX - rect.left - size / 2}px`;
      span.style.top = `${e.clientY - rect.top - size / 2}px`;
      btn.appendChild(span);
      setTimeout(() => span.remove(), 580);
    }, { passive: true });
  }

  // ---------------- Mouse-Following 3D Parallax & Card Tilt ----------------
  function initParallax() {
    if (REDUCED || IS_LOW_PERF) return;
    const stages = document.querySelectorAll('.qa-hero-3d-inner');
    if (stages.length) {
      document.addEventListener('pointermove', (e) => {
        const nx = (e.clientX / window.innerWidth) * 2 - 1;
        const ny = (e.clientY / window.innerHeight) * 2 - 1;
        stages.forEach((el) => {
          el.style.transform = `rotateY(${(nx * 6.5).toFixed(2)}deg) rotateX(${(-ny * 5.2).toFixed(2)}deg)`;
        });
      }, { passive: true });
    }
  }

  // ---------------- Scroll-Triggered Reveal ----------------
  function initScrollReveal() {
    const els = document.querySelectorAll('.qa-reveal');
    if (!els.length) return;
    if (REDUCED || !('IntersectionObserver' in window)) {
      els.forEach((el) => el.classList.add('qa-revealed'));
      return;
    }
    const io = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add('qa-revealed');
          io.unobserve(entry.target);
        }
      });
    }, { threshold: 0.12 });
    els.forEach((el) => io.observe(el));
  }

  // ---------------- Confetti Celebration Burst ----------------
  function launchConfetti(durationMs = 2600) {
    if (REDUCED) return;
    let canvas = document.getElementById('qa-confetti-canvas');
    if (!canvas) {
      canvas = document.createElement('canvas');
      canvas.id = 'qa-confetti-canvas';
      canvas.className = 'no-print';
      document.body.appendChild(canvas);
    }
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    const w = (canvas.width = window.innerWidth);
    const h = (canvas.height = window.innerHeight);
    const colors = ['#fde047', '#f59e0b', '#38bdf8', '#a855f7', '#10b981', '#ffffff'];
    const total = IS_LOW_PERF ? 70 : 140;
    const pieces = Array.from({ length: total }, () => ({
      x: Math.random() * w,
      y: -20 - Math.random() * h * 0.45,
      vx: (Math.random() - 0.5) * 4.5,
      vy: 2.8 + Math.random() * 4.2,
      size: 5 + Math.random() * 6,
      rot: Math.random() * 360,
      vrot: (Math.random() - 0.5) * 10,
      color: colors[Math.floor(Math.random() * colors.length)],
    }));

    const endAt = performance.now() + durationMs;
    function tick(now) {
      ctx.clearRect(0, 0, w, h);
      const fade = now > endAt - 600 ? Math.max(0, (endAt - now) / 600) : 1;
      ctx.globalAlpha = fade;
      for (const p of pieces) {
        p.x += p.vx;
        p.y += p.vy;
        p.rot += p.vrot;
        ctx.save();
        ctx.translate(p.x, p.y);
        ctx.rotate((p.rot * Math.PI) / 180);
        ctx.fillStyle = p.color;
        ctx.fillRect(-p.size / 2, -p.size / 4, p.size, p.size * 0.55);
        ctx.restore();
      }
      ctx.globalAlpha = 1;
      if (now < endAt) requestAnimationFrame(tick);
      else canvas.remove();
    }
    playSound('win');
    requestAnimationFrame(tick);
  }

  // ---------------- Cinematic 3, 2, 1, GO! Countdown ----------------
  function runCountdown(onDone) {
    if (REDUCED) { if (onDone) onDone(); return; }
    const overlay = document.createElement('div');
    overlay.id = 'qa-countdown-overlay';
    overlay.className = 'no-print';
    document.body.appendChild(overlay);
    const steps = ['3', '2', '1', 'GO!'];
    let idx = 0;
    function showNext() {
      if (idx >= steps.length) {
        overlay.remove();
        if (onDone) onDone();
        return;
      }
      const label = steps[idx++];
      overlay.innerHTML = `<div class="qa-cd-number">${label}</div>`;
      playSound(label === 'GO!' ? 'go' : 'countdown');
      setTimeout(showNext, label === 'GO!' ? 460 : 540);
    }
    showNext();
  }

  // ---------------- Smooth Optional Page Transition ----------------
  function initPageTransitions() {
    if (REDUCED) return;
    document.querySelectorAll('main, #owner-shell, #admin-shell, #owner-auth-gate, #admin-auth-gate').forEach((el) => {
      el.classList.add('qa-page-enter');
    });
  }

  // ---------------- Three.js Interactive 3D Ring + Coin Orbit (Optional WebGL Enhancement) ----------------
  function initHero3D(containerId) {
    const container = document.getElementById(containerId);
    if (!container || REDUCED || !window.THREE) return false;
    try {
      const testCanvas = document.createElement('canvas');
      if (!testCanvas.getContext('webgl') && !testCanvas.getContext('experimental-webgl')) return false;
    } catch { return false; }

    try {
      const THREE = window.THREE;
      const w = container.clientWidth || 420;
      const h = container.clientHeight || 360;
      const scene = new THREE.Scene();
      const camera = new THREE.PerspectiveCamera(45, w / h, 0.1, 100);
      camera.position.z = 5.4;

      const renderer = new THREE.WebGLRenderer({ alpha: true, antialias: !IS_LOW_PERF });
      renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
      renderer.setSize(w, h);
      renderer.domElement.className = 'absolute inset-0 w-full h-full pointer-events-none';
      container.appendChild(renderer.domElement);

      // Lighting
      scene.add(new THREE.AmbientLight(0xffffff, 0.6));
      const key = new THREE.PointLight(0xfde047, 2.2, 20); key.position.set(3, 4, 4); scene.add(key);
      const rimL = new THREE.PointLight(0x7c3aed, 2.0, 20); rimL.position.set(-4, 1, 2); scene.add(rimL);
      const rimR = new THREE.PointLight(0x06b6d4, 2.0, 20); rimR.position.set(4, -2, 3); scene.add(rimR);

      // Neon Orbit Rings
      const ringMatCyan = new THREE.MeshStandardMaterial({ color: 0x06b6d4, emissive: 0x06b6d4, emissiveIntensity: 0.9, roughness: 0.2, metalness: 0.8 });
      const ringMatPurple = new THREE.MeshStandardMaterial({ color: 0xa855f7, emissive: 0x7c3aed, emissiveIntensity: 0.9, roughness: 0.2, metalness: 0.8 });
      const ring1 = new THREE.Mesh(new THREE.TorusGeometry(2.15, 0.032, 12, 80), ringMatCyan);
      ring1.rotation.x = Math.PI * 0.42;
      scene.add(ring1);
      const ring2 = new THREE.Mesh(new THREE.TorusGeometry(2.55, 0.024, 12, 80), ringMatPurple);
      ring2.rotation.x = Math.PI * 0.56;
      ring2.rotation.y = Math.PI * 0.18;
      scene.add(ring2);

      // Orbiting metallic gold coins
      const coinGeo = new THREE.CylinderGeometry(0.18, 0.18, 0.045, 24);
      const coinMat = new THREE.MeshStandardMaterial({ color: 0xf59e0b, emissive: 0xb45309, emissiveIntensity: 0.35, metalness: 0.92, roughness: 0.18 });
      const coins = [];
      const coinCount = IS_LOW_PERF ? 4 : 7;
      for (let i = 0; i < coinCount; i++) {
        const m = new THREE.Mesh(coinGeo, coinMat);
        const angle = (i / coinCount) * Math.PI * 2;
        m.userData = { angle, radius: 2.0 + (i % 2) * 0.55, yOff: (i % 3 - 1) * 0.55, speed: 0.005 + (i % 3) * 0.002 };
        scene.add(m);
        coins.push(m);
      }

      let mx = 0, my = 0;
      document.addEventListener('pointermove', (e) => {
        mx = (e.clientX / window.innerWidth) * 2 - 1;
        my = (e.clientY / window.innerHeight) * 2 - 1;
      }, { passive: true });

      window.addEventListener('resize', () => {
        const nw = container.clientWidth || 420;
        const nh = container.clientHeight || 360;
        camera.aspect = nw / nh;
        camera.updateProjectionMatrix();
        renderer.setSize(nw, nh);
      });

      function animate() {
        requestAnimationFrame(animate);
        if (document.hidden) return;
        ring1.rotation.z += 0.004;
        ring2.rotation.z -= 0.003;
        ring1.rotation.y = mx * 0.25;
        ring2.rotation.x = Math.PI * 0.56 + my * 0.18;
        for (const c of coins) {
          c.userData.angle += c.userData.speed;
          c.position.x = Math.cos(c.userData.angle) * c.userData.radius;
          c.position.z = Math.sin(c.userData.angle) * 1.1;
          c.position.y = c.userData.yOff + Math.sin(c.userData.angle * 2) * 0.18;
          c.rotation.y += 0.035;
          c.rotation.x += 0.012;
        }
        camera.position.x += (mx * 0.35 - camera.position.x) * 0.05;
        camera.position.y += (-my * 0.25 - camera.position.y) * 0.05;
        camera.lookAt(0, 0, 0);
        renderer.render(scene, camera);
      }
      animate();
      return true;
    } catch {
      return false;
    }
  }

  // ---------------- Local Player Progression (Optional, Client-Only, Real Activity) ----------------
  function getProgression() {
    try {
      const def = { xp: 0, streak: 0, lastQuizDay: '', completed: 0, badges: [] };
      return Object.assign(def, JSON.parse(localStorage.getItem(PROG_KEY) || '{}'));
    } catch { return { xp: 0, streak: 0, lastQuizDay: '', completed: 0, badges: [] }; }
  }
  function awardQuizXP(scorePct, passed) {
    const p = getProgression();
    const today = new Date().toISOString().slice(0, 10);
    const yest = new Date(Date.now() - 86400000).toISOString().slice(0, 10);
    if (p.lastQuizDay !== today) {
      p.streak = p.lastQuizDay === yest ? p.streak + 1 : 1;
      p.lastQuizDay = today;
    }
    p.completed += 1;
    const gained = 50 + Math.round((scorePct || 0) * 1.5) + (passed ? 40 : 0);
    p.xp += gained;
    const level = Math.floor(p.xp / 250) + 1;
    const unlocked = [];
    const addBadge = (id, label) => {
      if (!p.badges.includes(id)) { p.badges.push(id); unlocked.push(label); }
    };
    if (p.completed >= 1) addBadge('first_quiz', 'Arena Debut');
    if (scorePct >= 90) addBadge('sharpshooter', 'Gold Sharpshooter');
    if (p.streak >= 3) addBadge('streak_3', '3-Day Streak');
    try { localStorage.setItem(PROG_KEY, JSON.stringify(p)); } catch {}
    return { gained, xp: p.xp, level, streak: p.streak, completed: p.completed, badges: p.badges, unlocked };
  }

  window.QuizArenaFX = {
    isMuted,
    setMuted,
    toggleMute,
    playSound,
    launchConfetti,
    runCountdown,
    initHero3D,
    getProgression,
    awardQuizXP,
  };

  document.addEventListener('DOMContentLoaded', () => {
    initLoader();
    initArenaAtmosphere();
    initRipples();
    initParallax();
    initScrollReveal();
    initPageTransitions();
    document.querySelectorAll('[data-qa-mute-btn]').forEach((b) => {
      b.addEventListener('click', toggleMute);
      const m = isMuted();
      b.innerHTML = `<span class="material-symbols-outlined text-title-md" aria-hidden="true">${m ? 'volume_off' : 'volume_up'}</span>`;
    });
  });
})();
