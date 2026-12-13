const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const vm = require("node:vm");
const { format, webURL } = require("../Extension/Resources/citation.js");

const source = {
  url: "https://example.org/field-guide",
  title: "A field guide to local plants",
  site: "City Nature",
  author: "Torres, Maya; Bell, Riley J.",
  date: "2025-09-14",
};

test("APA 7 formats personal authors, full date, and italic webpage title", () => {
  const result = format({ ...source, style: "apa" });
  assert.equal(result.text, "Torres, M., & Bell, R. J. (2025, September 14). A field guide to local plants. City Nature. https://example.org/field-guide");
  assert.match(result.html, /<i>A field guide to local plants<\/i>/);
});

test("APA 7 starts with the title when author is missing and uses n.d. for no date", () => {
  const result = format({ ...source, author: "", date: "", style: "apa" });
  assert.equal(result.text, "A field guide to local plants. (n.d.). City Nature. https://example.org/field-guide");
});

test("APA 7 omits a repeated organization name and retains a provided retrieval date", () => {
  const result = format({ ...source, author: "City Nature", organization: true, date: "2025", accessed: "2026-01-04", style: "apa" });
  assert.equal(result.text, "City Nature. (2025). A field guide to local plants. Retrieved January 4, 2026, from https://example.org/field-guide");
});

test("MLA 9 formats the website container and includes a distinct publisher", () => {
  const result = format({ ...source, title: "A Field Guide to Local Plants", publisher: "Parks Office", style: "mla" });
  assert.equal(result.text, "Torres, Maya, and Riley J. Bell. “A Field Guide to Local Plants.” City Nature, Parks Office, 14 Sept. 2025, example.org/field-guide.");
  assert.match(result.html, /<i>City Nature<\/i>/);
});

test("MLA 9 uses et al. with three authors and can cite an undated page", () => {
  const result = format({ ...source, author: source.author + "; Yang, Wei", title: "Which Plants Belong Here?", date: "", accessed: "2026-07-03", style: "mla" });
  assert.equal(result.text, "Torres, Maya, et al. “Which Plants Belong Here?” City Nature, example.org/field-guide. Accessed 3 July 2026.");
});

test("rejects invalid publication dates and unsafe links and escapes rich text", () => {
  for (const date of ["2025-02-29", "2025-06-00", "2025-13", "June 2025"]) {
    assert.throws(() => format({ ...source, date }), /date/i);
  }
  assert.equal(webURL("javascript:alert(1)"), "");
  assert.equal(webURL("https://user:password@example.org/"), "");
  assert.equal(webURL(" HTTPS://example.org "), "https://example.org/");
  const result = format({ ...source, title: '<script>("plants & trees")</script>' });
  assert.match(result.html, /&lt;script&gt;\(&quot;plants &amp; trees&quot;\)&lt;\/script&gt;/);
  assert.doesNotMatch(result.html, /<script>/);
});

test("the native formatter can use a validated URL in JavaScriptCore's browser-free context", () => {
  const script = fs.readFileSync(require.resolve("../Extension/Resources/citation.js"), "utf8");
  const nativeFormat = vm.runInNewContext(script + "\nSmallThingsCitation.format");
  const data = { ...source, style: "apa" };
  assert.equal(nativeFormat(data, source.url).text, format(data).text);
});
