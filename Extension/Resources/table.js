// Turns messy copied text into rows. Used by the content script and by the Node tests.
(function (root) {
  function splitQuoted(line, delimiter) {
    const cells = [];
    let current = "";
    let quoted = false;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (ch === '"') {
        if (quoted && line[i + 1] === '"') {
          current += '"';
          i++;
        } else if (quoted || current.trim() === "") {
          quoted = !quoted;
          if (quoted) current = "";
        } else {
          current += ch;
        }
      } else if (ch === delimiter && !quoted) {
        cells.push(current);
        current = "";
      } else {
        current += ch;
      }
    }
    cells.push(current);
    return cells;
  }

  const SPLITTERS = [
    { name: "tab", split: (l) => splitQuoted(l, "\t"), singleLineOk: true },
    { name: "pipe", split: (l) => l.replace(/^\s*\|/, "").replace(/\|\s*$/, "").split("|"), singleLineOk: true },
    { name: "comma", split: (l) => splitQuoted(l, ","), singleLineOk: false },
    { name: "semicolon", split: (l) => splitQuoted(l, ";"), singleLineOk: false },
    { name: "spaces", split: (l) => l.trim().split(/\s{2,}/), singleLineOk: false },
  ];

  function score(lines, splitter) {
    const counts = lines.map((l) => splitter.split(l).length);
    const tally = {};
    counts.forEach((c) => (tally[c] = (tally[c] || 0) + 1));
    let columns = 1;
    let agreeing = 0;
    for (const [count, seen] of Object.entries(tally)) {
      if (seen > agreeing || (seen === agreeing && Number(count) > columns)) {
        columns = Number(count);
        agreeing = seen;
      }
    }
    return { columns, agreement: agreeing / lines.length };
  }

  function isMarkdownRule(line) {
    return line.includes("|") && !line.includes("\t") && /^\s*\|?[\s:-]*-{2,}[\s:|-]*\|?\s*$/.test(line);
  }

  function parseTable(text) {
    const lines = String(text)
      .replace(/\r\n?/g, "\n")
      .split("\n")
      .filter((l) => l.trim() !== "" && !isMarkdownRule(l));
    if (lines.length === 0) return { rows: [], format: "empty" };

    let best = null;
    for (const splitter of SPLITTERS) {
      if (lines.length === 1 && !splitter.singleLineOk) continue;
      const { columns, agreement } = score(lines, splitter);
      if (columns < 2 || agreement < 0.6) continue;
      // Earlier splitters are less likely to appear by accident, so only a clear win replaces one.
      if (!best || agreement > best.agreement + 0.2) best = { splitter, agreement };
    }

    // Plain space-separated columns are only trusted when every line agrees.
    if (!best && lines.length >= 2) {
      const splitter = { name: "space", split: (l) => l.trim().split(/\s+/) };
      const { columns, agreement } = score(lines, splitter);
      if (columns >= 2 && agreement === 1) best = { splitter, agreement };
    }

    if (!best) return { rows: lines.map((l) => [l.trim()]), format: "lines" };

    const rows = lines.map((l) => best.splitter.split(l).map((c) => c.trim()));
    const width = rows.reduce((max, row) => Math.max(max, row.length), 0);
    rows.forEach((r) => {
      while (r.length < width) r.push("");
    });
    return { rows, format: best.splitter.name };
  }

  function toTSV(rows) {
    return rows.map((r) => r.map((c) => String(c).replace(/[\t\r\n]+/g, " ")).join("\t")).join("\n");
  }

  const api = { parseTable, toTSV };
  if (typeof module !== "undefined" && module.exports) module.exports = api;
  root.SmallThingsTable = api;
})(typeof globalThis !== "undefined" ? globalThis : this);
