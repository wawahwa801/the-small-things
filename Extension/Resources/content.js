// The selection bubble and tool palette. All UI lives in a closed shadow root so pages can't restyle or read it.
(function () {
  if (window.top !== window || window.__smallThingsLoaded) return;
  window.__smallThingsLoaded = true;

  const DATE_HINT = /\b(today|tomorrow|tonight|mon(day)?|tue(s|sday)?|wed(nesday)?|thu(rs|rsday)?|fri(day)?|sat(urday)?|sun(day)?|jan(uary)?|feb(ruary)?|mar(ch)?|apr(il)?|may|jun(e)?|jul(y)?|aug(ust)?|sep(t|tember)?|oct(ober)?|nov(ember)?|dec(ember)?|\d{1,2}(:\d{2})?\s*(am|pm)|\d{1,2}\/\d{1,2})\b/i;

  const TOOLS = [
    { id: "reminder", key: "r", label: "Make reminder", hint: "From the highlighted text" },
    { id: "table", key: "t", label: "Paste as table", hint: "Clean up a selection or your clipboard" },
    { id: "citation", key: "c", label: "Copy as citation", hint: "Cite this page or a link in APA 7 or MLA" },
    { id: "ocr", key: "o", label: "Copy text from screen", hint: "Drag a box over any text" },
    { id: "fill", key: "f", label: "Fill from profile", hint: "One key per form field" },
    { id: "name", key: "n", label: "Name a file", hint: "Rename and file it by class" },
    { id: "pdf", key: "p", label: "PDF tools", hint: "Merge, pick pages, or compress" },
    { id: "image", key: "i", label: "Image tools", hint: "Resize or remove the background" },
    { id: "apps", key: "d", label: "Default apps", hint: "Choose what opens each file type" },
    { id: "settings", key: "s", label: "Settings", hint: "Profiles, classes, and your name" },
  ];

  const CSS = `
    :host { all: initial; }
    * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
    .wrap {
      --bg: #ffffff; --fg: #1c1c1e; --muted: #6c6c70; --line: #e0e0e4; --hover: #eef5f4; --accent: #17635c; --on-accent: #ffffff; --field: #f6f6f7;
    }
    @media (prefers-color-scheme: dark) {
      .wrap { --bg: #242426; --fg: #f4f4f5; --muted: #a2a2a8; --line: #3b3b3f; --hover: #2f3d3b; --accent: #5ec2b6; --on-accent: #08302c; --field: #1b1b1d; }
    }
    .bubble {
      position: fixed; z-index: 2147483647; width: 30px; height: 30px; border-radius: 15px; border: 1px solid var(--line);
      background: var(--accent); color: var(--on-accent); cursor: pointer; font-size: 15px; line-height: 1; padding: 0;
      box-shadow: 0 2px 10px rgba(0,0,0,.25);
    }
    .palette {
      position: fixed; z-index: 2147483647; top: 12vh; left: 50%; transform: translateX(-50%); width: min(440px, calc(100vw - 32px));
      max-height: 76vh; overflow: auto; background: var(--bg); color: var(--fg); border: 1px solid var(--line); border-radius: 12px;
      box-shadow: 0 16px 50px rgba(0,0,0,.35); padding: 8px; font-size: 14px; outline: none;
    }
    .palette.compact { width: min(300px, calc(100vw - 16px)); transform: none; max-height: min(76vh, calc(100vh - 16px)); }
    .compact .item:last-child { margin-top: 4px; border-top: 1px solid var(--line); }
    .head { display: flex; justify-content: space-between; align-items: center; padding: 6px 8px 8px; color: var(--muted); font-size: 12px; }
    .item {
      display: flex; width: 100%; align-items: center; gap: 12px; text-align: left; padding: 8px; border: 0; border-radius: 8px;
      background: transparent; color: var(--fg); cursor: pointer; font-size: 14px;
    }
    .item.active { background: var(--hover); }
    .item:focus-visible, .close:focus-visible { outline: 2px solid var(--accent); outline-offset: -2px; }
    .close { border: 0; border-radius: 6px; background: transparent; color: var(--muted); cursor: pointer; padding: 2px 8px; font: inherit; }
    .close:hover { background: var(--hover); color: var(--fg); }
    .item small { display: block; color: var(--muted); font-size: 12px; margin-top: 1px; }
    kbd {
      flex: none; width: 24px; height: 24px; display: inline-flex; align-items: center; justify-content: center; border: 1px solid var(--line);
      border-radius: 6px; font-size: 12px; color: var(--muted); text-transform: uppercase; background: var(--field); font-family: inherit;
    }
    label { display: block; font-size: 12px; color: var(--muted); margin: 10px 8px 4px; }
    input { width: calc(100% - 16px); margin: 0 8px; padding: 8px; border: 1px solid var(--line); border-radius: 8px; background: var(--field); color: var(--fg); font-size: 14px; }
    .row { display: flex; justify-content: flex-end; gap: 8px; padding: 12px 8px 6px; }
    .btn { padding: 7px 14px; border-radius: 8px; border: 1px solid var(--line); background: transparent; color: var(--fg); cursor: pointer; font-size: 13px; }
    .btn.primary { background: var(--accent); border-color: var(--accent); color: var(--on-accent); }
    .note { padding: 8px; color: var(--muted); font-size: 13px; line-height: 1.4; }
    .scroll { overflow: auto; max-height: 40vh; margin: 0 8px; border: 1px solid var(--line); border-radius: 8px; }
    table { border-collapse: collapse; font-size: 12px; width: 100%; }
    td { border-bottom: 1px solid var(--line); padding: 5px 8px; white-space: nowrap; }
    .shade { position: fixed; inset: 0; z-index: 2147483646; cursor: crosshair; background: rgba(0,0,0,.25); }
    .box { position: fixed; z-index: 2147483647; border: 2px solid #fff; box-shadow: 0 0 0 1px rgba(0,0,0,.5); background: rgba(255,255,255,.15); pointer-events: none; }
    .toast {
      position: fixed; z-index: 2147483647; bottom: 28px; left: 50%; transform: translateX(-50%); max-width: min(420px, calc(100vw - 32px));
      background: var(--fg); color: var(--bg); padding: 9px 14px; border-radius: 9px; font-size: 13px; box-shadow: 0 6px 24px rgba(0,0,0,.3);
      pointer-events: none;
    }
  `;

  const host = document.createElement("div");
  host.setAttribute("data-small-things", "");
  const shadow = host.attachShadow({ mode: "closed" });
  const sheet = new CSSStyleSheet(); // Unlike a <style> tag, this isn't blocked by a page's CSP.
  sheet.replaceSync(CSS);
  shadow.adoptedStyleSheets = [sheet];
  const ui = document.createElement("div");
  ui.className = "wrap";
  shadow.appendChild(ui);

  // Pages' own shortcuts shouldn't fire while typing in the palette.
  for (const type of ["keydown", "keyup", "keypress"]) {
    host.addEventListener(type, (e) => e.stopPropagation());
  }

  function attach() {
    if (!host.isConnected) document.documentElement.appendChild(host);
  }

  function el(tag, props = {}, ...children) {
    const node = document.createElement(tag);
    for (const [key, value] of Object.entries(props)) {
      if (key === "class") node.className = value;
      else if (key.startsWith("on")) node.addEventListener(key.slice(2), value);
      else node[key] = value;
    }
    node.append(...children);
    return node;
  }

  async function native(payload) {
    const reply = await browser.runtime.sendMessage({ type: "native", payload });
    if (!reply || !reply.ok) throw new Error((reply && reply.error) || "The Small Things app didn't respond.");
    return reply;
  }

  let toastTimer;
  function clearToasts() {
    shadow.querySelectorAll("[data-toast]").forEach((n) => n.remove());
  }

  function toast(message) {
    clearToasts();
    attach();
    const wrap = el("div", { class: "wrap" }, el("div", { class: "toast", textContent: message }));
    wrap.dataset.toast = "";
    shadow.appendChild(wrap);
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => wrap.remove(), 3200);
  }

  // ---- Selection ----

  function readSelection() {
    const active = deepActive();
    if (active && active.matches && active.matches("input, textarea")) {
      if (active.type === "password") return { text: "", rect: null, range: null };
      try {
        const text = active.value.slice(active.selectionStart, active.selectionEnd).trim();
        if (text) return { text, rect: active.getBoundingClientRect(), range: null };
      } catch {
        // Some input types, such as email, don't expose a selection.
      }
    }
    const selection = window.getSelection();
    if (!selection || selection.isCollapsed || selection.rangeCount === 0) return { text: "", rect: null, range: null };
    const range = selection.getRangeAt(0);
    return { text: selection.toString().trim(), rect: range.getBoundingClientRect(), range };
  }

  function deepActive() {
    let active = document.activeElement;
    while (active && active.shadowRoot && active.shadowRoot.activeElement) active = active.shadowRoot.activeElement;
    return active;
  }

  function tableFromRange(range) {
    if (!range) return null;
    const fragment = range.cloneContents();
    const table = fragment.querySelector && fragment.querySelector("table");
    const owner = range.commonAncestorContainer;
    const element = owner.nodeType === 1 ? owner : owner.parentElement;
    const source = table || (element && element.closest("table"));
    if (!source) return null;
    const rows = [...source.querySelectorAll("tr")].map((tr) =>
      [...tr.querySelectorAll("th, td")].map((cell) => cell.textContent.replace(/\s+/g, " ").trim())
    );
    return rows.length ? rows : null;
  }

  // ---- Bubble ----

  let bubble = null;
  let bubbleTimer;
  let bubbleEnabled = false;
  let captured = { text: "", range: null };

  browser.storage.local.get("settings").then(({ settings }) => {
    bubbleEnabled = settings?.rightClickBubble === true;
  });
  browser.storage.onChanged.addListener((changes) => {
    if (changes.settings) {
      bubbleEnabled = changes.settings.newValue?.rightClickBubble === true;
      if (!bubbleEnabled) hideBubble();
    }
  });

  let secondaryPress = null;
  function dismissOnMove(event) {
    if (!bubble) return;
    const rect = bubble.getBoundingClientRect();
    if (event.clientX < rect.left - 12 || event.clientX > rect.right + 12 ||
        event.clientY < rect.top - 12 || event.clientY > rect.bottom + 12) hideBubble();
  }

  function hideBubble() {
    secondaryPress = null;
    document.removeEventListener("pointermove", dismissOnMove, true);
    clearTimeout(bubbleTimer);
    if (bubble) bubble.remove();
    bubble = null;
  }

  function showBubble(rect, context) {
    hideBubble();
    attach();
    const x = Math.max(8, Math.min(rect.right + 6, window.innerWidth - 38));
    const y = Math.max(8, Math.min(rect.bottom + 6, window.innerHeight - 38));
    bubble = el("button", {
      class: "bubble",
      title: "The Small Things",
      textContent: "•••",
      onmousedown: (e) => {
        e.preventDefault(); // Keeps the page's selection in place.
        e.stopPropagation();
      },
      onclick: (e) => {
        e.stopPropagation();
        openPalette(context, { x, y });
      },
    });
    bubble.style.fontSize = "9px";
    bubble.style.left = `${x}px`;
    bubble.style.top = `${y}px`;
    ui.appendChild(bubble);
    document.addEventListener("pointermove", dismissOnMove, true);
    bubbleTimer = setTimeout(hideBubble, 3000);
  }

  function targetContext(target) {
    if (target?.closest?.("video, ytd-video-preview, #movie_player")) return null;
    const image = target?.closest?.("img");
    const imageURL = SmallThingsCitation.webURL(image?.currentSrc || image?.src);
    if (imageURL) return { kind: "image", url: imageURL, text: image.alt, element: image };
    const link = target?.closest?.("a[href]");
    const url = SmallThingsCitation.webURL(link?.href);
    if (!url) return null;
    return { kind: "link", url, text: link.textContent.trim(), element: link };
  }

  document.addEventListener("keydown", hideBubble, true);
  document.addEventListener("mousedown", (e) => {
    if (e.composedPath().includes(host)) return;
    hideBubble();
    if (palette?.classList.contains("compact")) closePalette();
    if (bubbleEnabled && e.isTrusted && !e.shiftKey && (e.button === 2 || (e.button === 0 && e.ctrlKey))) {
      secondaryPress = { x: e.clientX, y: e.clientY, time: e.timeStamp };
    }
  }, true);
  window.addEventListener("blur", hideBubble);
  window.addEventListener("pagehide", hideBubble);
  document.addEventListener("mouseleave", hideBubble);
  window.addEventListener("scroll", hideBubble, { passive: true, capture: true });

  // ---- Palette ----

  let palette = null;
  let fillTarget = null;
  let keyHandler = null;

  function paletteOpen() {
    return !!palette;
  }

  function closePalette() {
    if (palette) palette.remove();
    palette = null;
    keyHandler = null;
    if (fillTarget && fillTarget.isConnected) fillTarget.focus();
    fillTarget = null;
  }

  function isFillable(node) {
    if (!node || !node.matches) return false;
    if (node.matches("textarea, [contenteditable=''], [contenteditable='true']")) return !node.disabled && !node.readOnly;
    return node.matches("input") && !node.disabled && !node.readOnly &&
      !["password", "hidden", "checkbox", "radio", "file", "submit", "button", "reset", "image", "range", "color"].includes(node.type);
  }

  function openPalette(context = null, position = null) {
    hideBubble();
    const active = deepActive();
    fillTarget = isFillable(active) ? active : null;
    captured = context || readSelection();
    attach();
    if (palette) palette.remove();
    palette = el("div", { class: "palette", tabIndex: -1 });
    if (position) {
      palette.classList.add("compact");
      palette.style.left = Math.max(8, Math.min(position.x, window.innerWidth - 308)) + "px";
    }
    palette.addEventListener("keydown", (e) => {
      if (e.key === "Escape") {
        e.preventDefault();
        closePalette();
      } else if (keyHandler) {
        keyHandler(e);
      }
    });
    ui.appendChild(palette);
    showMenu(Boolean(position));
    if (position) palette.style.top = Math.max(8, Math.min(position.y, window.innerHeight - palette.offsetHeight - 8)) + "px";
  }

  function setView(...nodes) {
    palette.replaceChildren(...nodes);
    const first = palette.querySelector("input");
    (first || palette).focus();
  }

  function orderedTools() {
    const text = captured.text;
    const rank = (tool) => {
      if (!text) return 0;
      if (tool.id === "reminder" && DATE_HINT.test(text)) return -2;
      if (tool.id === "table" && /[\t|,].*\n.*[\t|,]|\n.*\n/s.test(text)) return -1;
      return 0;
    };
    return TOOLS.map((tool, i) => ({ tool, i })).sort((a, b) => rank(a.tool) - rank(b.tool) || a.i - b.i).map((x) => x.tool);
  }

  function showMenu(compact = false) {
    const shortcuts = orderedTools();
    let tools = shortcuts;
    if (compact) {
      const selectedURL = captured.kind === "selection" && SmallThingsCitation.webURL(captured.text);
      const kind = selectedURL ? "link" : captured.kind;
      const relevant = { selection: ["reminder", "table", "citation"], link: ["citation"], image: ["image", "ocr"] };
      tools = shortcuts.filter(tool => relevant[kind]?.includes(tool.id));
      if (kind === "link" || kind === "image") {
        tools.unshift({ id: "copyLink", key: "l", label: "Copy link", hint: "Copy the web address" });
      }
      if (kind === "image") {
        tools.unshift({ id: "transparent", key: "b", label: "Remove background", hint: "Save a transparent PNG" });
      }
      tools.push({ id: "more", key: "m", label: "More Tools…", hint: "Show all shortcuts" });
    }
    let index = 0;
    const buttons = tools.map((tool, i) =>
      el("button", {
        class: "item",
        onclick: () => runTool(tool.id),
        onmousemove: () => highlight(i),
        onfocus: () => highlight(i),
      }, el("kbd", { textContent: tool.key }), el("span", {}, tool.label, el("small", { textContent: tool.hint })))
    );
    function highlight(i) {
      index = i;
      buttons.forEach((b, n) => b.classList.toggle("active", n === i));
    }
    const summary = captured.text
      ? `“${captured.text.length > 44 ? captured.text.slice(0, 44) + "…" : captured.text}”`
      : captured.url ? new URL(captured.url).hostname : "Nothing highlighted";
    const close = el("button", { class: "close", type: "button", textContent: "Close", title: "Close (Esc)", onclick: closePalette });
    setView(el("div", { class: "head" }, el("span", { textContent: summary }), close), ...buttons);
    highlight(0);
    keyHandler = (e) => {
      if (e.metaKey || e.ctrlKey) return;
      if (e.key === "ArrowDown" || e.key === "ArrowUp") {
        const direction = e.key === "ArrowDown" ? 1 : -1;
        const next = (index + direction + tools.length) % tools.length;
        highlight(next);
        buttons[next].focus();
      } else if (e.key === "Enter") {
        if (e.target === close) return;
        runTool(tools[index].id);
      }
      else {
        const match = tools.find((t) => t.key === e.key.toLowerCase());
        if (!match) return;
        runTool(match.id);
      }
      e.preventDefault();
    };
  }

  function runTool(id) {
    keyHandler = null;
    if (id === "more") {
      palette.classList.remove("compact");
      palette.style.left = "";
      palette.style.top = "";
      return showMenu();
    }
    if (id === "reminder") return showReminder();
    if (id === "table") return showTable();
    if (id === "ocr") return startOCR();
    if (id === "fill") return showFill();
    if (id === "copyLink") {
      const url = captured.url || SmallThingsCitation.webURL(captured.text);
      closePalette();
      return native({ op: "clipboard.write", text: url }).then(() => toast("Link copied.")).catch((e) => toast(e.message));
    }
    if (id === "citation") return openWorkbench("citation", citationDraft());
    if (id === "transparent" || (id === "image" && captured.kind === "image")) return openWorkbench("image", { url: captured.url });
    if (id === "apps") {
      closePalette();
      return native({ op: "app.open" }).catch((e) => toast(e.message));
    }
    return openWorkbench(id);
  }

  async function openWorkbench(tab, draft) {
    closePalette();
    try {
      const reply = await browser.runtime.sendMessage({ type: "openWorkbench", tab, draft });
      if (!reply?.ok) throw new Error(reply?.error || "Couldn't open the tool.");
    } catch (error) {
      toast(error.message);
    }
  }

  function citationDraft() {
    const selectedLink = captured.kind === "image" ? "" : SmallThingsCitation.webURL(captured.text);
    const url = (captured.kind === "image" ? "" : captured.url) || selectedLink || SmallThingsCitation.webURL(location.href);
    if (url && url !== SmallThingsCitation.webURL(location.href)) {
      return { url, title: captured.url && !SmallThingsCitation.webURL(captured.text) ? captured.text.slice(0, 300) : "" };
    }
    return { url, ...SmallThingsCitation.pageDetails(document) };
  }

  function backButton() {
    return el("button", { class: "btn", textContent: "Back", onclick: showMenu });
  }

  function localInputValue(date) {
    const pad = (n) => String(n).padStart(2, "0");
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
  }

  // ---- Reminder ----

  async function showReminder() {
    const text = captured.text;
    const title = el("input", { value: text, placeholder: "What to remember" });
    const due = el("input", { type: "datetime-local" });
    const error = el("div", { class: "note" });
    const add = async () => {
      if (addButton.disabled) return;
      if (!title.value.trim()) {
        error.textContent = "Add a title first.";
        return;
      }
      const payload = { op: "reminder.create", title: title.value.trim() };
      addButton.disabled = true;
      try {
        if (due.value) payload.due = new Date(due.value).toISOString().replace(/\.\d+Z$/, "Z");
        await native(payload);
        if (title.isConnected) closePalette();
      } catch (e) {
        error.textContent = e.message;
      } finally {
        addButton.disabled = false;
      }
    };
    const addButton = el("button", { class: "btn primary", textContent: "Add to Reminders", onclick: add });
    setView(
      el("div", { class: "head" }, el("span", { textContent: "New reminder" })),
      el("label", { textContent: "Title" }), title,
      el("label", { textContent: "When" }), due,
      error,
      el("div", { class: "row" }, backButton(), addButton)
    );
    keyHandler = (e) => {
      if (e.key === "Enter") {
        e.preventDefault();
        add();
      }
    };
    if (!text) return;
    let titleEdited = false;
    let dueEdited = false;
    title.addEventListener("input", () => { titleEdited = true; });
    due.addEventListener("input", () => { dueEdited = true; });
    addButton.disabled = true;
    try {
      const parsed = await native({ op: "date.parse", text });
      if (!titleEdited) title.value = parsed.title;
      if (!dueEdited) {
        if (parsed.due) due.value = localInputValue(new Date(parsed.due));
        else error.textContent = "No date found, so this has no alert unless you pick a time.";
      }
    } catch (e) {
      error.textContent = e.message;
    } finally {
      addButton.disabled = false;
    }
  }

  // ---- Table ----

  async function showTable() {
    let rows = tableFromRange(captured.range);
    let source = "selection";
    if (!rows && captured.text) rows = SmallThingsTable.parseTable(captured.text).rows;
    const progress = el("div", { class: "note", textContent: "Preparing table…" });
    setView(progress, el("div", { class: "row" }, backButton()));
    try {
      if (!rows) {
        source = "clipboard";
        const clip = await native({ op: "clipboard.read" });
        rows = SmallThingsTable.parseTable(clip.text).rows;
      }
      if (!progress.isConnected) return;
      if (!rows.length) {
        setView(el("div", { class: "note", textContent: "Highlight or copy some text first." }), el("div", { class: "row" }, backButton()));
        return;
      }
      await native({ op: "clipboard.write", text: SmallThingsTable.toTSV(rows) });
    } catch (e) {
      if (progress.isConnected) setView(el("div", { class: "note", textContent: e.message }), el("div", { class: "row" }, backButton()));
      return;
    }
    if (!progress.isConnected) return;
    const columns = rows[0].length;
    const preview = el("table", {}, ...rows.slice(0, 30).map((r) => el("tr", {}, ...r.map((c) => el("td", { textContent: c })))));
    const summary = `${rows.length} row${rows.length === 1 ? "" : "s"}, ${columns} column${columns === 1 ? "" : "s"} from your ${source}. Copied, ready to paste into a spreadsheet.`;
    setView(
      el("div", { class: "head" }, el("span", { textContent: "Paste as table" })),
      el("div", { class: "scroll" }, preview),
      el("div", { class: "note", textContent: summary }),
      el("div", { class: "row" }, backButton(), el("button", { class: "btn primary", textContent: "Done", onclick: closePalette }))
    );
    keyHandler = (e) => {
      if (e.key === "Enter") {
        e.preventDefault();
        closePalette();
      }
    };
  }

  // ---- Screen text ----

  function startOCR() {
    fillTarget = null;
    closePalette();
    const shade = el("div", { class: "shade", tabIndex: -1 });
    const box = el("div", { class: "box" });
    let start = null;
    const finish = () => {
      shade.remove();
      box.remove();
      window.removeEventListener("keydown", onKey, true);
    };
    const onKey = (e) => {
      if (e.key === "Escape") {
        e.preventDefault();
        e.stopPropagation();
        finish();
      }
    };
    window.addEventListener("keydown", onKey, true);
    const rectFrom = (e) => ({
      x: Math.min(start.x, e.clientX),
      y: Math.min(start.y, e.clientY),
      width: Math.abs(e.clientX - start.x),
      height: Math.abs(e.clientY - start.y),
    });
    shade.addEventListener("mousedown", (e) => {
      e.preventDefault();
      start = { x: e.clientX, y: e.clientY };
      ui.appendChild(box);
    });
    shade.addEventListener("mousemove", (e) => {
      if (!start) return;
      const r = rectFrom(e);
      Object.assign(box.style, { left: `${r.x}px`, top: `${r.y}px`, width: `${r.width}px`, height: `${r.height}px` });
    });
    shade.addEventListener("mouseup", async (e) => {
      if (!start) return;
      const rect = rectFrom(e);
      finish();
      if (rect.width < 4 || rect.height < 4) return toast("Drag a box around the text.");
      clearToasts();
      // Wait until the shade has actually left the screen, or it would be in the screenshot.
      await new Promise((done) => requestAnimationFrame(() => requestAnimationFrame(done)));
      const reply = await browser.runtime.sendMessage({ type: "ocr", rect, viewportWidth: window.innerWidth });
      if (!reply || !reply.ok) return toast((reply && reply.error) || "Couldn't read the screen.");
      toast(reply.text ? `Copied: ${reply.text.slice(0, 70)}${reply.text.length > 70 ? "…" : ""}` : "No text found in that area.");
    });
    attach();
    ui.appendChild(shade);
    toast("Drag over the text you want. Esc cancels.");
  }

  // ---- Form profiles ----

  function fillableFields() {
    return [...document.querySelectorAll("input, textarea, [contenteditable='true'], [contenteditable='']")].filter((node) => {
      if (!isFillable(node)) return false;
      const r = node.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  }

  function setFieldValue(node, value) {
    node.focus();
    if (node.isContentEditable) {
      document.execCommand("selectAll");
      document.execCommand("insertText", false, value);
    } else {
      // Going through the native setter lets frameworks like React notice the change.
      const proto = node instanceof HTMLTextAreaElement ? HTMLTextAreaElement.prototype : HTMLInputElement.prototype;
      Object.getOwnPropertyDescriptor(proto, "value").set.call(node, value);
    }
    node.dispatchEvent(new Event("input", { bubbles: true }));
    node.dispatchEvent(new Event("change", { bubbles: true }));
  }

  async function showFill(profileIndex = 0) {
    const { settings } = await browser.storage.local.get("settings");
    if (!palette) return;
    const profiles = (settings && settings.profiles) || [];
    if (!profiles.length) {
      setView(
        el("div", { class: "note", textContent: "You don't have a profile yet. Add one in Settings." }),
        el("div", { class: "row" }, backButton(), el("button", {
          class: "btn primary",
          textContent: "Open Settings",
          onclick: () => {
            closePalette();
            browser.runtime.sendMessage({ type: "openWorkbench", tab: "settings" });
          },
        }))
      );
      return;
    }
    const profile = profiles[profileIndex % profiles.length];
    const fields = (profile.fields || []).slice(0, 9);
    let target = fillTarget;
    if (!target) target = fillableFields()[0] || null;
    const status = el("div", { class: "note" });
    const describe = () => {
      status.textContent = target ? `Next field: ${fieldName(target)}` : "No form field found on this page.";
    };
    const fill = (i) => {
      if (!target || !target.isConnected) {
        status.textContent = "Click a form field, then reopen this tool.";
        return;
      }
      setFieldValue(target, fields[i].value);
      const all = fillableFields();
      target = all[all.indexOf(target) + 1] || null;
      fillTarget = target;
      describe();
      palette.focus();
    };
    const items = fields.map((f, i) =>
      el("button", { class: "item", onclick: () => fill(i) },
        el("kbd", { textContent: String(i + 1) }),
        el("span", {}, f.label, el("small", { textContent: f.value })))
    );
    const head = el("div", { class: "head" }, el("span", { textContent: profile.name || "Profile" }),
      el("span", { textContent: profiles.length > 1 ? "tab for next profile" : "" }));
    setView(head, ...items, status, el("div", { class: "row" }, backButton(), el("button", { class: "btn primary", textContent: "Done", onclick: closePalette })));
    describe();
    keyHandler = (e) => {
      if (e.key === "Tab" && profiles.length > 1) {
        e.preventDefault();
        showFill(profileIndex + 1);
      } else if (e.key === "Enter") {
        e.preventDefault();
        closePalette();
      } else if (/^[1-9]$/.test(e.key) && fields[Number(e.key) - 1]) {
        e.preventDefault();
        fill(Number(e.key) - 1);
      }
    };
  }

  function fieldName(node) {
    const label = (node.labels && node.labels[0] && node.labels[0].textContent) ||
      node.getAttribute("aria-label") || node.placeholder || node.name || node.id || "this field";
    return String(label).replace(/\s+/g, " ").trim().slice(0, 50);
  }

  // ---- Entry ----

  let contextClick;
  document.addEventListener("contextmenu", (event) => {
    if (event.composedPath().includes(host)) return;
    const target = targetContext(event.target);
    const selection = readSelection();
    const rect = selection.rect || target?.element.getBoundingClientRect();
    const position = event.clientX || event.clientY ? { x: event.clientX, y: event.clientY }
      : rect ? { x: rect.left, y: rect.bottom } : null;
    contextClick = { position, target, selection };
    const press = secondaryPress;
    hideBubble();
    // Consume one physical secondary press. Hover, long-press, and standalone
    // contextmenu events cannot create a button.
    if (!press || !event.isTrusted || event.shiftKey || !bubbleEnabled || paletteOpen() || !position ||
        event.timeStamp - press.time > 1000 || Math.hypot(event.clientX - press.x, event.clientY - press.y) > 6) return;
    if (event.target?.closest?.("video, ytd-video-preview, #movie_player")) return;
    const rects = selection.range?.getClientRects() || (selection.rect ? [selection.rect] : []);
    const inside = Array.from(rects).some(r => event.clientX >= r.left && event.clientX <= r.right &&
      event.clientY >= r.top && event.clientY <= r.bottom);
    const context = inside && selection.text ? { ...selection, kind: "selection" } : target;
    if (context) showBubble({ right: position.x - 42, bottom: position.y }, context);
  }, true);

  function contextFromMessage(message, click) {
    const image = SmallThingsCitation.webURL(message.image);
    if (image) return { kind: "image", url: image, text: click?.target?.url === image ? click.target.text : "" };
    const text = message.selection?.trim();
    if (text) return { kind: "selection", text, range: click?.selection.text === text ? click.selection.range : null };
    const link = SmallThingsCitation.webURL(message.link);
    if (link) return { kind: "link", url: link, text: click?.target?.url === link ? click.target.text : "" };
    return click?.target || (click?.selection.text ? { ...click.selection, kind: "selection" } : null);
  }

  browser.runtime.onMessage.addListener((message) => {
    if (message.type === "openContextMenu") {
      const click = message.embedded ? null : contextClick;
      contextClick = null;
      const context = contextFromMessage(message, click);
      if (!context) return Promise.resolve({ ok: false });
      if (paletteOpen()) closePalette();
      openPalette(context, click?.position || { x: window.innerWidth / 2 - 150, y: window.innerHeight * 0.12 });
      return Promise.resolve({ ok: true });
    }
    if (message.type !== "toggle") return undefined;
    if (paletteOpen()) closePalette();
    else {
      captured = { text: "", range: null };
      openPalette();
    }
    return Promise.resolve({ ok: true });
  });
})();
