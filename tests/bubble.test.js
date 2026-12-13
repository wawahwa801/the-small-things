const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");

test("Safari dots only appear on a relevant right-click and dismiss on outside click", async () => {
  const listeners = {};
  const dots = new Set();
  let message;
  let keys;
  let lastButton;

  function node() {
    return {
      style: {}, setAttribute() {}, addEventListener(type, fn) { this[type] = fn; }, append(...children) { this.children = children; }, attachShadow: node,
      classList: { toggle() {}, add() {}, remove() {} }, focus() {}, querySelector() { return null; },
      replaceChildren(...children) { lastButton = children.at(-1); keys = children.slice(1).map(item => item.children[0].textContent); },
      appendChild(child) { if (child.className === "bubble") dots.add(child); },
      getBoundingClientRect: () => ({ left: 54, top: 86, right: 84, bottom: 116 }),
      remove() { dots.delete(this); },
    };
  }
  const document = {
    documentElement: node(), createElement: node,
    removeEventListener(type, fn) { listeners[type] = (listeners[type] || []).filter(f => f !== fn); },
    addEventListener(type, fn) { (listeners[type] ??= []).push(fn); },
  };
  const window = { innerWidth: 800, innerHeight: 600, addEventListener() {}, getSelection: () => null };
  window.top = window;
  let change;
  const listener = { addListener(fn) { change = fn; } };
  const browser = {
    storage: { local: { get: () => ({ then: fn => fn({ settings: { bubble: true } }) }) }, onChanged: listener },
    runtime: { onMessage: { addListener(fn) { message = fn; } } },
  };
  vm.runInNewContext(fs.readFileSync(require.resolve("../Extension/Resources/content.js"), "utf8"), {
    document, window, browser, URL, CSSStyleSheet: class { replaceSync() {} },
    SmallThingsCitation: { webURL: url => /^https?:/.test(url) ? url : "" }, setTimeout: () => 1, clearTimeout() {},
  });
  const link = { href: "https://example.org", textContent: "link", contains: () => false, getBoundingClientRect: () => ({}) };
  const target = { closest: selector => selector === "a[href]" ? link : null };
  function fire(type, element = target, overrides = {}) {
    for (const fn of listeners[type] || []) fn({ type, isTrusted: true, button: type === "contextmenu" ? 2 : 0, timeStamp: 100, key: "Shift", target: element, clientX: 90, clientY: 80, composedPath: () => [], ...overrides });
  }
  function rightClick(element = target) {
    fire("mousedown", element, { button: 2 });
    fire("contextmenu", element);
  }
  rightClick();
  assert.equal(dots.size, 0, "legacy hover setting cannot enable dots");
  change({ settings: { newValue: { rightClickBubble: true } } });
  for (const type of ["pointerover", "pointermove", "mouseenter", "mouseover", "mouseup", "copy", "keyup"]) fire(type);
  fire("contextmenu");
  fire("mousedown", target, { button: 2, isTrusted: false });
  fire("contextmenu");
  fire("mousedown", target, { button: 2 });
  fire("contextmenu", target, { timeStamp: 2200 });
  assert.equal(dots.size, 0);
  const video = { closest: s => s.includes("video") ? {} : target.closest(s) };
  fire("pointerover", video);
  rightClick(video);
  assert.equal(dots.size, 0);
  rightClick();
  assert.equal(dots.size, 1);
  fire("pointermove", video, { clientX: 400 });
  assert.equal(dots.size, 0);
  rightClick({});
  assert.equal(dots.size, 0);
  const image = { src: "https://example.org/image.png", alt: "photo", getBoundingClientRect: () => ({}) };
  rightClick({ closest: selector => selector === "img" ? image : null });
  assert.equal(dots.size, 1);
  fire("mousedown");
  const rect = { left: 10, right: 100, top: 70, bottom: 90 };
  window.getSelection = () => ({
    rangeCount: 1, toString: () => "selection",
    getRangeAt: () => ({ getClientRects: () => [rect], getBoundingClientRect: () => rect }),
  });
  rightClick({});
  assert.equal(dots.size, 1);
  rect.right = 30;
  rightClick({});
  assert.equal(dots.size, 0);

  await message({ type: "toggle" });
  assert.equal(keys.join(""), "rtcofnpids");
  for (const [context, expected] of [
    [{ selection: "text" }, "rtcm"], [{ image: image.src }, "bloim"],
    [{ link: link.href }, "lcm"], [{ selection: link.href }, "lcm"],
  ]) {
    await message({ type: "openContextMenu", ...context });
    assert.equal(keys.join(""), expected);
    lastButton.click();
    assert.equal(keys.join(""), "rtcofnpids");
  }
});
