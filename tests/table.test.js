const test = require("node:test");
const assert = require("node:assert");
const { parseTable, toTSV } = require("../Extension/Resources/table.js");

test("reads tab-separated text", () => {
  const { rows, format } = parseTable("Name\tAge\nAda\t36\n");
  assert.strictEqual(format, "tab");
  assert.deepStrictEqual(rows, [["Name", "Age"], ["Ada", "36"]]);
});

test("reads quoted CSV with commas and escaped quotes", () => {
  const { rows } = parseTable('Name,Note\n"Lovelace, Ada","said ""hi"""\nBob,ok');
  assert.deepStrictEqual(rows[1], ["Lovelace, Ada", 'said "hi"']);
  assert.deepStrictEqual(rows[2], ["Bob", "ok"]);
});

test("reads markdown tables and drops the rule line", () => {
  const { rows, format } = parseTable("| A | B |\n|---|:--|\n| 1 | 2 |");
  assert.strictEqual(format, "pipe");
  assert.deepStrictEqual(rows, [["A", "B"], ["1", "2"]]);
});

test("reads columns aligned with several spaces, keeping single spaces in cells", () => {
  const { rows } = parseTable("Item Name    Price\nBig Lamp     12.50\nSmall Desk   80.00");
  assert.deepStrictEqual(rows, [["Item Name", "Price"], ["Big Lamp", "12.50"], ["Small Desk", "80.00"]]);
});

test("reads single-space columns only when all lines agree", () => {
  assert.deepStrictEqual(parseTable("Name Age\nAda 36\nBob 25").rows[2], ["Bob", "25"]);
  assert.strictEqual(parseTable("this is a sentence\nand another much longer one here").format, "lines");
});

test("prose with a comma stays as one cell", () => {
  const { rows, format } = parseTable("Hello, world");
  assert.strictEqual(format, "lines");
  assert.deepStrictEqual(rows, [["Hello, world"]]);
});

test("short rows are padded so columns stay lined up", () => {
  const { rows } = parseTable("a\tb\tc\n1\t2\t3\n4\t5");
  assert.deepStrictEqual(rows[2], ["4", "5", ""]);
});

test("handles Windows line endings and blank lines", () => {
  assert.deepStrictEqual(parseTable("a\tb\r\n\r\n1\t2\r\n").rows, [["a", "b"], ["1", "2"]]);
});

test("empty input gives no rows", () => {
  assert.deepStrictEqual(parseTable("  \n ").rows, []);
});

test("TSV output can't be broken by tabs or newlines inside cells", () => {
  assert.strictEqual(toTSV([["a\tb", "c\nd"], ["e", "f"]]), "a b\tc d\ne\tf");
});

test("keeps dashes in TSV and plain text", () => {
  assert.deepStrictEqual(parseTable("A\tB\n--\t--").rows, [["A", "B"], ["--", "--"]]);
  assert.deepStrictEqual(parseTable("---").rows, [["---"]]);
});
