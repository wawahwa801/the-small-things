const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const script = fs.readFileSync(path.join(__dirname, "../Extension/Resources/background.js"), "utf8");

function loadBackground() {
  const handlers = {};
  const entries = [];
  const messages = [];
  const opened = [];
  const tab = { id: 7, url: "https://example.org/page" };
  let tabAvailable = true;
  const capture = name => ({ addListener(handler) {
    const previous = handlers[name];
    handlers[name] = previous ? (...args) => Promise.all([previous(...args), handler(...args)]) : handler;
  } });
  let settings = { bubble: true, name: "Ada", profiles: [{ name: "School" }] };
  const browser = {
    storage: { local: { get: async () => ({ settings }), set: async data => { settings = structuredClone(data.settings); } } },
    commands: { onCommand: capture("command") },
    action: { onClicked: capture("toolbar") },
    contextMenus: {
      onClicked: capture("contextMenu"),
      async removeAll() { entries.length = 0; },
      create(options, callback) { entries.push(options); callback(); },
    },
    tabs: {
      async query() { return [tab]; },
      async sendMessage(tabId, message) {
        assert.equal(tabId, tab.id);
        messages.push(JSON.parse(JSON.stringify(message)));
        if (!tabAvailable) throw new Error("No content script");
        return { ok: true };
      },
      async create({ url }) { opened.push(url); },
    },
    runtime: {
      onInstalled: capture("installed"),
      onStartup: capture("startup"),
      onMessage: capture("message"),
      getURL: (relativeURL) => relativeURL,
    },
  };
  vm.runInNewContext(script, { browser, console });
  const click = (details, target = tab) => handlers.contextMenu({ menuItemId: "open-small-things", ...details }, target);
  return { handlers, entries, messages, opened, click, settings: () => settings, disableContent: () => { tabAvailable = false; } };
}

test("installs one Safari right-click entry for text, links, and images after upgrade and restart", async () => {
  const { handlers, entries } = loadBackground();
  await Promise.all([handlers.installed(), handlers.startup()]);
  assert.equal(entries.length, 1);
  assert.equal(entries[0].title, "The Small Things");
  assert.deepEqual(Array.from(entries[0].contexts), ["selection", "image", "link"]);
  await handlers.startup();
  assert.equal(entries.length, 1);
});

test("right-click sends the clicked context to the palette and keeps shortcut routing", async () => {
  const { handlers, messages, click } = loadBackground();
  await click({ selectionText: "Selected text", frameId: 0 });
  await click({ mediaType: "image", srcUrl: "https://example.org/picture.png", frameId: 4 });
  await handlers.command("toggle-palette");
  assert.deepEqual(messages, [
    { type: "openContextMenu", selection: "Selected text", embedded: false },
    { type: "openContextMenu", image: "https://example.org/picture.png", embedded: true },
    { type: "toggle" },
  ]);
});

test("opens an appropriate workbench when the clicked tab cannot show an in-page palette", async () => {
  const { click, disableContent, opened } = loadBackground();
  disableContent();
  await click({ mediaType: "image", srcUrl: "https://example.org/picture.png" });
  await click({ linkUrl: "https://example.org/file.pdf" });
  await click({ menuItemId: "another-menu-item" });
  assert.deepEqual(opened.map(decodeURIComponent), [
    'workbench.html#image/{"url":"https://example.org/picture.png"}',
    'workbench.html#citation/{"url":"https://example.org/file.pdf"}',
  ]);
});

test("upgrade turns off the old hover preference without losing profiles", async () => {
  const { handlers, settings } = loadBackground();
  await handlers.installed();
  assert.deepEqual(settings(), { bubble: false, name: "Ada", profiles: [{ name: "School" }] });
});
