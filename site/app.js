import { Typeball3D, SelectricMotion, CAMERA_SPAN, ELEMENT_RADIUS } from '/typeball-3d.js';

(function () {
  const I18N = {
    zh: {
      nav_demo: '交互体验',
      nav_features: '特色功能',
      nav_screens: '界面预览',
      nav_privacy: '隐私',
      nav_support: '支持',
      hero_eyebrow: 'iOS & Android · 离线机械字球输入法',
      hero_title: '每一次击键，<br>都是一次<span class="accent">机械敲击</span>',
      hero_lead: '灵感源自经典的 IBM Selectric 球式打字机。按下按键，字球旋转到对应字母、向前敲击、再右移一格；按住字球左右拖拽，就能顺滑精准地移动光标。',
      cta_ios: 'iOS · App Store 即将上线',
      cta_android: '下载 Android APK',
      hero_meta: '完全离线 · 不上传输入内容 · 最低支持 iOS 16 / Android 8.0 (arm64-v8a)',
      hero_video_caption: '实机渲染 · 字球旋转与敲击过程',
      demo_kicker: 'LIVE DEMO',
      demo_title: '亲手试试：敲击字球，拖拽移动光标',
      demo_desc: '点击下方键帽触发字球旋转敲击，或者直接按住金属字球左右拖动，感受 1:1 的精准光标定位。',
      demo_paper_label: '稿纸 · 实时输入',
      demo_drag_left: '← 拖向左',
      demo_drag_right: '拖向右 →',
      demo_tip: '提示：按住上方球形字头左右拖拽可移动光标，也可以直接点击按键或使用实体键盘输入。',
      key_space: '空格',
      key_backspace: '⌫ 删除',
      key_reset: '重置',
      feat_kicker: 'MECHANICS & CRAFT',
      feat_title: '不止复古造型，更是日常主力输入法',
      f1_title: '球形字头敲击动画',
      f1_desc: '由 Blender 精心建模与烘焙的金属字球。每敲击一个按键，字球迅速旋转至对应字符，完成敲击动作并随输入节奏右移。',
      f2_title: '拖拽字球移动光标',
      f2_desc: '除了按住空格滑动，你还可以直接拖拽球形字头左右滑动，配合放大镜视野，在手机小屏幕上也能精确落点光标。',
      f3_title: '中文拼音与英文混输',
      f3_desc: '内置 librime 引擎与裁剪优化的万象词库。支持拼写容错（如 zhogn）、独立开关模糊音，中文模式下也能直接输入英文词。',
      f4_title: '英文纠错与一键撤回',
      f4_desc: '按空格时自动修正有把握的拼写错误；紧接着按下退格键即可立刻恢复原词，不打断你的打字心流。',
      f5_title: '机械声音、震动与手势',
      f5_desc: '真实采样的机械按键音、触感震动与按键预览均可单独开关。支持长按字母出符号、按住退格左滑删整词。',
      f6_title: '完全离线，严守隐私',
      f6_desc: '输入内容永不上传。Android 版无联网权限；iOS「完全访问」仅用于跨 App 声音、同步设置与一键粘贴，不开也能正常打字。',
      scr_kicker: 'APPEARANCE',
      scr_title: '浅色象牙白与深色石墨黑',
      theme_light: '浅色',
      theme_dark: '深色',
      dl_title: '把机械打字机装进口袋',
      dl_desc: '支持 iOS 16+（iPhone）与 Android 8.0+（arm64-v8a）。无广告、不联网、不收集你的任何输入数据。',
      dl_ios: 'iOS · App Store 即将上线（查看说明）',
      dl_android: 'Android · 前往 GitHub 下载 APK',
      dl_note: '提示：Android 安装包通过 GitHub Releases 直接发布，安装时需允许浏览器/文件管理器安装未知来源应用，随后在系统输入法设置中启用并切换为 Typeball。',
      footer_copy: '离线机械字球输入法'
    },
    en: {
      nav_demo: 'Try It',
      nav_features: 'Features',
      nav_screens: 'Screenshots',
      nav_privacy: 'Privacy',
      nav_support: 'Support',
      hero_eyebrow: 'iOS & Android · Offline Mechanical Typeball Keyboard',
      hero_title: 'Every keystroke,<br>a <span class="accent">mechanical strike</span>',
      hero_lead: 'Inspired by the classic IBM Selectric typewriter. Tap a key and the metal typeball spins to the glyph, strikes the paper, and steps right. Drag the typeball left or right to glide the cursor with precision.',
      cta_ios: 'iOS · Coming to App Store',
      cta_android: 'Download Android APK',
      hero_meta: '100% offline · Nothing uploaded · Requires iOS 16+ / Android 8.0+ (arm64-v8a)',
      hero_video_caption: 'Live render · Typeball rotation & strike mechanics',
      demo_kicker: 'LIVE DEMO',
      demo_title: 'Try it yourself: strike keys & drag the typeball',
      demo_desc: 'Tap the keys below to spin and strike the typeball, or drag the sphere left and right to move the cursor 1:1.',
      demo_paper_label: 'PAPER · LIVE INPUT',
      demo_drag_left: '← Drag left',
      demo_drag_right: 'Drag right →',
      demo_tip: 'Tip: drag the sphere horizontally to reposition the cursor, or tap keys / use your physical keyboard.',
      key_space: 'Space',
      key_backspace: '⌫ Delete',
      key_reset: 'Reset',
      feat_kicker: 'MECHANICS & CRAFT',
      feat_title: 'Tactile craft built for everyday typing',
      f1_title: 'Typeball strike animation',
      f1_desc: 'Modeled and baked in Blender. On every keypress, the metallic typeball rotates to the target character, strikes forward, and advances one column.',
      f2_title: 'Drag the ball to move cursor',
      f2_desc: 'Beyond spacebar scrubbing, drag the typeball itself horizontally with a moving magnifier loupe for surgical cursor placement.',
      f3_title: 'Chinese Pinyin & English mix',
      f3_desc: 'Powered by librime and a curated Wanxiang dictionary with typo tolerance, optional fuzzy pinyin rules, and direct English words in Chinese mode.',
      f4_title: 'Auto-correct with instant undo',
      f4_desc: 'Confident typos are fixed on Space; tap Backspace immediately to restore your original word without breaking flow.',
      f5_title: 'Mechanical sound & gestures',
      f5_desc: 'Real key samples, haptics, and key previews can each be toggled independently. Hold letters for symbols, swipe left from Backspace to delete words.',
      f6_title: 'Offline-first privacy',
      f6_desc: 'Typed text is never uploaded. Android requests zero internet permission. On iOS, Full Access is optional and only enables sounds, synced settings, and paste.',
      scr_kicker: 'APPEARANCE',
      scr_title: 'Ivory Light & Graphite Dark',
      theme_light: 'Light',
      theme_dark: 'Dark',
      dl_title: 'A mechanical typewriter in your pocket',
      dl_desc: 'Available for iOS 16+ (iPhone) and Android 8.0+ (arm64-v8a). No ads, no tracking, zero cloud collection.',
      dl_ios: 'iOS · Coming to App Store (Details)',
      dl_android: 'Android · Download APK on GitHub',
      dl_note: 'Note: Android APKs are distributed directly via GitHub Releases. Allow installs from your browser or file manager, then enable Typeball in system keyboard settings.',
      footer_copy: 'Offline mechanical typeball keyboard'
    }
  };

  let lang = (navigator.language || 'zh').toLowerCase().startsWith('zh') ? 'zh' : 'en';
  const langToggle = document.getElementById('langToggle');

  function applyLang(next) {
    lang = next;
    document.documentElement.lang = lang === 'zh' ? 'zh-Hans' : 'en';
    const dict = I18N[lang];
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (dict[key] !== undefined) el.innerHTML = dict[key];
    });
    if (langToggle) langToggle.textContent = lang === 'zh' ? 'EN' : '中文';
  }

  if (langToggle) {
    langToggle.addEventListener('click', () => applyLang(lang === 'zh' ? 'en' : 'zh'));
  }
  applyLang(lang);

  // Screenshot theme toggle
  const segBtns = document.querySelectorAll('.seg-btn');
  const shotIos = document.getElementById('shotIos');
  const shotAndroid = document.getElementById('shotAndroid');
  segBtns.forEach((btn) => {
    btn.addEventListener('click', () => {
      const theme = btn.getAttribute('data-theme-preview');
      segBtns.forEach((b) => b.classList.toggle('active', b === btn));
      if (shotIos) shotIos.src = `/assets/ios-typing-${theme}.webp`;
      if (shotAndroid) shotAndroid.src = `/assets/android-typing-${theme}.webp`;
    });
  });

  // Interactive Typeball & Cursor Demo
  // Interactive Typeball & Cursor Demo (1:1 SelectricKeybedView + MechanicalKeyboardView)
  const paperLine = document.getElementById('paperLine');
  const cursorReadout = document.getElementById('cursorReadout');
  const carriageRail = document.getElementById('carriageRail');
  const ballHandle = document.getElementById('ballHandle');
  const carriageRibbon = document.getElementById('carriageRibbon');
  const elementSlot = document.getElementById('elementSlot');
  const ballCanvas = document.getElementById('ballCanvas');
  const loupeCanvas = document.getElementById('loupeCanvas');

  if (!paperLine || !ballHandle || !carriageRail || !elementSlot) return;

  const INITIAL_TEXT = 'TYPEBALL 1961';
  let text = INITIAL_TEXT;
  let cursor = text.length;
  let struckIndex = -1;

  // Carriage & animation loop state (matches SelectricKeybedView.swift)
  let unit = 1;
  let bayWidth = 368;
  let bayHeight = 56;
  let fraction = 1;
  let move = null; // { from, to, start }
  let dragging = false;
  let rafId = 0;

  let ball3d = null;

  function applyCarriagePosition(f) {
    const clamped = Math.min(1, Math.max(0, f));
    const d = 56 * unit;
    const margin = 58 * unit;
    const centerX = margin + (bayWidth - 2 * margin) * clamped;
    const left = centerX - d;
    const top = bayHeight - d;
    ballHandle.style.transform = `translate3d(${left}px, ${top}px, 0)`;
  }

  function layoutBay() {
    const rect = carriageRail.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return;
    bayWidth = rect.width;
    bayHeight = rect.height;
    unit = Math.min(bayHeight / 56, bayWidth / 368);

    const d = 56 * unit;
    ballHandle.style.width = `${2 * d}px`;
    ballHandle.style.height = `${d}px`;

    // Matches SelectricKeybedView.layoutSubviews()
    const elemSide = ELEMENT_RADIUS * CAMERA_SPAN * unit;
    const elemWidth = 62 * unit;
    const elemLeft = 56 * unit - elemWidth / 2;
    const elemTop = 29.94 * unit - elemSide / 2;
    elementSlot.style.left = `${elemLeft}px`;
    elementSlot.style.top = `${elemTop}px`;
    elementSlot.style.width = `${elemWidth}px`;
    elementSlot.style.height = `${elemSide}px`;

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

      if (ball3d) {
        if (ball3d.advance(now)) active = true;
      }

      if (move && !dragging) {
        const duration = Math.min(0.38, 0.105 + 0.275 * Math.abs(move.to - move.from));
        const t = (now - move.start) / duration;
        if (t >= 0) {
          fraction = move.from + (move.to - move.from) * SelectricMotion.carriage(t);
          if (t >= 1) {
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

  function caretFraction() {
    return text.length === 0 ? 0.5 : cursor / text.length;
  }

  // Real Three.js port of SelectricElement.swift (Pass 1 + Pass 2 Optical Loupe + LoupeMountView)
  if (ballCanvas) {
    try {
      const instance = new Typeball3D(ballCanvas, loupeCanvas, '/assets/selectric', updateRibbon);
      instance.load().then(() => {
        ball3d = instance;
        ballHandle.classList.add('webgl-ready');
        layoutBay();
        const currentChar = text[Math.max(0, cursor - 1)] || 'T';
        ball3d.select(currentChar, { duration: 0, strike: false, inkOnArrival: true });
      }).catch((err) => {
        console.warn('Typeball 3D fallback to static image:', err);
      });
    } catch (err) {
      console.warn('WebGL unavailable, fallback to static image:', err);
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
        span.className = 'char-cell' + (i === struckIndex ? ' struck' : '');
        span.textContent = text[i];
        paperLine.appendChild(span);
      }
    }
    if (cursorReadout) {
      cursorReadout.textContent = `COL ${cursor} / ${text.length}`;
    }
    if (!dragging) {
      followCaret(caretFraction(), animatedCarriage, isFeed);
    }
  }

  function typeChar(raw) {
    const ch = raw.toUpperCase();
    if (text.length >= 24) return;
    text = text.slice(0, cursor) + ch + text.slice(cursor);
    struckIndex = cursor;
    cursor += 1;
    if (ball3d) {
      ball3d.select(ch, { duration: SelectricMotion.spinDuration, strike: true });
      ensureLoop();
    }
    renderPaper(true, true);
  }

  function backspace() {
    if (cursor === 0) return;
    text = text.slice(0, cursor - 1) + text.slice(cursor);
    cursor -= 1;
    struckIndex = -1;
    const prev = text[Math.max(0, cursor - 1)] || 'T';
    if (ball3d) {
      ball3d.backspace(prev);
      ensureLoop();
    }
    renderPaper(true, false);
  }

  document.querySelectorAll('.mkey').forEach((btn) => {
    btn.addEventListener('click', () => {
      const key = btn.getAttribute('data-key');
      if (key === 'BACKSPACE') backspace();
      else if (key === 'RESET') {
        text = INITIAL_TEXT;
        cursor = text.length;
        struckIndex = -1;
        if (ball3d) {
          ball3d.select('1', { duration: SelectricMotion.spinDuration, strike: true });
          ensureLoop();
        }
        renderPaper(true, false);
      } else {
        typeChar(key);
      }
    });
  });

  // Draggable Typeball cursor control (1:1 MechanicalKeyboardView.swift)
  let startX = 0;
  let startFraction = 0;
  let lastCursorX = 0;
  let cursorRemainder = 0;

  function onPointerDown(e) {
    dragging = true;
    move = null;
    startX = e.clientX;
    lastCursorX = e.clientX;
    cursorRemainder = 0;
    startFraction = fraction;
    ballHandle.classList.add('dragging');
    ballHandle.setPointerCapture(e.pointerId);
  }

  function onPointerMove(e) {
    if (!dragging) return;
    const dx = e.clientX - lastCursorX;
    lastCursorX = e.clientX;

    const track = Math.max(1, bayWidth - 2 * 58 * unit);
    const stepPx = Math.max(12, track / Math.max(1, text.length));
    cursorRemainder += dx;
    const steps = Math.round(cursorRemainder / stepPx);
    if (steps !== 0) {
      cursorRemainder -= steps * stepPx;
      const nextCursor = Math.max(0, Math.min(text.length, cursor + steps));
      if (nextCursor !== cursor) {
        cursor = nextCursor;
        struckIndex = -1;
        const previewChar = text[Math.max(0, cursor - 1)] || 'T';
        if (ball3d) {
          ball3d.aimForCursor(previewChar);
          ensureLoop();
        }
        renderPaperOnly();
      }
    }

    // Carriage tracks finger 1:1 along the chrome rails while dragging
    fraction = Math.min(1, Math.max(0, startFraction + (e.clientX - startX) / track));
    applyCarriagePosition(fraction);
  }

  function renderPaperOnly() {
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
        span.className = 'char-cell';
        span.textContent = text[i];
        paperLine.appendChild(span);
      }
    }
    if (cursorReadout) cursorReadout.textContent = `COL ${cursor} / ${text.length}`;
  }

  function onPointerUp(e) {
    if (!dragging) return;
    dragging = false;
    ballHandle.classList.remove('dragging');
    try { ballHandle.releasePointerCapture(e.pointerId); } catch (_) {}
    // Smoothly settle carriage to exact caret fraction (matches liftStroke)
    followCaret(caretFraction(), true, false);
  }

  ballHandle.addEventListener('pointerdown', onPointerDown);
  ballHandle.addEventListener('pointermove', onPointerMove);
  ballHandle.addEventListener('pointerup', onPointerUp);
  ballHandle.addEventListener('pointercancel', onPointerUp);

  window.addEventListener('keydown', (e) => {
    if (e.metaKey || e.ctrlKey || e.altKey) return;
    if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'TEXTAREA')) return;
    if (e.key === 'ArrowLeft') {
      if (cursor > 0) {
        cursor -= 1;
        struckIndex = -1;
        const ch = text[Math.max(0, cursor - 1)] || 'T';
        if (ball3d) { ball3d.aimForCursor(ch); ensureLoop(); }
        renderPaper(true, false);
      }
    } else if (e.key === 'ArrowRight') {
      if (cursor < text.length) {
        cursor += 1;
        struckIndex = -1;
        const ch = text[Math.max(0, cursor - 1)] || 'T';
        if (ball3d) { ball3d.aimForCursor(ch); ensureLoop(); }
        renderPaper(true, false);
      }
    } else if (e.key === 'Backspace' && document.activeElement === document.body) {
      e.preventDefault();
      backspace();
    } else if (e.key.length === 1 && /^[a-zA-Z0-9 !.,?'-]$/.test(e.key) && document.activeElement === document.body) {
      typeChar(e.key);
    }
  });

  window.addEventListener('resize', layoutBay);
  layoutBay();
  renderPaper(false, false);
})();
