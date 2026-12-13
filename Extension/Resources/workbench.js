// File tools and settings. Files go to the native handler in pieces, since messages have a size limit.
const $ = (id) => document.getElementById(id);
const CHUNK_BYTES = 750000; // A multiple of 3, so each piece encodes to independent base64.

const DEFAULTS = { bubble: false, rightClickBubble: false, template: "{class}_{title}_{name}_v{version}", name: "", classes: [], profiles: [] };
let settings = { ...DEFAULTS };
const running = new Set();

async function native(payload) {
  const reply = await browser.runtime.sendMessage({ type: "native", payload });
  if (!reply || !reply.ok) throw new Error((reply && reply.error) || "The Small Things app didn't respond.");
  return reply;
}

function toBase64(buffer) {
  const bytes = new Uint8Array(buffer);
  let binary = "";
  for (let i = 0; i < bytes.length; i += 32768) {
    binary += String.fromCharCode.apply(null, bytes.subarray(i, i + 32768));
  }
  return btoa(binary);
}

async function upload(file) {
  const { id } = await native({ op: "upload.start" });
  for (let offset = 0; offset < file.size; offset += CHUNK_BYTES) {
    const buffer = await file.slice(offset, offset + CHUNK_BYTES).arrayBuffer();
    await native({ op: "upload.append", id, b64: toBase64(buffer) });
  }
  return id;
}

function formatBytes(n) {
  return n >= 1048576 ? `${(n / 1048576).toFixed(1)} MB` : `${Math.max(1, Math.round(n / 1024))} KB`;
}

function report(node, message, bad = false, file = null) {
  node.classList.toggle("bad", bad);
  node.replaceChildren(message);
  if (file) {
    const show = document.createElement("button");
    show.className = "link";
    show.textContent = "Show in Finder";
    show.style.marginLeft = "8px";
    show.addEventListener("click", () => native({ op: "file.reveal", file }).catch((e) => report(node, e.message, true)));
    node.append(show);
  }
}

async function run(resultNode, updateButtons, work) {
  if (running.has(resultNode)) return;
  running.add(resultNode);
  updateButtons();
  report(resultNode, "Working…");
  try {
    await work();
  } catch (e) {
    report(resultNode, e.message, true);
  } finally {
    running.delete(resultNode);
    updateButtons();
  }
}

function stem(filename) {
  const dot = filename.lastIndexOf(".");
  return dot > 0 ? filename.slice(0, dot) : filename;
}

// ---- Tabs ----

function showTab(tab) {
  const known = ["name", "pdf", "image", "citation", "settings"];
  const current = known.includes(tab) ? tab : "name";
  for (const id of known) $(id).hidden = id !== current;
  document.querySelectorAll("#tabs button").forEach((b) => {
    if (b.dataset.tab === current) b.setAttribute("aria-current", "page");
    else b.removeAttribute("aria-current");
  });
}

document.querySelectorAll("#tabs button").forEach((b) => {
  b.addEventListener("click", () => {
    location.hash = b.dataset.tab;
  });
});
window.addEventListener("hashchange", () => showTab(location.hash.slice(1)));

// ---- Drop zones ----

document.querySelectorAll(".drop").forEach((zone) => {
  const input = $(zone.dataset.input);
  zone.addEventListener("click", () => input.click());
  zone.addEventListener("dragover", (e) => {
    e.preventDefault();
    zone.classList.add("over");
  });
  zone.addEventListener("dragleave", () => zone.classList.remove("over"));
  zone.addEventListener("drop", (e) => {
    e.preventDefault();
    zone.classList.remove("over");
    input.dispatchEvent(new CustomEvent("files", { detail: [...e.dataTransfer.files] }));
  });
  input.addEventListener("change", () => {
    input.dispatchEvent(new CustomEvent("files", { detail: [...input.files] }));
    input.value = "";
  });
});

// A file dropped just outside a zone would otherwise replace this page.
window.addEventListener("dragover", (e) => e.preventDefault());
window.addEventListener("drop", (e) => e.preventDefault());

