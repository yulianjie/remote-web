// remote-web 移动端控制台:悬浮工具栏 + 连接态覆盖层
// 设计基调:Claude 暖陶土(clay)+ 奶油色,而非通用的霓虹终端;强调用 ember 仅留给"中断"。
// 全程 try/catch,不参与 xterm 初始化,确保不阻断渲染。
(function () {
  "use strict";

  // ---------- 设计令牌 + 样式(一次性注入)----------
  function injectStyle() {
    if (document.getElementById("cc-style")) return;
    var s = document.createElement("style");
    s.id = "cc-style";
    s.textContent = [
      ":root{",
      "--cc-ink:#0B0E14;--cc-slate:#151A24;--cc-raise:#1D2430;--cc-hair:#2A3140;",
      "--cc-clay:#D97757;--cc-ember:#E0574D;--cc-cream:#ECE7DE;--cc-mute:#8A93A3;",
      "--cc-mono:ui-monospace,SFMono-Regular,'SF Mono',Menlo,Consolas,monospace;",
      "--cc-ui:-apple-system,system-ui,'PingFang SC','Microsoft YaHei',sans-serif;}",

      // 让终端选区/滚动条也统一到暖色系
      ".xterm-viewport::-webkit-scrollbar{width:8px;height:8px}",
      ".xterm-viewport::-webkit-scrollbar-thumb{background:#26303f;border-radius:8px}",
      ".xterm-viewport::-webkit-scrollbar-thumb:hover{background:#324056}",

      // ---- 底部工具栏 ----
      "#cc-bar{position:fixed;left:0;right:0;bottom:0;z-index:2147483646;",
      "display:flex;align-items:stretch;gap:6px;",
      "padding:7px 8px calc(7px + env(safe-area-inset-bottom,0px));box-sizing:border-box;",
      "background:linear-gradient(180deg,rgba(21,26,36,.90),rgba(11,14,20,.97));",
      "backdrop-filter:blur(10px);-webkit-backdrop-filter:blur(10px);",
      "border-top:1px solid var(--cc-hair);",
      "overflow-x:auto;overflow-y:hidden;-webkit-overflow-scrolling:touch;",
      "font-family:var(--cc-ui);scrollbar-width:none}",
      "#cc-bar::-webkit-scrollbar{display:none}",

      ".cc-btn{flex:0 0 auto;display:inline-flex;align-items:center;justify-content:center;",
      "gap:6px;min-width:46px;height:42px;padding:0 13px;",
      "border:1px solid var(--cc-hair);border-radius:11px;background:var(--cc-raise);",
      "color:var(--cc-cream);font-size:14px;font-weight:500;line-height:1;white-space:nowrap;",
      "font-family:var(--cc-ui);cursor:pointer;user-select:none;",
      "touch-action:manipulation;-webkit-tap-highlight-color:transparent;",
      "transition:transform .08s ease,background .12s ease,border-color .12s ease}",
      ".cc-btn:active{transform:translateY(1px) scale(.97);background:#242d3b}",
      ".cc-btn:focus-visible{outline:2px solid var(--cc-clay);outline-offset:2px}",
      ".cc-btn .cc-g{font-family:var(--cc-mono);font-size:15px;opacity:.95}",

      // Ctrl+C:唯一的 ember —— 语义是"中断"
      ".cc-btn--stop{background:rgba(224,87,77,.12);border-color:rgba(224,87,77,.5);color:#FFB3AD;",
      "font-family:var(--cc-mono);font-weight:600;letter-spacing:.3px}",
      ".cc-btn--stop:active{background:rgba(224,87,77,.22)}",
      // 新建会话:一抹 clay 主色暗示
      ".cc-btn--new{border-color:rgba(217,119,87,.45);color:#F0C4B0}",
      ".cc-btn--new .cc-g{color:var(--cc-clay)}",

      ".cc-sep{flex:0 0 auto;align-self:center;width:1px;height:22px;background:var(--cc-hair);margin:0 2px}",

      ".cc-hide{flex:0 0 auto;width:42px;height:42px;border-radius:11px;",
      "border:1px solid var(--cc-hair);background:transparent;color:var(--cc-mute);",
      "font-size:20px;cursor:pointer;-webkit-tap-highlight-color:transparent}",
      ".cc-hide:active{background:#1b2230}",

      // ---- 唤起 FAB(clay)----
      "#cc-fab{position:fixed;right:14px;bottom:calc(46px + env(safe-area-inset-bottom,0px));",
      "z-index:2147483646;width:48px;height:48px;border-radius:24px;",
      "border:1px solid rgba(217,119,87,.6);background:var(--cc-clay);color:#241009;",
      "font-size:20px;display:none;align-items:center;justify-content:center;cursor:pointer;",
      "box-shadow:0 6px 20px rgba(217,119,87,.35);-webkit-tap-highlight-color:transparent}",
      "#cc-fab:active{transform:translateY(1px) scale(.96)}",

      // ---- 连接态覆盖层(签名元素:活的 shell 提示符)----
      "#cc-veil{position:fixed;inset:0;z-index:2147483647;display:none;",
      "align-items:center;justify-content:center;padding:24px;box-sizing:border-box;",
      "background:radial-gradient(120% 80% at 50% 40%,rgba(11,14,20,.82),rgba(11,14,20,.96));",
      "backdrop-filter:blur(3px);-webkit-backdrop-filter:blur(3px);font-family:var(--cc-mono)}",
      "#cc-veil.cc-on{display:flex}",
      ".cc-card{width:min(460px,100%);border:1px solid var(--cc-hair);border-radius:16px;",
      "background:linear-gradient(180deg,#161c27,#10141c);padding:22px 22px 20px;",
      "box-shadow:0 24px 60px rgba(0,0,0,.5)}",
      ".cc-row{display:flex;align-items:center;gap:9px;margin-bottom:14px}",
      ".cc-dot{width:9px;height:9px;border-radius:50%;background:var(--cc-clay);flex:0 0 auto;",
      "animation:cc-pulse 1.6s ease-out infinite}",
      ".cc-tag{font-size:11px;letter-spacing:2.5px;text-transform:uppercase;color:var(--cc-mute)}",
      ".cc-prompt{margin:0;font-size:16px;line-height:1.5;color:var(--cc-cream);",
      "white-space:pre-wrap;word-break:break-word}",
      ".cc-u{color:var(--cc-clay)}.cc-p{color:var(--cc-mute)}",
      ".cc-word{color:var(--cc-cream)}",
      ".cc-cur{display:inline-block;width:.62em;height:1.05em;vertical-align:-2px;",
      "margin-left:2px;background:var(--cc-clay);animation:cc-blink 1.05s steps(1) infinite}",
      ".cc-sub{margin-top:12px;font-family:var(--cc-ui);font-size:13px;color:var(--cc-mute)}",
      ".cc-esc{margin-top:14px;font-family:var(--cc-ui);font-size:12px;color:#5c6577}",
      // 断连态 → ember
      "#cc-veil[data-state='lost'] .cc-card{border-color:rgba(224,87,77,.45)}",
      "#cc-veil[data-state='lost'] .cc-dot{background:var(--cc-ember);animation:cc-pulse-e 1.6s ease-out infinite}",
      "#cc-veil[data-state='lost'] .cc-cur{background:var(--cc-ember)}",
      "#cc-veil[data-state='lost'] .cc-sub{color:#E9938C}",

      "@keyframes cc-blink{0%,49%{opacity:1}50%,100%{opacity:0}}",
      "@keyframes cc-pulse{0%{box-shadow:0 0 0 0 rgba(217,119,87,.5)}70%,100%{box-shadow:0 0 0 8px rgba(217,119,87,0)}}",
      "@keyframes cc-pulse-e{0%{box-shadow:0 0 0 0 rgba(224,87,77,.5)}70%,100%{box-shadow:0 0 0 8px rgba(224,87,77,0)}}",
      "@media (prefers-reduced-motion:reduce){.cc-cur,.cc-dot{animation:none!important}.cc-btn{transition:none}}"
    ].join("");
    (document.head || document.documentElement).appendChild(s);
  }

  // ---------- 向终端发送数据 ----------
  function send(data) {
    try {
      var t = window.term;
      if (t && t._core && t._core.coreService) {
        t._core.coreService.triggerDataEvent(data, true);
        if (t.focus) t.focus();
      }
    } catch (e) {}
  }
  var PREFIX = "\x02"; // tmux 前缀 Ctrl-b
  function tmux(k) { send(PREFIX + k); }

  // ---------- 连接态覆盖层(签名元素)----------
  var veil, veilWord, veilSub, hideVeilTimer;
  function buildVeil() {
    if (veil) return;
    veil = document.createElement("div");
    veil.id = "cc-veil";
    veil.setAttribute("data-state", "connecting");
    veil.innerHTML =
      '<div class="cc-card">' +
        '<div class="cc-row"><span class="cc-dot"></span><span class="cc-tag">Claude&nbsp;Code&nbsp;·&nbsp;Remote</span></div>' +
        '<pre class="cc-prompt"><span class="cc-u">claude@remote</span> <span class="cc-p">~</span> % ' +
          '<span class="cc-word">connecting</span><span class="cc-cur"></span></pre>' +
        '<div class="cc-sub">正在建立安全终端连接…</div>' +
        '<div class="cc-esc">点按任意处可跳过</div>' +
      '</div>';
    veilWord = veil.querySelector(".cc-word");
    veilSub = veil.querySelector(".cc-sub");
    veil.addEventListener("click", function () { hideVeil(); });
    document.body.appendChild(veil);
  }
  function showVeil(state) {
    buildVeil();
    clearTimeout(hideVeilTimer);
    if (state === "lost") {
      veil.setAttribute("data-state", "lost");
      veilWord.textContent = "reconnecting";
      veilSub.textContent = "连接中断,正在自动重连…";
    } else {
      veil.setAttribute("data-state", "connecting");
      veilWord.textContent = "connecting";
      veilSub.textContent = "正在建立安全终端连接…";
    }
    veil.classList.add("cc-on");
  }
  function hideVeil() { if (veil) veil.classList.remove("cc-on"); }

  // 观察 ttyd 的 WebSocket 生命周期来驱动覆盖层(在 ttyd 建立连接前完成打补丁)
  function patchWS() {
    try {
      var WS = window.WebSocket;
      if (!WS || WS.__ccPatched) return;
      var P = function (url, protocols) {
        var ws = protocols !== undefined ? new WS(url, protocols) : new WS(url);
        try {
          if (typeof url === "string" && url.indexOf("/ws") >= 0) {
            ws.addEventListener("open", function () { hideVeil(); });
            ws.addEventListener("close", function () { showVeil("lost"); });
          }
        } catch (e) {}
        return ws;
      };
      P.prototype = WS.prototype;
      P.CONNECTING = WS.CONNECTING; P.OPEN = WS.OPEN;
      P.CLOSING = WS.CLOSING; P.CLOSED = WS.CLOSED;
      P.__ccPatched = true;
      window.WebSocket = P;
    } catch (e) {}
  }

  // ---------- 底部工具栏 ----------
  // 让出底部空间:缩掉终端容器高度再触发 ttyd 的 fit,tmux 底栏不再被遮挡。
  var TC;
  function refit() { try { window.dispatchEvent(new Event("resize")); } catch (e) {} }
  function reserve(px) {
    if (!TC) TC = document.getElementById("terminal-container");
    if (!TC) return;
    TC.style.height = px > 0 ? "calc(100% - " + px + "px)" : "100%";
    refit();
    setTimeout(refit, 60);
  }

  function mountBar() {
    try {
      if (document.getElementById("cc-bar")) return;

      // [中断键] | [窗口导航] | [新建]  —— Ctrl+C 置于最左,始终可见
      var groups = [
        [
          ["Ctrl C", function () { send("\x03"); }, "cc-btn--stop"],
          ["Esc", function () { send("\x1b"); }, ""],
          ["⏎", function () { send("\r"); }, ""]
        ],
        [
          ["◀", function () { tmux("p"); }, "", "上一个窗口"],
          ["▶", function () { tmux("n"); }, "", "下一个窗口"],
          ["列表", function () { tmux("w"); }, "", "窗口列表"]
        ],
        [
          ["会话", function () { tmux("c"); }, "cc-btn--new", "新建 Claude 会话", "＋"],
          ["Shell", function () { tmux("C"); }, "cc-btn--new", "新建空 shell", "＋"]
        ]
      ];

      var bar = document.createElement("div");
      bar.id = "cc-bar";
      bar.setAttribute("role", "toolbar");
      bar.setAttribute("aria-label", "终端快捷操作");

      groups.forEach(function (grp, gi) {
        if (gi > 0) {
          var sep = document.createElement("span");
          sep.className = "cc-sep";
          bar.appendChild(sep);
        }
        grp.forEach(function (item) {
          var label = item[0], fn = item[1], cls = item[2] || "";
          var title = item[3], glyph = item[4];
          var b = document.createElement("button");
          b.type = "button";
          b.className = "cc-btn" + (cls ? " " + cls : "");
          if (title) b.setAttribute("aria-label", title);
          if (glyph) {
            b.innerHTML = '<span class="cc-g">' + glyph + "</span>" + label;
          } else if (/^[◀▶⏎]$/.test(label)) {
            b.innerHTML = '<span class="cc-g">' + label + "</span>";
          } else {
            b.textContent = label;
          }
          b.addEventListener("click", function (e) {
            e.preventDefault(); e.stopPropagation(); fn();
          });
          bar.appendChild(b);
        });
      });

      var hide = document.createElement("button");
      hide.type = "button";
      hide.className = "cc-hide";
      hide.setAttribute("aria-label", "收起工具栏");
      hide.textContent = "×";
      hide.addEventListener("click", function (e) {
        e.preventDefault();
        bar.style.display = "none";
        fab.style.display = "flex";
        reserve(0); // FAB 纯悬浮,终端用满高度(FAB 上移到 tmux 底栏之上)
      });
      bar.appendChild(hide);

      var fab = document.createElement("button");
      fab.type = "button";
      fab.id = "cc-fab";
      fab.setAttribute("aria-label", "展开工具栏");
      fab.textContent = "⌨";
      fab.addEventListener("click", function (e) {
        e.preventDefault();
        bar.style.display = "flex";
        fab.style.display = "none";
        reserve(bar.offsetHeight || 56);
      });

      document.body.appendChild(bar);
      document.body.appendChild(fab);

      reserve(bar.offsetHeight || 56);
      window.addEventListener("resize", function () {
        // 仅展开态需要让出工具栏高度;收起态 FAB 悬浮,终端保持满高
        if (bar.style.display === "none") return;
        var want = "calc(100% - " + (bar.offsetHeight || 56) + "px)";
        if (TC && TC.style.height !== want) TC.style.height = want;
      });
    } catch (e) {}
  }

  // ---------- 启动 ----------
  injectStyle();
  buildVeil();
  showVeil("connecting");
  patchWS();
  // 兜底:即使没能捕获到 WS 事件,连接建立后也不会一直挡着
  hideVeilTimer = setTimeout(hideVeil, 8000);

  if (document.readyState === "complete") {
    setTimeout(mountBar, 700);
  } else {
    window.addEventListener("load", function () { setTimeout(mountBar, 700); });
  }
})();
