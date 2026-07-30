// remote-web 移动端控制台：窄屏快捷工具栏。
// 只使用 xterm.js 公共 input API；连接状态交给 ttyd 原生界面处理。
(function () {
  "use strict";

  var toolbarQuery = window.matchMedia("(max-width: 820px)");
  var terminalContainer;
  var bar;
  var fab;
  var moreMenu;
  var moreButton;
  var collapsed = false;
  var toastTimer;

  function logFailure(message, error) {
    if (window.console && console.warn) {
      console.warn("[remote-web] " + message, error || "");
    }
  }

  function injectStyle() {
    if (document.getElementById("cc-style")) return;
    var style = document.createElement("style");
    style.id = "cc-style";
    style.textContent = [
      ":root{",
      "--cc-ink:#0B0E14;--cc-slate:#151A24;--cc-raise:#1D2430;--cc-hair:#2A3140;",
      "--cc-clay:#D97757;--cc-ember:#E0574D;--cc-cream:#ECE7DE;--cc-mute:#9AA3B3;",
      "--cc-mono:ui-monospace,SFMono-Regular,'SF Mono',Menlo,Consolas,monospace;",
      "--cc-ui:-apple-system,system-ui,'PingFang SC','Microsoft YaHei',sans-serif}",
      ".xterm-viewport::-webkit-scrollbar{width:8px;height:8px}",
      ".xterm-viewport::-webkit-scrollbar-thumb{background:#26303f;border-radius:8px}",
      ".xterm-viewport::-webkit-scrollbar-thumb:hover{background:#324056}",

      "#cc-bar{position:fixed;left:0;right:0;bottom:0;z-index:2147483646;",
      "display:none;grid-template-columns:1.25fr repeat(6,minmax(0,1fr));gap:4px;",
      "padding:7px 6px calc(7px + env(safe-area-inset-bottom,0px));box-sizing:border-box;",
      "background:linear-gradient(180deg,rgba(21,26,36,.92),rgba(11,14,20,.98));",
      "backdrop-filter:blur(10px);-webkit-backdrop-filter:blur(10px);",
      "border-top:1px solid var(--cc-hair);font-family:var(--cc-ui)}",
      ".cc-btn{min-width:0;height:44px;padding:0 4px;display:inline-flex;align-items:center;",
      "justify-content:center;border:1px solid var(--cc-hair);border-radius:10px;",
      "background:var(--cc-raise);color:var(--cc-cream);font:500 13px/1 var(--cc-ui);",
      "cursor:pointer;user-select:none;touch-action:manipulation;-webkit-tap-highlight-color:transparent;",
      "transition:transform .08s ease,background .12s ease,border-color .12s ease}",
      ".cc-btn:active{transform:translateY(1px) scale(.97);background:#242d3b}",
      ".cc-btn:focus-visible,#cc-fab:focus-visible{outline:2px solid var(--cc-clay);outline-offset:2px}",
      ".cc-btn .cc-g{font:600 17px/1 var(--cc-mono)}",
      ".cc-btn--stop{background:rgba(224,87,77,.12);border-color:rgba(224,87,77,.52);",
      "color:#FFB3AD;font-family:var(--cc-mono);font-weight:650}",
      ".cc-btn--more[aria-expanded='true']{border-color:rgba(217,119,87,.65);color:#F0C4B0}",

      "#cc-more{position:fixed;right:48px;bottom:calc(62px + env(safe-area-inset-bottom,0px));",
      "z-index:2147483647;display:none;grid-template-columns:1fr;gap:6px;width:min(230px,calc(100vw - 24px));",
      "padding:8px;border:1px solid var(--cc-hair);border-radius:13px;background:#151b26;",
      "box-shadow:0 14px 36px rgba(0,0,0,.45);font-family:var(--cc-ui)}",
      "#cc-more.cc-on{display:grid}",
      "#cc-more .cc-btn{justify-content:flex-start;padding:0 13px;gap:9px;width:100%}",
      "#cc-more .cc-btn .cc-g{color:var(--cc-clay)}",

      "#cc-fab{position:fixed;right:14px;bottom:calc(46px + env(safe-area-inset-bottom,0px));",
      "z-index:2147483646;width:48px;height:48px;border-radius:24px;display:none;",
      "align-items:center;justify-content:center;border:1px solid rgba(217,119,87,.65);",
      "background:var(--cc-clay);color:#241009;font-size:20px;cursor:pointer;",
      "box-shadow:0 6px 20px rgba(217,119,87,.35);-webkit-tap-highlight-color:transparent}",
      "#cc-fab:active{transform:translateY(1px) scale(.96)}",

      "#cc-toast{position:fixed;left:50%;bottom:calc(72px + env(safe-area-inset-bottom,0px));",
      "z-index:2147483647;max-width:calc(100vw - 32px);transform:translate(-50%,8px);",
      "padding:9px 12px;border:1px solid rgba(224,87,77,.55);border-radius:10px;",
      "background:#24191c;color:#ffd0cc;font:13px/1.35 var(--cc-ui);opacity:0;",
      "pointer-events:none;transition:opacity .15s ease,transform .15s ease}",
      "#cc-toast.cc-on{opacity:1;transform:translate(-50%,0)}",
      "@media (prefers-reduced-motion:reduce){.cc-btn,#cc-toast{transition:none!important}}"
    ].join("");
    (document.head || document.documentElement).appendChild(style);
  }

  function getToast() {
    var toast = document.getElementById("cc-toast");
    if (toast) return toast;
    toast = document.createElement("div");
    toast.id = "cc-toast";
    toast.setAttribute("role", "status");
    toast.setAttribute("aria-live", "polite");
    document.body.appendChild(toast);
    return toast;
  }

  function notify(message) {
    var toast = getToast();
    toast.textContent = message;
    toast.classList.add("cc-on");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      toast.classList.remove("cc-on");
    }, 2600);
  }

  function send(data) {
    try {
      var terminal = window.term;
      if (!terminal || typeof terminal.input !== "function") {
        notify("终端尚未就绪，请稍后重试");
        return false;
      }
      terminal.input(data, true);
      if (typeof terminal.focus === "function") terminal.focus();
      return true;
    } catch (error) {
      logFailure("发送终端按键失败", error);
      notify("操作未发送，请检查终端连接");
      return false;
    }
  }

  var PREFIX = "\x02";
  function tmux(key) {
    send(PREFIX + key);
  }

  function refit() {
    try {
      window.dispatchEvent(new Event("resize"));
    } catch (error) {
      logFailure("触发终端自适应失败", error);
    }
  }

  function reserve(px) {
    if (!terminalContainer) {
      terminalContainer = document.getElementById("terminal-container");
    }
    if (!terminalContainer) return;
    var desired = px > 0 ? "calc(100% - " + px + "px)" : "100%";
    if (terminalContainer.style.height === desired) return;
    terminalContainer.style.height = desired;
    refit();
    setTimeout(refit, 60);
  }

  function closeMore(restoreFocus) {
    if (!moreMenu || !moreButton) return;
    moreMenu.classList.remove("cc-on");
    moreButton.setAttribute("aria-expanded", "false");
    if (restoreFocus) moreButton.focus();
  }

  function openMore() {
    if (!moreMenu || !moreButton) return;
    moreMenu.classList.add("cc-on");
    moreButton.setAttribute("aria-expanded", "true");
    var first = moreMenu.querySelector("button");
    if (first) first.focus();
  }

  function toggleMore() {
    if (moreMenu.classList.contains("cc-on")) closeMore(false);
    else openMore();
  }

  function makeButton(label, ariaLabel, action, className, glyph) {
    var button = document.createElement("button");
    button.type = "button";
    button.className = "cc-btn" + (className ? " " + className : "");
    button.setAttribute("aria-label", ariaLabel || label);
    if (glyph) {
      var icon = document.createElement("span");
      icon.className = "cc-g";
      icon.setAttribute("aria-hidden", "true");
      icon.textContent = glyph;
      button.appendChild(icon);
      if (label) button.appendChild(document.createTextNode(label));
    } else {
      button.textContent = label;
    }
    button.addEventListener("click", function (event) {
      event.preventDefault();
      event.stopPropagation();
      action();
    });
    return button;
  }

  function syncLayout() {
    if (!bar || !fab) return;
    closeMore(false);
    if (!toolbarQuery.matches) {
      bar.style.display = "none";
      fab.style.display = "none";
      reserve(0);
      return;
    }
    if (collapsed) {
      bar.style.display = "none";
      fab.style.display = "flex";
      reserve(0);
    } else {
      bar.style.display = "grid";
      fab.style.display = "none";
      reserve(bar.offsetHeight || 58);
    }
  }

  function mountBar() {
    if (document.getElementById("cc-bar")) return;
    try {
      bar = document.createElement("div");
      bar.id = "cc-bar";
      bar.setAttribute("role", "toolbar");
      bar.setAttribute("aria-label", "终端快捷操作");

      bar.appendChild(makeButton("Ctrl C", "中断当前命令", function () {
        send("\x03");
      }, "cc-btn--stop"));
      bar.appendChild(makeButton("Esc", "发送 Escape", function () {
        send("\x1b");
      }));
      bar.appendChild(makeButton("", "发送回车", function () {
        send("\r");
      }, "", "↵"));
      bar.appendChild(makeButton("", "上一个窗口", function () {
        tmux("p");
      }, "", "◀"));
      bar.appendChild(makeButton("", "下一个窗口", function () {
        tmux("n");
      }, "", "▶"));

      moreButton = makeButton("", "更多会话操作", toggleMore, "cc-btn--more", "⋯");
      moreButton.setAttribute("aria-expanded", "false");
      moreButton.setAttribute("aria-controls", "cc-more");
      moreButton.setAttribute("aria-haspopup", "menu");
      bar.appendChild(moreButton);

      bar.appendChild(makeButton("", "收起工具栏", function () {
        collapsed = true;
        syncLayout();
      }, "", "×"));

      moreMenu = document.createElement("div");
      moreMenu.id = "cc-more";
      moreMenu.setAttribute("role", "menu");
      moreMenu.setAttribute("aria-label", "会话操作");
      var listButton = makeButton("窗口列表", "打开窗口列表", function () {
        closeMore(false);
        tmux("w");
      }, "", "≡");
      listButton.setAttribute("role", "menuitem");
      moreMenu.appendChild(listButton);
      var claudeButton = makeButton("新建 Claude 会话", "新建 Claude 会话", function () {
        closeMore(false);
        tmux("c");
      }, "", "＋");
      claudeButton.setAttribute("role", "menuitem");
      moreMenu.appendChild(claudeButton);
      var shellButton = makeButton("新建 Shell", "新建 Shell", function () {
        closeMore(false);
        tmux("C");
      }, "", "＋");
      shellButton.setAttribute("role", "menuitem");
      moreMenu.appendChild(shellButton);

      fab = document.createElement("button");
      fab.type = "button";
      fab.id = "cc-fab";
      fab.setAttribute("aria-label", "展开终端工具栏");
      fab.textContent = "⌨";
      fab.addEventListener("click", function (event) {
        event.preventDefault();
        collapsed = false;
        syncLayout();
      });

      document.body.appendChild(moreMenu);
      document.body.appendChild(bar);
      document.body.appendChild(fab);
      syncLayout();

      window.addEventListener("resize", syncLayout);
      if (typeof toolbarQuery.addEventListener === "function") {
        toolbarQuery.addEventListener("change", syncLayout);
      } else if (typeof toolbarQuery.addListener === "function") {
        toolbarQuery.addListener(syncLayout);
      }
      document.addEventListener("pointerdown", function (event) {
        if (!moreMenu.classList.contains("cc-on")) return;
        if (!moreMenu.contains(event.target) && event.target !== moreButton) {
          closeMore(false);
        }
      });
      document.addEventListener("keydown", function (event) {
        if (event.key === "Escape" && moreMenu.classList.contains("cc-on")) {
          event.preventDefault();
          closeMore(true);
        }
      });
    } catch (error) {
      logFailure("挂载移动工具栏失败", error);
      notify("移动工具栏加载失败，终端本身仍可使用");
    }
  }

  injectStyle();
  if (document.readyState === "complete") {
    setTimeout(mountBar, 250);
  } else {
    window.addEventListener("load", function () {
      setTimeout(mountBar, 250);
    }, { once: true });
  }
})();