// ---- Name a file ----

let nameFile = null;

function applyTemplate(template, values, filename) {
  const dot = filename.lastIndexOf(".");
  const ext = dot > 0 ? filename.slice(dot) : "";
  const all = { ...values, title: values.title || stem(filename) };
  if (!String(all.version ?? "").trim()) template = template.replaceAll("_v{version}", "");
  let out = template.replace(/\{([a-zA-Z]+)\}/g, (_, key) => String(all[key] || "").trim().replace(/\s+/g, "_"));
  out = out.replace(/_{2,}/g, "_").replace(/^[_\- ]+|[_\- ]+$/g, "").replace(/[/\\:]/g, "-");
  return (out || "file") + ext;
}

function updateNamePreview() {
  $("nameGo").disabled = !nameFile || running.has($("nameResult"));
  $("namePreview").textContent = nameFile
    ? applyTemplate(settings.template, {
        class: $("nameClass").value,
        title: $("nameTitle").value,
        name: settings.name,
        version: $("nameVersion").value,
      }, nameFile.name)
    : "";
}

$("nameFile").addEventListener("files", (e) => {
  nameFile = e.detail[0] || null;
  report($("nameResult"), "");
  updateNamePreview();
});
for (const id of ["nameClass", "nameTitle", "nameVersion"]) $(id).addEventListener("input", updateNamePreview);

$("nameGo").addEventListener("click", () =>
  run($("nameResult"), updateNamePreview, async () => {
    const outName = $("namePreview").textContent;
    const classFolder = $("nameClass").value;
    const id = await upload(nameFile);
    const reply = await native({ op: "file.save", id, outName, classFolder });
    if (reply.moveRequested) report($("nameResult"), `Saved ${reply.file}. Check the Mac app’s notification for the filing result.`);
    else if (reply.moveError) report($("nameResult"), `Saved ${reply.file} to Downloads. ${reply.moveError}`, true, reply.file);
    else report($("nameResult"), `Saved ${reply.file} to Downloads.`, false, reply.file);
  })
);

// ---- PDF tools ----

let pdfs = [];

function renderPDFs() {
  const list = $("pdfList");
  list.replaceChildren(...pdfs.map((file, i) => {
    const li = document.createElement("li");
    const name = document.createElement("span");
    name.textContent = `${file.name} (${formatBytes(file.size)})`;
    const up = document.createElement("button");
    up.textContent = "Up";
    up.disabled = i === 0;
    up.addEventListener("click", () => {
      [pdfs[i - 1], pdfs[i]] = [pdfs[i], pdfs[i - 1]];
      renderPDFs();
    });
    const remove = document.createElement("button");
    remove.textContent = "Remove";
    remove.addEventListener("click", () => {
      pdfs.splice(i, 1);
      renderPDFs();
    });
    li.append(name, up, remove);
    return li;
  }));
  updatePDFButtons();
}

function updatePDFButtons() {
  const busy = running.has($("pdfResult"));
  $("pdfMerge").disabled = busy || pdfs.length < 2;
  $("pdfCompress").disabled = busy || pdfs.length < 1;
  $("pdfExtract").disabled = busy || pdfs.length < 1;
}

$("pdfFiles").addEventListener("files", (e) => {
  pdfs.push(...e.detail);
  report($("pdfResult"), "");
  renderPDFs();
});

$("pdfMerge").addEventListener("click", () =>
  run($("pdfResult"), updatePDFButtons, async () => {
    const files = [...pdfs];
    const ids = [];
    for (const file of files) ids.push(await upload(file));
    const reply = await native({ op: "pdf.merge", ids, outName: `${stem(files[0].name)}-merged.pdf` });
    report($("pdfResult"), `Saved ${reply.file} to Downloads.`, false, reply.file);
  })
);

