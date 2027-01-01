import {
  Typeball3D,
  GlassPaneRenderer,
  SelectricMotion,
  CAMERA_SPAN,
  ELEMENT_RADIUS,
  PANE_HALF_WIDTH,
  TRIMMED_BAY_RATIO,
} from '/typeball-3d.js';

(function () {
  const I18N = {
    zh: {
      nav_demo: '交互体验',
      nav_features: '特色功能',
      nav_screens: '界面预览',
      nav_privacy: '隐私',
      nav_support: '支持',
      hero_eyebrow: 'iOS & Android · 离线机械字球输入法',
      hero_title: '每一次击键，<br>都是<span class="accent">真实机械</span>',
      hero_lead: '灵感源自经典的 IBM Selectric 球式打字机。按下按键，金属字球在滑动光学放大镜窗后旋转、敲击、右移一格；切大小写、数字或符号真实沉降换球；直接拖拽字球就能 1:1 移动光标。',
      cta_ios: 'iOS · App Store 即将上线',
      cta_android: '下载 Android APK',
      hero_meta: '完全离线 · 不上传输入内容 · 最低支持 iOS 16 / Android 8.0 (arm64-v8a)',
      hero_video_caption: '实机录制 · 滑动玻璃窗与 3D 金属字球',
      demo_kicker: 'LIVE DEMO',
      demo_title: '在线试打台：四颗字球、滑动放大镜与手势',
      demo_desc: '体验与 App 一致的机械逻辑：切换 Shift / ?123 / =\\< 观察真实沉降换球，直接拖拽字球移动光标，长按字母直出数字符号，或按住退格左滑删整词。',
      demo_paper_label: '稿纸 · 实时输入',
      ctrl_loupe: '放大镜',
      ctrl_sound: '机械音',
      cand_idle: '拖拽金属字球或按住空格滑动，可 1:1 移动光标',
      cand_drag_hint: '左右滑动移动光标',
      cand_undo: '恢复',
      key_space: '英文',
      key_reset: '重置',
      demo_tip: '提示：支持实体键盘直接敲击 · 长按字母键出角标数字符号 · 按住 ⌫ 左滑删整词 · 按住空格或金属字球左右拖拽移光标',
      feat_kicker: 'MECHANICS & CRAFT',
      feat_title: '不止复古造型，更是日常主力输入法',
      f1_title: '四颗金属字球 · 真实沉降换球',
      f1_desc: '由 Blender 建模烘焙的大写、小写、数字、符号四颗独立字球。切页或大小写时，字球真实下沉换球再升起，敲击的字模在滑动光学放大镜窗下呈现温暖象牙高光。',
      f2_title: '拖拽字球，1:1 移动光标',
      f2_desc: '除了按住空格滑动，直接按住滑动玻璃窗里的金属字球左右拖拽即可 1:1 精准落点光标，字球同步静默转向光标前的字符。',
      f3_title: '中文拼音与英文混输',
      f3_desc: '内置 librime 引擎与裁剪优化的万象词库。支持拼写容错（如 zhogn）、独立开关模糊音、可展开候选网格，中文模式下也能直接输入英文词。',
      f4_title: '英文即时提交与一键撤回',
      f4_desc: '点选英文候选即时完整上屏，按空格自动修正有把握的拼写错误；紧接着按退格键或点恢复即可立刻撤回原词，不打断打字心流。',
      f5_title: '48 kHz 机械音与效率手势',
      f5_desc: '逐键真实采样机械音效、触感震动、按键预览与放大镜均可单独开关。支持长按字母直出数字符号、按住退格左滑删整词，试打台还可重播与分享稿纸图片。',
      f6_title: '完全离线，严守隐私',
      f6_desc: '输入内容永不上传，密码框自动停靠字球、隐藏按键预览。Android 版无联网权限；iOS「完全访问」仅用于跨 App 声音、同步设置与一键粘贴，不开也能打字。',
      scr_kicker: 'APPEARANCE',
      scr_title: '浅色象牙白与深色石墨黑',
      theme_light: '象牙白',
      theme_dark: '石墨黑',
      dl_title: '把机械打字机装进口袋',
      dl_desc: '支持 iOS 16+（iPhone）与 Android 8.0+（arm64-v8a）。无广告、不联网、不收集你的任何输入数据。',
      dl_ios: 'iOS · App Store 即将上线（查看说明）',
      dl_android: 'Android · 前往 GitHub 下载 APK',
      dl_note: '提示：Android 安装包通过 GitHub Releases 直接发布，安装时需允许浏览器/文件管理器安装未知来源应用，随后在系统输入法设置中启用并切换为 Typeball。',
      footer_copy: '离线机械字球输入法',
    },
    en: {
      nav_demo: 'Try It',
      nav_features: 'Features',
      nav_screens: 'Screenshots',
      nav_privacy: 'Privacy',
      nav_support: 'Support',
      hero_eyebrow: 'iOS & Android · Offline Mechanical Typeball Keyboard',
      hero_title: 'Every keystroke,<br>is <span class="accent">real mechanics</span>',
      hero_lead: 'Inspired by the classic IBM Selectric typewriter. Tap a key and the metal typeball spins behind a sliding optical glass window, strikes, and steps right. Switch case, numbers, or symbols to watch the sphere drop and swap; drag the sphere to glide the cursor 1:1.',
      cta_ios: 'iOS · Coming to App Store',
      cta_android: 'Download Android APK',
      hero_meta: '100% offline · Nothing uploaded · Requires iOS 16+ / Android 8.0+ (arm64-v8a)',
      hero_video_caption: 'Live capture · Sliding glass window & 3D metal typeball',
      demo_kicker: 'LIVE DEMO',
      demo_title: 'Interactive Workbench: 4 Typeballs, Sliding Loupe & Gestures',
      demo_desc: 'Experience the latest app mechanics: tap Shift / ?123 / =\\< to swap real spheres, drag the metal ball to scrub the cursor, hold letters for digits/symbols, or swipe left on Backspace to delete words.',
      demo_paper_label: 'PAPER · LIVE INPUT',
      ctrl_loupe: 'Loupe',
      ctrl_sound: 'Sound',
      cand_idle: 'Drag the metal typeball or spacebar to move the cursor 1:1',
      cand_drag_hint: 'Slide left or right to move cursor',
      cand_undo: 'Undo',
      key_space: 'English',
      key_reset: 'Reset',
      demo_tip: 'Tip: type on your physical keyboard · hold letters for symbols · swipe left from ⌫ to delete words · drag the sphere or spacebar to move cursor',
      feat_kicker: 'MECHANICS & CRAFT',
      feat_title: 'Tactile craft built for everyday typing',
      f1_title: 'Four interchangeable metal typeballs',
      f1_desc: 'Separate uppercase, lowercase, numbers, and symbols spheres modeled in Blender. Switching case or pages physically drops and swaps the sphere beneath a 2× optical lens glass window.',
      f2_title: 'Drag the ball to move cursor 1:1',
      f2_desc: 'Beyond spacebar scrubbing, drag the metal typeball directly along its sliding glass window for surgical cursor placement while the sphere silently aims at the character before the caret.',
      f3_title: 'Chinese Pinyin & English mix',
      f3_desc: 'Powered by librime and a curated Wanxiang dictionary with typo tolerance, optional fuzzy pinyin rules, expandable candidate grid, and direct English words in Chinese mode.',
      f4_title: 'Instant English commit & undo',
      f4_desc: 'Candidate taps commit immediately in full; confident typos fix on Space, and tapping Backspace or Undo restores your original word without breaking flow.',
      f5_title: '48 kHz mechanical sound & gestures',
      f5_desc: 'Real per-key mechanical audio, haptics, key preview, and the optical loupe can each be toggled independently. Hold letters for symbols, swipe left from Backspace to delete words, or replay and share paper cards.',
      f6_title: 'Offline-first privacy',
      f6_desc: 'Typed text is never uploaded, and password fields automatically park the sphere and hide previews. Android requests zero internet permission; iOS Full Access is optional.',
      scr_kicker: 'APPEARANCE',
      scr_title: 'Ivory Light & Graphite Dark',
      theme_light: 'Ivory',
      theme_dark: 'Graphite',
      dl_title: 'A mechanical typewriter in your pocket',
      dl_desc: 'Available for iOS 16+ (iPhone) and Android 8.0+ (arm64-v8a). No ads, no tracking, zero cloud collection.',
      dl_ios: 'iOS · Coming to App Store (Details)',
      dl_android: 'Android · Download APK on GitHub',
      dl_note: 'Note: Android APKs are distributed directly via GitHub Releases. Allow installs from your browser or file manager, then enable Typeball in system keyboard settings.',
      footer_copy: 'Offline mechanical typeball keyboard',
    },
  };

  let lang = (navigator.language || 'zh').toLowerCase().startsWith('zh') ? 'zh' : 'en';
  const langToggle = document.getElementById('langToggle');

  function t(key) {
    return (I18N[lang] && I18N[lang][key]) || I18N.zh[key] || key;
  }

  function applyLang(next) {
    lang = next;
    document.documentElement.lang = lang === 'zh' ? 'zh-Hans' : 'en';
    const dict = I18N[lang];
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (dict[key] !== undefined) el.innerHTML = dict[key];
    });
    if (langToggle) langToggle.textContent = lang === 'zh' ? 'EN' : '中文';
    if (typeof renderKeybed === 'function') renderKeybed();
    if (typeof renderCandidateStatus === 'function') renderCandidateStatus();
  }

  if (langToggle) {
    langToggle.addEventListener('click', () => applyLang(lang === 'zh' ? 'en' : 'zh'));
  }

  // Screenshot theme toggle
  const previewBtns = document.querySelectorAll('[data-theme-preview]');
  const shotIos = document.getElementById('shotIos');
  const shotAndroid = document.getElementById('shotAndroid');
  previewBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const theme = btn.getAttribute('data-theme-preview');
      previewBtns.forEach((b) => b.classList.toggle('active', b === btn));
      if (shotIos) shotIos.src = `/assets/ios-typing-${theme}.webp`;
      if (shotAndroid) shotAndroid.src = `/assets/android-typing-${theme}.webp`;
    });
  });

  // =========================================================================
  // REAL 48 kHz WEB AUDIO MECHANICAL SOUND ENGINE (mirrors KeyboardSoundBank)
  // =========================================================================
  const soundEngine = (() => {
    let ctx = null;
    let enabled = true;
    const buffers = new Map();
    const loading = new Map();
    const keyPool = ['a', 'd', 'f', 'k', 's', 't'];
    let keyIdx = 0;

    function ensureContext() {
      if (!ctx) {
        const AudioCtx = window.AudioContext || window.webkitAudioContext;
        if (!AudioCtx) return null;
        ctx = new AudioCtx();
      }
      if (ctx.state === 'suspended') ctx.resume().catch(() => {});
      return ctx;
    }

    async function loadSample(name) {
      if (buffers.has(name)) return buffers.get(name);
      if (loading.has(name)) return loading.get(name);
      const ac = ensureContext();
      if (!ac) return null;
      const p = fetch(`/assets/audio/${name}.wav`)
        .then((r) => (r.ok ? r.arrayBuffer() : null))
        .then((ab) => (ab ? ac.decodeAudioData(ab) : null))
        .then((buf) => {
          if (buf) buffers.set(name, buf);
          loading.delete(name);
          return buf;
        })
        .catch(() => {
          loading.delete(name);
          return null;
        });
      loading.set(name, p);
      return p;
    }

    function playOne(name, gain = 0.7, delay = 0) {
      if (!enabled) return;
      const ac = ensureContext();
      if (!ac) return;
      const start = (buf) => {
        if (!buf) return;
        const src = ac.createBufferSource();
        src.buffer = buf;
        const g = ac.createGain();
        g.gain.value = gain;
        src.connect(g).connect(ac.destination);
        src.start(ac.currentTime + delay);
      };
      if (buffers.has(name)) start(buffers.get(name));
      else loadSample(name).then(start);
    }

    function preloadAll() {
      [
        'mech-turn', 'mech-index', 'mech-ribbon', 'mech-impact',
        'mech-spring', 'mech-feed', 'mech-reverse', 'mech-platen',
        'return', 'delete', 'space', 'shift', 'numbers', 'symbols',
        'letters', 'bell', ...keyPool,
      ].forEach(loadSample);
    }

    return {
      get enabled() { return enabled; },
      setEnabled(v) { enabled = !!v; if (enabled) preloadAll(); },
      unlock() { if (enabled) { ensureContext(); preloadAll(); } },
      strike() {
        const k = keyPool[keyIdx++ % keyPool.length];
        playOne('mech-index', 0.25, 0);
        playOne('mech-impact', 0.62, 0.015);
        playOne(k, 0.65, 0.015);
        playOne('mech-feed', 0.22, 0.045);
      },
      space() {
        playOne('space', 0.68, 0);
        playOne('mech-feed', 0.26, 0.025);
      },
      backspace() {
        playOne('delete', 0.62, 0);
        playOne('mech-reverse', 0.48, 0.01);
      },
      wordDelete() {
        playOne('mech-reverse', 0.72, 0);
        playOne('mech-spring', 0.45, 0.05);
      },
      returnBell() {
        playOne('return', 0.78, 0);
        playOne('mech-platen', 0.50, 0.03);
        playOne('bell', 0.62, 0.08);
      },
      wheelSwap(kind) {
        playOne(kind || 'shift', 0.55, 0);
        playOne('mech-reverse', 0.42, 0.02);
        playOne('mech-spring', 0.40, 0.19);
      },
      tick() {
        playOne('mech-index', 0.22, 0);
      },
    };
  })();

  // =========================================================================
  // INTERACTIVE WORKBENCH (1:1 R45–R51 SelectricKeybedView + KeyboardLayout)
  // =========================================================================
  const workbench = document.getElementById('typeballDemo');
  const chassis = document.getElementById('selectricChassis');
  const paperLine = document.getElementById('paperLine');
  const cursorReadout = document.getElementById('cursorReadout');
  const wheelReadout = document.getElementById('wheelReadout');
  const paperReset = document.getElementById('paperReset');
  const candSlots = document.getElementById('candSlots');
  const carriageRail = document.getElementById('carriageRail');
  const ballHandle = document.getElementById('ballHandle');
  const carriageRibbon = document.getElementById('carriageRibbon');
  const elementSlot = document.getElementById('elementSlot');
  const ballCanvas = document.getElementById('ballCanvas');
  const lensEdgeCanvas = document.getElementById('lensEdgeCanvas');
  const glassPaneCanvas = document.getElementById('glassPaneCanvas');
  const keyPreview = document.getElementById('keyPreview');
  const keybedEl = document.getElementById('miniKeyboard');

  if (!paperLine || !ballHandle || !carriageRail || !elementSlot || !keybedEl) {
    applyLang(lang);
    return;
  }

  // Exact KeyboardLayout.swift hold-for-symbols map (R28)
  const HOLD_SYMBOLS = {
    q: '1', w: '2', e: '3', r: '4', t: '5', y: '6', u: '7', i: '8', o: '9', p: '0',
    a: '@', s: '#', d: '$', f: '_', g: '&', h: '-', j: '+', k: '(', l: ')',
    z: '*', x: '"', c: "'", v: ':', b: ';', n: '!', m: '?',
  };

  // Exact KeyboardLayout.swift 4-row layouts (including 10-key row 2 on numbers/symbols!)
  function getLayoutRows(page, shift) {
    if (page === 'letters') {
      const cap = shift !== 'off';
      const mkLetters = (str) =>
        [...str].map((ch) => ({
          id: ch,
          label: cap ? ch.toUpperCase() : ch,
          hint: HOLD_SYMBOLS[ch] || null,
          home: ch === 'f' || ch === 'j',
        }));
      return [
        mkLetters('qwertyuiop'),
        mkLetters('asdfghjkl'),
        [
          { id: 'shift', label: shift === 'locked' ? '⇪' : '⇧', fn: true, flex: 1.5, latched: cap },
          ...mkLetters('zxcvbnm'),
          { id: 'delete', label: '⌫', fn: true, flex: 1.5 },
        ],
        [
          { id: 'numbers', label: '?123', fn: true, flex: 1.5 },
          { id: ',', label: ',', flex: 1 },
          { id: 'space', label: t('key_space'), space: true, flex: 4.5 },
          { id: '.', label: '.', flex: 1 },
          { id: 'return', label: '⏎', ret: true, flex: 2.0 },
        ],
      ];
    }

    if (page === 'numbers') {
      const mk = (str) => [...str].map((ch) => ({ id: ch, label: ch }));
      return [
        mk('1234567890'),
        mk('@#$_&-+()/'), // 10 keys in row 2 (R45–R47)
        [
          { id: 'symbols', label: '=\\<', fn: true, flex: 1.5 },
          ...mk('*"\':;!?'),
          { id: 'delete', label: '⌫', fn: true, flex: 1.5 },
        ],
        [
          { id: 'letters', label: 'ABC', fn: true, flex: 1.5 },
          { id: ',', label: ',', flex: 1 },
          { id: 'space', label: t('key_space'), space: true, flex: 4.5 },
          { id: '.', label: '.', flex: 1 },
          { id: 'return', label: '⏎', ret: true, flex: 2.0 },
        ],
      ];
    }

    // symbols
    const mk = (str) => [...str].map((ch) => ({ id: ch, label: ch }));
    return [
      mk('~`|•√π÷×§∆'),
      mk('£¢€¥^°={}\\'), // 10 keys in row 2
      [
        { id: 'numbers', label: '?123', fn: true, flex: 1.5 },
        ...mk('%©®™✓[]'),
        { id: 'delete', label: '⌫', fn: true, flex: 1.5 },
      ],
      [
        { id: 'letters', label: 'ABC', fn: true, flex: 1.5 },
        { id: '<', label: '<', flex: 1 },
        { id: 'space', label: t('key_space'), space: true, flex: 4.5 },
        { id: '>', label: '>', flex: 1 },
        { id: 'return', label: '⏎', ret: true, flex: 2.0 },
      ],
    ];
  }

  // State
  const INITIAL_TEXT = 'Typeball 1961';
  let text = INITIAL_TEXT;
  let cursor = text.length;
  let struckIndex = -1;
  let page = 'letters';
  let shift = 'off'; // 'off' | 'oneShot' | 'locked'
  let lastShiftTap = 0;

  let undoState = null; // { text, cursor, label }
  let dragStatusText = '';
  let deletePreviewRange = null; // [start, end]

  // Carriage & animation loop state (matches SelectricKeybedView.swift R48–R50)
  let unit = 1;
  let bayWidth = 368;
  let bayHeight = 40;
  let fraction = 1;
  let move = null;
  let dragging = false;
  let rafId = 0;

  let ball3d = null;
  const glassPane = new GlassPaneRenderer(glassPaneCanvas);

  function currentWheelName() {
    if (page === 'numbers') return 'numbers';
    if (page === 'symbols') return 'symbols';
    return shift === 'off' ? 'lowercase' : 'letters';
  }

  function updateWheelReadout() {
    if (!wheelReadout) return;
    const labels = {
      letters: 'WHEEL · UPPER',
      lowercase: 'WHEEL · lower',
      numbers: 'WHEEL · 123',
      symbols: 'WHEEL · #+=',
    };
    wheelReadout.textContent = labels[currentWheelName()] || 'WHEEL · UPPER';
  }

  function syncWheel(animated = true, soundKey = null) {
    const next = currentWheelName();
    updateWheelReadout();
    if (ball3d) {
      const changed = ball3d.setWheel(next, { animated });
      if (changed) {
        if (animated && soundKey) soundEngine.wheelSwap(soundKey);
        ensureLoop();
      }
    }
  }

  function applyCarriagePosition(f) {
    const clamped = Math.min(1, Math.max(0, f));
    const d = 56 * unit;
    const margin = PANE_HALF_WIDTH * unit;
    const centerX = margin + (bayWidth - 2 * margin) * clamped;
    const left = centerX - d;
    // R50 trimmed bay: ball centre (29.94 units down the carriage) sits mid-opening
    const top = bayHeight / 2 - 29.94 * unit;
    ballHandle.style.transform = `translate3d(${left}px, ${top}px, 0)`;

    // Update sliding glass pane flush with bay ends
    const paneW = 2 * PANE_HALF_WIDTH * unit;
    let paneLeft = centerX - paneW / 2;
    if (paneLeft < 0.51) paneLeft = 0;
    else if (paneLeft > bayWidth - paneW - 0.51) paneLeft = bayWidth - paneW;
    glassPane.setPaneLeft(paneLeft);
  }

  function layoutBay() {
    const rect = carriageRail.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    bayWidth = rect.width;
    bayHeight = rect.height;
    // Untrimmed carrier height = bayHeight / TRIMMED_BAY_RATIO
    const carrierBayHeight = bayHeight / TRIMMED_BAY_RATIO;
    unit = Math.min(carrierBayHeight / 56, bayWidth / 368);

    const d = 56 * unit;
    ballHandle.style.width = `${2 * d}px`;
    ballHandle.style.height = `${d}px`;

    // Matches SelectricLayout.Keybed.elementFrame (square CAMERA_SPAN * ELEMENT_RADIUS)
    const elemSide = ELEMENT_RADIUS * CAMERA_SPAN * unit;
    const elemLeft = 56 * unit - elemSide / 2;
    const elemTop = 29.94 * unit - elemSide / 2;
    elementSlot.style.left = `${elemLeft}px`;
    elementSlot.style.top = `${elemTop}px`;
    elementSlot.style.width = `${elemSide}px`;
    elementSlot.style.height = `${elemSide}px`;

    const corner = 9.3 * bayWidth / 368;
    glassPane.configure({
      width: bayWidth,
      height: bayHeight,
      paneWidth: 2 * PANE_HALF_WIDTH * unit,
      unit,
      cornerX: corner,
      cornerY: Math.min(corner, bayHeight / 2),
    });

    applyCarriagePosition(fraction);
    ball3d?.resize();
  }

  function updateRibbon(ribbonLift) {
    if (!carriageRibbon) return;
    carriageRibbon.style.transform = `translate3d(0, ${-3.85 * unit * ribbonLift}px, 0)`;
  }

  function ensureLoop() {
    if (rafId) return;
    const tick = () => {
      rafId = 0;
      const now = performance.now() / 1000;
      let active = false;

      if (ball3d && ball3d.advance(now)) active = true;

      if (move && !dragging) {
        const duration = Math.min(0.38, 0.105 + 0.275 * Math.abs(move.to - move.from));
        const tVal = (now - move.start) / duration;
        if (tVal >= 0) {
          const eased = move.from + (move.to - move.from) * SelectricMotion.carriage(tVal);
          fraction = Math.min(1, Math.max(0, eased));
          if (tVal >= 1) {
            fraction = move.to;
            move = null;
          }
          applyCarriagePosition(fraction);
        }
        if (move) active = true;
      }

      if (active) ensureLoop();
    };
    rafId = requestAnimationFrame(tick);
  }

  function followCaret(target, animated = true, isFeed = false) {
    const clamped = Math.min(1, Math.max(0, target));
    if (!animated || dragging) {
      move = null;
      fraction = clamped;
      applyCarriagePosition(fraction);
      return;
    }
    const currentTarget = move ? move.to : fraction;
    if (Math.abs(clamped - currentTarget) < 1e-4) return;
    const now = performance.now() / 1000;
    const earliest = isFeed ? ball3d?.escapementTime : null;
    move = {
      from: fraction,
      to: clamped,
      start: Math.max(now + 0.032, earliest ?? now),
    };
    ensureLoop();
  }

  const CARRIAGE_COLUMNS = 18; // 0..18 (19 stops per line), matches TypistKeyboardController.swift: column % 19 / 18

  function caretFraction() {
    const stops = CARRIAGE_COLUMNS + 1;
    const column = ((cursor % stops) + stops) % stops;
    return column / CARRIAGE_COLUMNS;
  }

  // Candidate / status strip
  function renderCandidateStatus() {
    if (!candSlots) return;
    candSlots.innerHTML = '';
    const span = document.createElement('span');
    if (dragStatusText) {
      span.className = 'cand-status highlight';
      span.textContent = dragStatusText;
      candSlots.appendChild(span);
      return;
    }
    span.className = 'cand-status';
    span.textContent = t('cand_idle');
    candSlots.appendChild(span);

    if (undoState) {
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'cand-undo-btn';
      btn.textContent = `↩ ${t('cand_undo')} ${undoState.label}`;
      btn.addEventListener('click', () => {
        if (!undoState) return;
        text = undoState.text;
        cursor = undoState.cursor;
        undoState = null;
        struckIndex = -1;
        soundEngine.strike();
        renderPaper(true, false);
        renderCandidateStatus();
      });
      candSlots.appendChild(btn);
    }
  }

  function renderPaper(animatedCarriage = true, isFeed = false) {
    paperLine.innerHTML = '';
    for (let i = 0; i <= text.length; i++) {
      if (i === cursor) {
        const cur = document.createElement('span');
        cur.className = 'paper-cursor';
        cur.setAttribute('aria-hidden', 'true');
        paperLine.appendChild(cur);
      }
      if (i < text.length) {
        const span = document.createElement('span');
        let cls = 'char-cell';
        if (i === struckIndex) cls += ' struck';
        if (deletePreviewRange && i >= deletePreviewRange[0] && i < deletePreviewRange[1]) {
          cls += ' deleting';
        }
        span.className = cls;
        span.textContent = text[i];
        paperLine.appendChild(span);
      }
    }
    if (cursorReadout) {
      cursorReadout.textContent = `COL ${cursor} / ${text.length}`;
    }
    const curEl = paperLine.querySelector('.paper-cursor');
    if (curEl && paperLine.scrollWidth > paperLine.clientWidth) {
      const left = curEl.offsetLeft;
      const viewL = paperLine.scrollLeft;
      const viewR = viewL + paperLine.clientWidth;
      if (left > viewR - 24) paperLine.scrollLeft = left - paperLine.clientWidth + 24;
      else if (left < viewL + 16) paperLine.scrollLeft = Math.max(0, left - 16);
    }
    if (!dragging) {
      followCaret(caretFraction(), animatedCarriage, isFeed);
    }
  }

  // Key preview popover positioning
  function showPreview(btn, label) {
    if (!keyPreview || !chassis || !btn) return;
    const cr = chassis.getBoundingClientRect();
    const br = btn.getBoundingClientRect();
    keyPreview.textContent = label;
    keyPreview.style.left = `${br.left - cr.left + br.width / 2}px`;
    keyPreview.style.top = `${br.top - cr.top - 6}px`;
    keyPreview.classList.add('visible');
  }

  function hidePreview() {
    if (keyPreview) keyPreview.classList.remove('visible');
  }

  // Sentence-start auto-capitalization check (mirrors KeyboardInputEngine)
  function shouldAutoCap() {
    if (cursor === 0) return true;
    const before = text.slice(0, cursor);
    return /[.!?]\s+$/.test(before);
  }

  function applyAutoCapIfNeeded() {
    if (page === 'letters' && shift === 'off' && shouldAutoCap()) {
      shift = 'oneShot';
      renderKeybed();
      syncWheel(true);
    }
  }

  // Character insertion
  function insertChar(ch, { fromHold = false } = {}) {
    soundEngine.unlock();
    undoState = null;
    if (text.length >= 200) return;

    const out = page === 'letters' && !fromHold && shift !== 'off' ? ch.toUpperCase() : ch;
    text = text.slice(0, cursor) + out + text.slice(cursor);
    struckIndex = cursor;
    cursor += 1;

    if (out === ' ') {
      soundEngine.space();
      // Return from numbers/symbols page to letters on Space (mirrors R17/detail 2)
      if (page !== 'letters') {
        page = 'letters';
        shift = shouldAutoCap() ? 'oneShot' : 'off';
        renderKeybed();
        syncWheel(true, 'letters');
      } else {
        applyAutoCapIfNeeded();
      }
    } else {
      soundEngine.strike();
      if (ball3d) {
        ball3d.select(out, { duration: SelectricMotion.spinDuration, strike: true, caseFallback: true });
        ensureLoop();
      }
      if (page === 'letters' && shift === 'oneShot') {
        shift = 'off';
        renderKeybed();
        syncWheel(true);
      }
    }

    renderPaper(true, true);
    renderCandidateStatus();
  }

  function doReturn() {
    soundEngine.unlock();
    soundEngine.returnBell();
    undoState = null;
    if (text.length > 0) {
      undoState = { text, cursor, label: text.slice(0, 8) + (text.length > 8 ? '…' : '') };
    }
    text = '';
    cursor = 0;
    struckIndex = -1;
    page = 'letters';
    shift = 'oneShot';
    renderKeybed();
    syncWheel(true);
    if (ball3d) {
      ball3d.returnHome();
      ensureLoop();
    }
    renderPaper(true, false);
    renderCandidateStatus();
  }

  function doBackspace() {
    soundEngine.unlock();
    if (cursor === 0) return;
    text = text.slice(0, cursor - 1) + text.slice(cursor);
    cursor -= 1;
    struckIndex = -1;
    soundEngine.backspace();
    const prev = text[Math.max(0, cursor - 1)] || '';
    if (ball3d) {
      ball3d.backspace(prev);
      ensureLoop();
    }
    applyAutoCapIfNeeded();
    renderPaper(true, false);
    renderCandidateStatus();
  }

  function handleShiftTap() {
    soundEngine.unlock();
    const now = performance.now();
    if (shift === 'off') {
      shift = 'oneShot';
    } else if (shift === 'oneShot') {
      // Double-tap within 360ms locks Caps; slow tap turns Shift off (R1.6 / R45.3)
      shift = now - lastShiftTap < 360 ? 'locked' : 'off';
    } else {
      shift = 'off';
    }
    lastShiftTap = now;
    renderKeybed();
    syncWheel(true, 'shift');
  }

  function switchPage(nextPage) {
    soundEngine.unlock();
    page = nextPage;
    if (page === 'letters') {
      shift = shouldAutoCap() ? 'oneShot' : 'off';
    }
    renderKeybed();
    const cue = nextPage === 'numbers' ? 'numbers' : nextPage === 'symbols' ? 'symbols' : 'letters';
    syncWheel(true, cue);
  }

  // Word-boundary calculation for R29 Backspace swipe-left delete
  function wordDeleteRange(wordCount) {
    if (wordCount <= 0 || cursor === 0) return null;
    let pos = cursor;
    let remaining = wordCount;
    while (remaining > 0 && pos > 0) {
      while (pos > 0 && text[pos - 1] === ' ') pos--;
      while (pos > 0 && text[pos - 1] !== ' ') pos--;
      remaining--;
    }
    return pos < cursor ? [pos, cursor] : null;
  }

  // Render authentic 4-row Typeball keybed
  function renderKeybed() {
    const rows = getLayoutRows(page, shift);
    keybedEl.innerHTML = '';
    rows.forEach((row, rIdx) => {
      const rowEl = document.createElement('div');
      rowEl.className = 'key-row' + (rIdx === 1 && row.length === 9 ? ' row-indent' : '');

      row.forEach((k) => {
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.className = 'mkey';
        if (k.fn) btn.classList.add('fn');
        if (k.ret) btn.classList.add('return-key');
        if (k.space) btn.classList.add('space-key');
        if (k.home) btn.classList.add('home-key');
        if (k.latched) btn.classList.add('latched');
        if (k.flex) btn.style.flex = `${k.flex} 1 0`;

        btn.setAttribute('data-key-id', k.id);

        if (k.id === 'shift') {
          const led = document.createElement('span');
          led.className = 'shift-led';
          btn.appendChild(led);
        }

        const labelSpan = document.createElement('span');
        labelSpan.textContent = k.label;
        btn.appendChild(labelSpan);

        if (k.hint) {
          const hintSpan = document.createElement('span');
          hintSpan.className = 'mkey-hint';
          hintSpan.textContent = k.hint;
          btn.appendChild(hintSpan);
        }

        attachKeyHandlers(btn, k);
        rowEl.appendChild(btn);
      });

      keybedEl.appendChild(rowEl);
    });
  }

  function attachKeyHandlers(btn, k) {
    // Special gesture: Backspace swipe-left word delete (R29) + repeat delete
    if (k.id === 'delete') {
      let down = false;
      let startX = 0;
      let swiping = false;
      let wordCount = 0;
      let repeatTimer = null;

      btn.addEventListener('pointerdown', (e) => {
        soundEngine.unlock();
        down = true;
        swiping = false;
        wordCount = 0;
        startX = e.clientX;
        btn.classList.add('pressed');
        btn.setPointerCapture(e.pointerId);
        repeatTimer = setTimeout(() => {
          if (!down || swiping) return;
          repeatTimer = setInterval(() => {
            if (!down || swiping) return;
            doBackspace();
          }, 85);
        }, 380);
      });

      btn.addEventListener('pointermove', (e) => {
        if (!down) return;
        const past = startX - e.clientX - 18;
        if (past > 0) {
          swiping = true;
          clearTimeout(repeatTimer);
          clearInterval(repeatTimer);
          const nextCount = 1 + Math.floor(past / 28);
          if (nextCount !== wordCount) {
            wordCount = nextCount;
            deletePreviewRange = wordDeleteRange(wordCount);
            if (deletePreviewRange) {
              const snippet = text.slice(deletePreviewRange[0], deletePreviewRange[1]);
              dragStatusText = `×${wordCount} → ${snippet}`;
              soundEngine.tick();
            } else {
              dragStatusText = '';
            }
            renderPaper(false, false);
            renderCandidateStatus();
          }
        } else if (swiping) {
          wordCount = 0;
          deletePreviewRange = null;
          dragStatusText = '';
          renderPaper(false, false);
          renderCandidateStatus();
        }
      });

      const endDelete = (e) => {
        if (!down) return;
        down = false;
        clearTimeout(repeatTimer);
        clearInterval(repeatTimer);
        btn.classList.remove('pressed');
        try { btn.releasePointerCapture(e.pointerId); } catch (_) {}

        if (swiping && deletePreviewRange) {
          const removed = text.slice(deletePreviewRange[0], deletePreviewRange[1]);
          undoState = { text, cursor, label: removed.trim().slice(0, 10) };
          text = text.slice(0, deletePreviewRange[0]) + text.slice(deletePreviewRange[1]);
          cursor = deletePreviewRange[0];
          deletePreviewRange = null;
          dragStatusText = '';
          soundEngine.wordDelete();
          const prev = text[Math.max(0, cursor - 1)] || '';
          if (ball3d) { ball3d.backspace(prev); ensureLoop(); }
          applyAutoCapIfNeeded();
          renderPaper(true, false);
          renderCandidateStatus();
        } else if (!swiping) {
          doBackspace();
        } else {
          deletePreviewRange = null;
          dragStatusText = '';
          renderPaper(false, false);
          renderCandidateStatus();
        }
      };

      btn.addEventListener('pointerup', endDelete);
      btn.addEventListener('pointercancel', endDelete);
      return;
    }

    // Special gesture: Spacebar press-and-drag cursor scrubbing
    if (k.id === 'space') {
      let down = false;
      let scrubbing = false;
      let startX = 0;
      let lastX = 0;
      let rem = 0;
      let scrubTimer = null;

      btn.addEventListener('pointerdown', (e) => {
        soundEngine.unlock();
        down = true;
        scrubbing = false;
        startX = e.clientX;
        lastX = e.clientX;
        rem = 0;
        btn.classList.add('pressed');
        btn.setPointerCapture(e.pointerId);
        scrubTimer = setTimeout(() => {
          if (!down) return;
          scrubbing = true;
          dragStatusText = t('cand_drag_hint');
          renderCandidateStatus();
        }, 260);
      });

      btn.addEventListener('pointermove', (e) => {
        if (!down) return;
        if (!scrubbing && Math.abs(e.clientX - startX) > 12) {
          scrubbing = true;
          clearTimeout(scrubTimer);
        }
        if (!scrubbing) return;
        const dx = e.clientX - lastX;
        lastX = e.clientX;
        rem += dx;
        const steps = Math.trunc(rem / 16);
        if (steps !== 0) {
          rem -= steps * 16;
          const next = Math.max(0, Math.min(text.length, cursor + steps));
          if (next !== cursor) {
            cursor = next;
            struckIndex = -1;
            dragStatusText = steps < 0 ? `← ${cursor}` : `${cursor} →`;
            soundEngine.tick();
            const ch = text[Math.max(0, cursor - 1)] || '';
            if (ball3d) { ball3d.aimForCursor(ch); ensureLoop(); }
            renderPaper(true, false);
            renderCandidateStatus();
          }
        }
      });

      const endSpace = (e) => {
        if (!down) return;
        down = false;
        clearTimeout(scrubTimer);
        btn.classList.remove('pressed');
        try { btn.releasePointerCapture(e.pointerId); } catch (_) {}
        if (scrubbing) {
          dragStatusText = '';
          renderCandidateStatus();
        } else {
          insertChar(' ');
        }
      };

      btn.addEventListener('pointerup', endSpace);
      btn.addEventListener('pointercancel', endSpace);
      return;
    }

    // Function & page keys
    if (k.id === 'shift') {
      btn.addEventListener('click', handleShiftTap);
      return;
    }
    if (k.id === 'numbers' || k.id === 'symbols' || k.id === 'letters') {
      btn.addEventListener('click', () => switchPage(k.id));
      return;
    }
    if (k.id === 'return') {
      btn.addEventListener('click', doReturn);
      return;
    }

    // Printable keys with R20 Key Preview + R28 Hold-for-Symbols!
    let down = false;
    let holdTriggered = false;
    let holdTimer = null;

    btn.addEventListener('pointerdown', (e) => {
      soundEngine.unlock();
      down = true;
      holdTriggered = false;
      btn.classList.add('pressed');
      btn.setPointerCapture(e.pointerId);
      showPreview(btn, k.label);

      if (k.hint) {
        holdTimer = setTimeout(() => {
          if (!down) return;
          holdTriggered = true;
          showPreview(btn, k.hint);
          soundEngine.tick();
        }, 320);
      }
    });

    const endKey = (e, cancelled = false) => {
      if (!down) return;
      down = false;
      clearTimeout(holdTimer);
      btn.classList.remove('pressed');
      hidePreview();
      try { btn.releasePointerCapture(e.pointerId); } catch (_) {}
      if (cancelled) return;
      if (holdTriggered && k.hint) {
        insertChar(k.hint, { fromHold: true });
      } else {
        insertChar(k.id);
      }
    };

    btn.addEventListener('pointerup', (e) => endKey(e, false));
    btn.addEventListener('pointercancel', (e) => endKey(e, true));
  }

  // Draggable Typeball cursor control (1:1 MechanicalKeyboardView + R48 glass pane)
  let dragStartX = 0;
  let dragStartFraction = 0;
  let dragLastX = 0;
  let dragRemainder = 0;
  let dragInitialCursor = 0;

  function onBallDown(e) {
    soundEngine.unlock();
    dragging = true;
    move = null;
    dragStartX = e.clientX;
    dragLastX = e.clientX;
    dragRemainder = 0;
    dragStartFraction = fraction;
    dragInitialCursor = cursor;
    dragStatusText = t('cand_drag_hint');
    renderCandidateStatus();
    ballHandle.classList.add('dragging');
    ballHandle.setPointerCapture(e.pointerId);
  }

  function onBallMove(e) {
    if (!dragging) return;
    const dx = e.clientX - dragLastX;
    dragLastX = e.clientX;

    const track = Math.max(1, bayWidth - 2 * PANE_HALF_WIDTH * unit);
    const stepPx = Math.max(14, track / CARRIAGE_COLUMNS);
    dragRemainder += dx;
    const steps = Math.trunc(dragRemainder / stepPx);
    if (steps !== 0) {
      dragRemainder -= steps * stepPx;
      const nextCursor = Math.max(0, Math.min(text.length, cursor + steps));
      if (nextCursor !== cursor) {
        cursor = nextCursor;
        struckIndex = -1;
        const delta = cursor - dragInitialCursor;
        dragStatusText = delta < 0 ? `← ${Math.abs(delta)}` : delta > 0 ? `${delta} →` : t('cand_drag_hint');
        soundEngine.tick();
        const previewChar = text[Math.max(0, cursor - 1)] || '';
        if (ball3d) {
          ball3d.aimForCursor(previewChar);
          ensureLoop();
        }
        renderPaper(false, false);
        renderCandidateStatus();
      }
    }

    // Carriage & sliding glass window track finger 1:1 with hard stops at ends (R48)
    fraction = Math.min(1, Math.max(0, dragStartFraction + (e.clientX - dragStartX) / track));
    applyCarriagePosition(fraction);
  }

  function onBallUp(e) {
    if (!dragging) return;
    dragging = false;
    dragStatusText = '';
    ballHandle.classList.remove('dragging');
    try { ballHandle.releasePointerCapture(e.pointerId); } catch (_) {}
    followCaret(caretFraction(), true, false);
    renderCandidateStatus();
  }

  ballHandle.addEventListener('pointerdown', onBallDown);
  ballHandle.addEventListener('pointermove', onBallMove);
  ballHandle.addEventListener('pointerup', onBallUp);
  ballHandle.addEventListener('pointercancel', onBallUp);

  // Workbench toolbar toggles (Theme, Loupe, Mechanical Sound, Reset)
  const demoThemeBtns = document.querySelectorAll('[data-demo-theme]');
  demoThemeBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const theme = btn.getAttribute('data-demo-theme');
      demoThemeBtns.forEach((b) => b.classList.toggle('active', b === btn));
      if (workbench) workbench.setAttribute('data-theme', theme);
    });
  });

  const loupeToggle = document.getElementById('loupeToggle');
  if (loupeToggle) {
    loupeToggle.addEventListener('click', () => {
      const next = !loupeToggle.classList.contains('active');
      loupeToggle.classList.toggle('active', next);
      loupeToggle.setAttribute('aria-pressed', String(next));
      glassPane.setVisible(next);
      if (ball3d) ball3d.setShowsLoupe(next);
    });
  }

  const soundToggle = document.getElementById('soundToggle');
  if (soundToggle) {
    soundToggle.addEventListener('click', () => {
      const next = !soundToggle.classList.contains('active');
      soundToggle.classList.toggle('active', next);
      soundToggle.setAttribute('aria-pressed', String(next));
      soundEngine.setEnabled(next);
    });
  }

  if (paperReset) {
    paperReset.addEventListener('click', () => {
      soundEngine.unlock();
      text = INITIAL_TEXT;
      cursor = text.length;
      struckIndex = -1;
      undoState = null;
      page = 'letters';
      shift = 'off';
      renderKeybed();
      syncWheel(true);
      if (ball3d) {
        ball3d.select('1', { duration: SelectricMotion.spinDuration, strike: true, caseFallback: true });
        ensureLoop();
      }
      renderPaper(true, false);
      renderCandidateStatus();
    });
  }

  // Physical keyboard support (auto-switches wheel for case/digits/symbols!)
  window.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
    if (e.key === 'ArrowLeft') {
      if (cursor > 0) {
        cursor -= 1;
        struckIndex = -1;
        soundEngine.tick();
        const ch = text[Math.max(0, cursor - 1)] || '';
        if (ball3d) { ball3d.aimForCursor(ch); ensureLoop(); }
        renderPaper(true, false);
      }
    } else if (e.key === 'ArrowRight') {
      if (cursor < text.length) {
        cursor += 1;
        struckIndex = -1;
        soundEngine.tick();
        const ch = text[Math.max(0, cursor - 1)] || '';
        if (ball3d) { ball3d.aimForCursor(ch); ensureLoop(); }
        renderPaper(true, false);
      }
    } else if (e.key === 'Backspace' && document.activeElement === document.body) {
      e.preventDefault();
      doBackspace();
    } else if (e.key === 'Enter' && document.activeElement === document.body) {
      e.preventDefault();
      doReturn();
    } else if (e.key.length === 1 && document.activeElement === document.body) {
      if (e.key === ' ') e.preventDefault();
      const isUpper = e.key >= 'A' && e.key <= 'Z';
      const isLower = e.key >= 'a' && e.key <= 'z';
      if (isUpper && (page !== 'letters' || shift === 'off')) {
        page = 'letters';
        shift = 'oneShot';
        renderKeybed();
        syncWheel(false);
      } else if (isLower && (page !== 'letters' || shift !== 'off')) {
        page = 'letters';
        shift = 'off';
        renderKeybed();
        syncWheel(false);
      }
      insertChar(e.key, { fromHold: !isUpper && !isLower });
    }
  });

  // Boot Three.js 4-wheel R48–R51 Typeball3D
  if (ballCanvas) {
    try {
      const instance = new Typeball3D(ballCanvas, lensEdgeCanvas, '/assets/selectric', updateRibbon);
      instance.load().then(() => {
        ball3d = instance;
        ballHandle.classList.add('webgl-ready');
        layoutBay();
        syncWheel(false);
        const currentChar = text[Math.max(0, cursor - 1)] || 't';
        ball3d.select(currentChar, { duration: 0, strike: false, inkOnArrival: true, caseFallback: true });
      }).catch((err) => {
        console.warn('Typeball 3D fallback to static image:', err);
      });
    } catch (err) {
      console.warn('WebGL unavailable, fallback to static image:', err);
    }
  }

  window.addEventListener('resize', layoutBay);
  applyLang(lang);
  renderKeybed();
  updateWheelReadout();
  layoutBay();
  renderPaper(false, false);
  renderCandidateStatus();
})();
