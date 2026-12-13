// Routes requests to the native handler and opens the palette from the hotkey or toolbar button.
const APP_ID = "local.thesmallthings.app";
const CHUNK_CHARS = 1000000; // A multiple of 4, so each piece of base64 decodes by itself.
const CONTEXT_MENU_ID = "open-small-things";

function native(payload) {
  return browser.runtime.sendNativeMessage(APP_ID, payload);
}

async function togglePalette(tab) {
  if (tab?.id == null) return;
  try {
    await browser.tabs.sendMessage(tab.id, { type: "toggle" });
  } catch {
    // Safari's own pages don't allow content scripts, so offer the file tools instead.
    await openWorkbench();
  }
}

browser.commands.onCommand.addListener(async (command) => {
  if (command !== "toggle-palette") return;
  const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
  return togglePalette(tab);
});

browser.action.onClicked.addListener(togglePalette);

function openWorkbench(tab = "name", draft) {
  const suffix = draft ? "/" + encodeURIComponent(JSON.stringify(draft)) : "";
  return browser.tabs.create({ url: browser.runtime.getURL(`workbench.html#${tab}${suffix}`) });
}

async function openContextMenu(info, tab) {
  if (info.menuItemId !== CONTEXT_MENU_ID || tab?.id == null) return;
  try {
    const reply = await browser.tabs.sendMessage(tab.id, {
      type: "openContextMenu",
      selection: info.selectionText,
      image: info.mediaType === "image" ? info.srcUrl : undefined,
      link: info.linkUrl,
      embedded: Boolean(info.frameId),
    });
    if (reply?.ok) return;
  } catch {
    // The workbench is available from tabs where Safari doesn't allow content scripts.
  }
  if (info.mediaType === "image" && info.srcUrl) return openWorkbench("image", { url: info.srcUrl });
  const selectionURL = /^https?:\/\/\S+$/i.test(info.selectionText?.trim() || "") ? info.selectionText.trim() : "";
  return openWorkbench("citation", { url: info.linkUrl || selectionURL || info.frameUrl || info.pageUrl || tab.url });
}

// Old content scripts in open tabs still listen to the legacy hover preference.
// Switching it off also dismisses any button those scripts already displayed.
async function disableLegacyHover() {
  const { settings } = await browser.storage.local.get("settings");
  if (settings?.bubble !== false) {
    await browser.storage.local.set({ settings: { ...settings, bubble: false } });
  }
}
browser.runtime.onInstalled.addListener(disableLegacyHover);
browser.runtime.onStartup?.addListener(disableLegacyHover);

if (browser.contextMenus) {
  let registration;
  const register = () => {
    if (registration) return registration;
    registration = browser.contextMenus.removeAll().then(() => new Promise((resolve, reject) => {
      browser.contextMenus.create({ id: CONTEXT_MENU_ID, title: "The Small Things", contexts: ["selection", "image", "link"] }, () => {
        const error = browser.runtime.lastError;
        if (error) reject(new Error(error.message));
        else resolve();
      });
    })).catch((error) => console.error(error)).finally(() => { registration = undefined; });
    return registration;
  };
  browser.runtime.onInstalled.addListener(register);
  browser.runtime.onStartup?.addListener(register);
  browser.contextMenus.onClicked.addListener(openContextMenu);
}

async function ocrRegion(message, sender) {
  const dataUrl = await browser.tabs.captureVisibleTab(sender.tab.windowId, { format: "png" });
  const base64 = dataUrl.slice(dataUrl.indexOf(",") + 1);
  const start = await native({ op: "upload.start" });
  if (!start.ok) return start;
  for (let i = 0; i < base64.length; i += CHUNK_CHARS) {
    const part = await native({ op: "upload.append", id: start.id, b64: base64.slice(i, i + CHUNK_CHARS) });
    if (!part.ok) return part;
  }
  return native({ op: "ocr.region", id: start.id, ...message.rect, viewportWidth: message.viewportWidth });
}

browser.runtime.onMessage.addListener((message, sender) => {
  const fail = (error) => ({ ok: false, error: String((error && error.message) || error) });
  switch (message.type) {
    case "native":
      return native(message.payload).catch(fail);
    case "ocr":
      return ocrRegion(message, sender).catch(fail);
    case "openWorkbench":
      return openWorkbench(message.tab, message.draft)
        .then(() => ({ ok: true }))
        .catch(fail);
    default:
      return undefined;
  }
});