$("pdfCompress").addEventListener("click", () =>
  run($("pdfResult"), updatePDFButtons, async () => {
    const [file] = pdfs;
    const id = await upload(file);
    const reply = await native({ op: "pdf.compress", id, outName: `${stem(file.name)}-compressed.pdf` });
    const message = reply.shrank
      ? `Saved ${reply.file}: ${formatBytes(reply.before)} down to ${formatBytes(reply.after)}.`
      : `This PDF can't get smaller this way, so ${reply.file} is an unchanged copy.`;
    report($("pdfResult"), message, false, reply.file);
  })
);

$("pdfExtract").addEventListener("click", () =>
  run($("pdfResult"), updatePDFButtons, async () => {
    const [file] = pdfs;
    const pages = $("pdfPages").value;
    const id = await upload(file);
    const reply = await native({ op: "pdf.extract", id, pages, outName: `${stem(file.name)}-pages.pdf` });
    report($("pdfResult"), `Saved ${reply.file} to Downloads.`, false, reply.file);
  })
);

// ---- Resize image ----

let imageFile = null;
let imageURL = "";

function updateImageButton() {
  const disabled = (!imageFile && !imageURL) || running.has($("imageResult"));
  $("imageGo").disabled = disabled;
  $("imageTransparent").disabled = disabled;
}

$("imageFile").addEventListener("files", (e) => {
  imageFile = e.detail[0] || null;
  imageURL = "";
  $("imageName").textContent = imageFile ? `${imageFile.name} (${formatBytes(imageFile.size)})` : "";
  updateImageButton();
  report($("imageResult"), "");
});

async function readWebResource(url, maxBytes, previewOnly = false) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), 30000);
  const chunks = [];
  let bytes = 0;
  try {
    const response = await fetch(url, { credentials: "omit", signal: controller.signal });
    if (!response.ok || !response.body) throw new Error("Couldn't load this link.");
    const type = response.headers.get("content-type") || "";
    if (previewOnly && type && !/^(text\/html|application\/xhtml\+xml)\b/i.test(type)) {
      throw new Error("This link doesn't return a webpage. Enter its source details manually.");
    }
    const reader = response.body.getReader();
    try {
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        const remaining = maxBytes - bytes;
        if (value.length > remaining) {
          if (!previewOnly) throw new Error("This web image exceeds 30 MB. Save it first and choose the local file.");
          chunks.push(value.slice(0, remaining));
          break;
        }
        bytes += value.length;
        chunks.push(value);
      }
    } finally {
      reader.cancel().catch(() => {});
    }
    return new Blob(chunks, { type });
  } finally {
    clearTimeout(timer);
  }
}

function imageSource() {
  if (imageFile) return { name: imageFile.name, data: imageFile };
  const path = new URL(imageURL).pathname;
  const name = path.split("/").pop() || "web-image";
  return { name, data: readWebResource(imageURL, 30 * 1024 * 1024) };
}

$("imageGo").addEventListener("click", () =>
  run($("imageResult"), updateImageButton, async () => {
    const source = imageSource();
    const format = $("imageFormat").value;
    const payload = { op: "image.resize", format, outName: `${stem(source.name)}-small.${format === "jpeg" ? "jpg" : "png"}` };
    const mb = parseFloat($("imageMB").value);
    const side = parseInt($("imageSide").value, 10);
    if (mb > 0) payload.maxBytes = Math.floor(mb * 1048576);
    if (side > 0) payload.maxDimension = side;
    payload.id = await upload(await source.data);
    const reply = await native(payload);
    const size = `${formatBytes(reply.bytes)}, ${reply.width} x ${reply.height}`;
    if (reply.metTarget) report($("imageResult"), `Saved ${reply.file} (${size}).`, false, reply.file);
    else report($("imageResult"), `Couldn't reach that size. The smallest result is ${reply.file} (${size}).`, true, reply.file);
  })
);

$("imageTransparent").addEventListener("click", () =>
  run($("imageResult"), updateImageButton, async () => {
    const source = imageSource();
    const id = await upload(await source.data);
    const reply = await native({ op: "image.transparent", id, outName: stem(source.name) + "-transparent.png" });
    report($("imageResult"), "Saved " + reply.file + " to Downloads.", false, reply.file);
  })
);

// ---- Citations ----

