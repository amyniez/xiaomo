/* 小墨 · 桌面宠物前端
 * 状态机：idle / typing / tea / sleep
 * 桌面版由 Rust 侧推送全局键鼠事件，浏览器中退化为页面内事件。
 */
(() => {
  const T = window.__TAURI__ || null;
  const invoke = T ? T.core.invoke : null;
  const appWindow = T ? T.window.getCurrentWindow() : null;

  const leanEl = document.getElementById("lean");
  const frames = [document.getElementById("f0"), document.getElementById("f1")];
  const keysLayer = document.getElementById("keys");
  const zzzLayer = document.getElementById("zzz");

  const THEME = {
    day: {
      idle: "assets/day/idle.png",
      typing: "assets/day/typing.png",
      typing_l: "assets/day/typing_l.png",
      typing_r: "assets/day/typing_r.png",
      tea: "assets/day/tea.png",
      sleep: "assets/day/sleep.png",
    },
    night: {
      idle: "assets/night/idle.png",
      typing: "assets/night/typing.png",
      typing_l: "assets/night/typing_l.png",
      typing_r: "assets/night/typing_r.png",
      tea: "assets/night/tea.png",
      sleep: "assets/night/sleep.png",
      lamp: "assets/night/lamp.png",
    },
  };

  // 画面键盘在 1400x1250 画布里的位置
  const KB = { left: 566, right: 734, top: 487, bottom: 578, w: 1400, h: 1250 };

  // 每个键在键盘上的横向比例(0-1)与行号(0=数字行 4=空格行)
  const KEYGEO = {
    1: [0.03, 0], 2: [0.12, 0], 3: [0.21, 0], 4: [0.3, 0], 5: [0.39, 0],
    6: [0.48, 0], 7: [0.57, 0], 8: [0.66, 0], 9: [0.75, 0], 0: [0.84, 0], "-": [0.92, 0],
    Q: [0.04, 1], W: [0.13, 1], E: [0.22, 1], R: [0.31, 1], T: [0.4, 1],
    Y: [0.5, 1], U: [0.59, 1], I: [0.68, 1], O: [0.77, 1], P: [0.86, 1],
    A: [0.08, 2], S: [0.17, 2], D: [0.26, 2], F: [0.35, 2], G: [0.44, 2],
    H: [0.53, 2], J: [0.62, 2], K: [0.71, 2], L: [0.8, 2], ";": [0.89, 2], "'": [0.93, 2],
    Z: [0.12, 3], X: [0.21, 3], C: [0.3, 3], V: [0.39, 3], B: [0.48, 3],
    N: [0.57, 3], M: [0.66, 3], ",": [0.75, 3], ".": [0.84, 3], "/": [0.92, 3],
    "␣": [0.45, 4], "↵": [0.86, 4], "⌫": [0.95, 0],
  };

  // 键 → 位置 + 左/中/右分区
  function keyGeoOf(label) {
    const g = KEYGEO[label] || [0.45, 2];
    const nx = g[0];
    const zone = nx < 0.36 ? "l" : nx > 0.62 ? "r" : "c";
    return { label, nx, row: g[1], zone };
  }

  // 7:00-18:00 白天套，18:00-次日 7:00 夜晚套
  const isNightNow = () => {
    const h = new Date().getHours();
    return h >= 18 || h < 7;
  };

  let theme = isNightNow() ? "night" : "day";
  let SRC = THEME[theme];

  const CFG = {
    typingHold: 1100,
    teaAfter: 45000,
    teaGap: 150000,
    teaDuration: 6000,
    sleepAfter: 180000,
    maxKeys: 5,
    zzzEvery: 900,
  };

  let settings = { scale: 1, always_on_top: true, typing_react: true, mouse_follow: true };
  let state = "idle";
  let active = 0;
  let lastInput = Date.now();
  let lastTea = 0;
  let teaDone = false;
  let typingTimer = 0;
  let zzzTimer = 0;

  function preheat(map) {
    Object.values(map).forEach((src) => {
      const img = new Image();
      img.src = src;
    });
  }

  function show(src) {
    const incoming = frames[1 - active];
    if (incoming.getAttribute("src") !== src) incoming.src = src;
    incoming.classList.add("on");
    frames[active].classList.remove("on");
    active = 1 - active;
  }

  // 夜晚：先播一段伸手开灯，再回到灯已亮的待机
  function playLampOn() {
    if (theme !== "night") return;
    setState("lamp");
    window.setTimeout(() => {
      if (state === "lamp") setState("idle");
    }, 3200);
  }

  // 跨过 7:00 / 18:00 边界时换套并重绘当前状态
  function syncTheme() {
    const next = isNightNow() ? "night" : "day";
    if (next === theme) return;
    theme = next;
    SRC = THEME[theme];
    preheat(SRC);
    if (theme === "night") playLampOn();
    else show(SRC[state] || SRC.idle);
  }

  preheat(SRC);
  window.setInterval(syncTheme, 30000);
  if (theme === "night") window.setTimeout(playLampOn, 400);

  function setState(next, frame) {
    if (next === state && (!frame || SRC[frame] === undefined)) return;
    state = next;
    document.body.classList.toggle("typing", next === "typing");
    document.body.classList.toggle("sleeping", next === "sleep");
    show((frame && SRC[frame]) || SRC[next] || SRC.idle);

    if (next === "tea") {
      lastTea = Date.now();
      teaDone = true;
      window.setTimeout(() => {
        if (state === "tea") setState("idle");
      }, CFG.teaDuration);
    }

    if (next === "sleep") startZzz();
    else stopZzz();
  }

  function startZzz() {
    stopZzz();
    const spawn = () => {
      const el = document.createElement("div");
      el.className = "zzz";
      el.textContent = "Z";
      el.style.left = 30 + Math.random() * 6 + "%";
      el.style.top = 16 + Math.random() * 4 + "%";
      el.style.fontSize = 15 + Math.random() * 6 + "px";
      zzzLayer.appendChild(el);
      window.setTimeout(() => el.remove(), 2900);
    };
    spawn();
    zzzTimer = window.setInterval(spawn, CFG.zzzEvery);
  }

  function stopZzz() {
    if (zzzTimer) {
      window.clearInterval(zzzTimer);
      zzzTimer = 0;
    }
    zzzLayer.replaceChildren();
  }

  function spawnKeycap(label, geo) {
    const caps = keysLayer.children;
    if (caps.length >= CFG.maxKeys) caps[0].remove();
    const el = document.createElement("div");
    el.className = "keycap";
    el.textContent = label || "·";
    const stage = document.getElementById("stage").getBoundingClientRect();
    const nx = geo ? geo.nx : 0.45;
    const cx = (KB.left + nx * (KB.right - KB.left)) / KB.w * stage.width;
    el.style.left = Math.max(14, Math.min(stage.width - 14, cx)) + "px";
    el.style.top = (KB.top - 22) / KB.h * stage.height + "px";
    keysLayer.appendChild(el);
    window.setTimeout(() => el.remove(), 880);
  }

  // 画面键盘上被按到的那颗键亮一下
  function spawnGlow(geo) {
    const stage = document.getElementById("stage").getBoundingClientRect();
    const el = document.createElement("div");
    el.className = "keyglow";
    const cx = (KB.left + geo.nx * (KB.right - KB.left)) / KB.w * 100;
    const cy = (KB.top + (geo.row / 4) * (KB.bottom - KB.top)) / KB.h * 100;
    el.style.left = cx + "%";
    el.style.top = cy + "%";
    keysLayer.appendChild(el);
    window.setTimeout(() => el.remove(), 420);
  }

  function noteInput(kind, geo) {
    lastInput = Date.now();
    teaDone = false;
    if (state === "sleep") setState("idle");

    if (kind === "key" && settings.typing_react !== false) {
      const frame = geo && geo.zone !== "c" ? "typing_" + geo.zone : "typing";
      setState("typing", frame);
      window.clearTimeout(typingTimer);
      typingTimer = window.setTimeout(() => {
        if (state === "typing" && Date.now() - lastInput >= CFG.typingHold) setState("idle");
      }, CFG.typingHold + 80);
    }
  }

  function applyMouse(nx) {
    if (settings.mouse_follow === false) {
      leanEl.style.transform = "translateX(0) rotate(0deg)";
      return;
    }
    const clamped = Math.max(-1, Math.min(1, nx || 0));
    leanEl.style.transform = `translateX(${(clamped * 7).toFixed(2)}px) rotate(${(clamped * 1.1).toFixed(2)}deg)`;
  }

  function tick() {
    const idleFor = Date.now() - lastInput;
    if (state === "typing" && idleFor > CFG.typingHold) setState("idle");
    if (state === "idle" && idleFor > CFG.teaAfter && !teaDone && Date.now() - lastTea > CFG.teaGap) {
      setState("tea");
      return;
    }
    if (state !== "sleep" && idleFor > CFG.sleepAfter) setState("sleep");
  }
  window.setInterval(tick, 300);

  /* ---------------- 桌面版：接 Rust 事件 ---------------- */
  if (T) {
    T.event.listen("pet:key", (e) => {
      const payload = e.payload || {};
      const geo = keyGeoOf(payload.label);
      noteInput("key", geo);
      if (settings.keycap !== false) {
        spawnGlow(geo);
        spawnKeycap(payload.label, geo);
      }
    });

    T.event.listen("pet:mouse", (e) => {
      applyMouse((e.payload || {}).nx);
    });

    T.event.listen("settings:changed", (e) => {
      settings = Object.assign(settings, e.payload || {});
      document.body.classList.toggle("paused", false);
    });

    T.event.listen("pet:paused", (e) => {
      document.body.classList.toggle("paused", !!e.payload);
    });

    invoke("get_settings")
      .then((s) => {
        settings = Object.assign(settings, s || {});
      })
      .catch(() => {});

    // 左键拖动窗口
    document.addEventListener("mousedown", (e) => {
      if (e.button !== 0) return;
      document.body.classList.add("dragging");
      appWindow.startDragging().catch(() => {});
    });
    document.addEventListener("mouseup", () => document.body.classList.remove("dragging"));

    // 右键菜单
    document.addEventListener("contextmenu", (e) => {
      e.preventDefault();
      invoke("show_menu", {
        x: Math.round(e.screenX || 0),
        y: Math.round(e.screenY || 0),
      }).catch(() => {});
    });

    // 双击进入设置
    document.addEventListener("dblclick", (e) => {
      e.preventDefault();
      invoke("menu_action", { action: "settings" }).catch(() => {});
    });
  } else {
    /* ---------------- 浏览器预览：页面内事件 ---------------- */
    document.body.classList.add("preview");
    CFG.teaAfter = 14000;
    CFG.sleepAfter = 32000;
    CFG.teaGap = 40000;

    const labelOf = (e) => {
      const k = e.key;
      if (k === " ") return "␣";
      if (k === "Enter") return "↵";
      if (k === "Escape") return "Esc";
      if (k === "Backspace") return "⌫";
      if (k === "Tab") return "⇥";
      if (k.length === 1) return k.toUpperCase();
      return k.replace("Arrow", "");
    };

    document.addEventListener("keydown", (e) => {
      if (e.repeat) return;
      const label = labelOf(e);
      const geo = keyGeoOf(label);
      noteInput("key", geo);
      spawnGlow(geo);
      spawnKeycap(label, geo);
    });

    document.addEventListener("mousemove", (e) => {
      const nx = (e.clientX / window.innerWidth - 0.5) * 2;
      applyMouse(nx);
      if (state === "sleep") {
        lastInput = Date.now();
        setState("idle");
      }
    });

    document.addEventListener("mousedown", () => {
      if (state === "sleep") {
        lastInput = Date.now();
        setState("idle");
      }
    });

    document.addEventListener("contextmenu", (e) => e.preventDefault());
  }
})();