const citationFields = {
  url: $("citationURL"), style: $("citationStyle"), title: $("citationTitle"),
  site: $("citationSite"), author: $("citationAuthor"), date: $("citationDate"),
  publisher: $("citationPublisher"), accessed: $("citationAccessed"),
};
let loadingCitation = false;

function citationData() {
  const data = Object.fromEntries(Object.entries(citationFields).map(([key, field]) => [key, field.value]));
  return { ...data, organization: $("citationOrganization").checked };
}

function updateCitation() {
  const data = citationData();
  const url = SmallThingsCitation.webURL(data.url);
  $("citationLink").disabled = !url;
  $("citationDetails").disabled = !url || loadingCitation;
  $("citationPublisherLabel").hidden = data.style !== "mla";
  $("citationTitleHelp").textContent = data.style === "mla"
    ? "Use title case for an MLA webpage title."
    : "Use sentence case for an APA 7 webpage title.";
  $("citationPreview").replaceChildren();
  $("citationCopy").disabled = true;
  if (!url || !data.title.trim()) return;
  try {
    $("citationPreview").innerHTML = SmallThingsCitation.format(data).html;
    $("citationCopy").disabled = false;
  } catch (error) {
    $("citationPreview").textContent = error.message;
  }
}

function fillCitation(draft) {
  for (const [key, field] of Object.entries(citationFields)) {
    if (key !== "style") field.value = typeof draft[key] === "string" ? draft[key] : "";
  }
  $("citationOrganization").checked = draft.organization === true;
  updateCitation();
}

$("citationForm").addEventListener("input", updateCitation);
$("citationForm").addEventListener("submit", async (event) => {
  event.preventDefault();
  try {
    const { text, html } = SmallThingsCitation.format(citationData());
    await native({ op: "clipboard.write", text, html });
    report($("citationResult"), "Citation copied.");
  } catch (error) {
    report($("citationResult"), error.message, true);
  }
});
$("citationPaste").addEventListener("click", async () => {
  try {
    const { text } = await native({ op: "clipboard.read" });
    const url = SmallThingsCitation.webURL(text);
    if (!url) throw new Error("Copy a complete web link first.");
    if (url !== SmallThingsCitation.webURL(citationFields.url.value)) fillCitation({ url });
    report($("citationResult"), "Link added.");
  } catch (error) {
    report($("citationResult"), error.message, true);
  }
});
$("citationLink").addEventListener("click", async () => {
  const text = SmallThingsCitation.webURL(citationFields.url.value);
  if (!text) return;
  try {
    await native({ op: "clipboard.write", text });
    report($("citationResult"), "Link copied.");
  } catch (error) {
    report($("citationResult"), error.message, true);
  }
});
$("citationDetails").addEventListener("click", async () => {
  const before = citationData();
  const url = SmallThingsCitation.webURL(before.url);
  if (!url || loadingCitation) return;
  loadingCitation = true;
  updateCitation();
  report($("citationResult"), "Loading page details…");
  try {
    const body = await readWebResource(url, 512 * 1024, true);
    const template = document.createElement("template");
    template.innerHTML = await body.text();
    if (citationFields.url.value !== before.url) return;
    const details = SmallThingsCitation.pageDetails(template.content);
    for (const key of ["title", "site", "author", "date"]) {
      if (details[key] && citationFields[key].value === before[key]) {
        citationFields[key].value = details[key];
        if (key === "author" && $("citationOrganization").checked === before.organization) {
          $("citationOrganization").checked = details.organization;
        }
      }
    }
    report($("citationResult"), details.title ? "Review the page details before copying." : "No page title was found. Enter it manually.");
  } catch (error) {
    if (citationFields.url.value === before.url) report($("citationResult"), error.message, true);
  } finally {
    loadingCitation = false;
    updateCitation();
    if (citationFields.url.value !== before.url) report($("citationResult"), "");
  }
});

// ---- Settings ----

async function save() {
  try {
    await browser.storage.local.set({ settings });
    report($("settingsResult"), "Saved.");
  } catch (error) {
    report($("settingsResult"), error.message, true);
  }
}

function renderClasses() {
  const select = $("nameClass");
  const current = select.value;
  select.replaceChildren(new Option("No class (keep in Downloads)", ""), ...settings.classes.map((c) => new Option(c, c)));
  if (settings.classes.includes(current)) select.value = current;
}

function makeInput(value, placeholder, onInput) {
  const input = document.createElement("input");
  input.value = value;
  input.placeholder = placeholder;
  input.addEventListener("change", (e) => {
    onInput(e.target.value);
    save();
  });
  return input;
}

function renderProfiles() {
  $("profiles").replaceChildren(...settings.profiles.map((profile, p) => {
    const box = document.createElement("div");
    box.className = "profile";
    const name = makeInput(profile.name, "Profile name, like School", (v) => (profile.name = v));
    name.setAttribute("aria-label", "Profile name");
    box.append(name);
    profile.fields.forEach((field, f) => {
      const row = document.createElement("div");
      row.className = "field";
      const label = makeInput(field.label, "Label", (v) => (field.label = v));
      label.setAttribute("aria-label", "Field label");
      const value = makeInput(field.value, "Value", (v) => (field.value = v));
      value.setAttribute("aria-label", "Field value");
      const remove = document.createElement("button");
      remove.textContent = "Remove";
      remove.addEventListener("click", () => {
        profile.fields.splice(f, 1);
        save();
        renderProfiles();
      });
      row.append(label, value, remove);
      box.append(row);
    });
    const actions = document.createElement("div");
    actions.className = "field-actions";
    const add = document.createElement("button");
    add.textContent = "Add field";
    add.disabled = profile.fields.length >= 9;
    add.addEventListener("click", () => {
      profile.fields.push({ label: "", value: "" });
      save();
      renderProfiles();
    });
    const del = document.createElement("button");
    del.textContent = "Delete profile";
    del.addEventListener("click", () => {
      settings.profiles.splice(p, 1);
      save();
      renderProfiles();
    });
    actions.append(add, del);
    box.append(actions);
    return box;
  }));
}

$("addProfile").addEventListener("click", () => {
  settings.profiles.push({ name: "", fields: [{ label: "", value: "" }] });
  save();
  renderProfiles();
});
$("setBubble").addEventListener("change", (e) => {
  settings.rightClickBubble = e.target.checked;
  save();
});
$("setName").addEventListener("change", (e) => {
  settings.name = e.target.value.trim();
  save();
  updateNamePreview();
});
$("setTemplate").addEventListener("change", (e) => {
  settings.template = e.target.value.trim() || DEFAULTS.template;
  e.target.value = settings.template;
  save();
  updateNamePreview();
});
$("setClasses").addEventListener("change", (e) => {
  settings.classes = e.target.value.split("\n").map((c) => c.trim()).filter(Boolean);
  save();
  renderClasses();
});
$("openApp").addEventListener("click", () => native({ op: "app.open" }).catch((e) => report($("settingsResult"), e.message, true)));

(async function start() {
  const [tab, encodedDraft] = location.hash.slice(1).split("/", 2);
  if (encodedDraft) {
    history.replaceState(null, "", "#" + tab);
    try {
      const draft = JSON.parse(decodeURIComponent(encodedDraft));
      if (tab === "citation") fillCitation(draft);
      if (tab === "image") {
        imageURL = SmallThingsCitation.webURL(draft.url);
        $("imageName").textContent = imageURL;
        updateImageButton();
      }
    } catch (error) {
      report($(tab === "image" ? "imageResult" : "citationResult"), "Couldn't load the selected item.", true);
    }
  }
  showTab(tab);
  updateCitation();
  const stored = await browser.storage.local.get("settings");
  settings = { ...DEFAULTS, ...stored.settings, bubble: false };
  $("setBubble").checked = settings.rightClickBubble;
  $("setName").value = settings.name;
  $("setTemplate").value = settings.template;
  $("setClasses").value = settings.classes.join("\n");
  renderClasses();
  renderProfiles();
})();
