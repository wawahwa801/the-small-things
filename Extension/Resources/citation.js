/* Formatting for standard webpages. Rich and plain output share the same text. */
const SmallThingsCitation = (() => {
  const clean = (value) => String(value ?? "").trim().replace(/\s+/g, " ");
  const period = (value) => /[.!?…]$/.test(value) ? value : value + ".";
  const escapeHTML = (value) => value.replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);

  function webURL(value) {
    try {
      const url = new URL(clean(value));
      return ["http:", "https:"].includes(url.protocol) && !url.username && !url.password ? url.href : "";
    } catch {
      return "";
    }
  }

  function pageDetails(root) {
    const meta = (selector) => clean(root.querySelector(selector)?.getAttribute("content"));
    const author = meta('meta[name="author"]');
    const site = meta('meta[property="og:site_name"]');
    return {
      title: meta('meta[property="og:title"]') || clean(root.querySelector("title")?.textContent),
      site,
      author,
      organization: Boolean(author && author.toLowerCase() === site.toLowerCase()),
      date: meta('meta[property="article:published_time"]').match(/^\d{4}(?:-\d{2}){0,2}/)?.[0] || "",
    };
  }

  function publicationDate(value) {
    if (!value) return null;
    const match = /^(\d{4})(?:-(\d{2})(?:-(\d{2}))?)?$/.exec(value);
    if (!match || Number(match[1]) < 1000) throw new Error("Use YYYY, YYYY-MM, or YYYY-MM-DD for the publication date.");
    const [, year, month, day] = match;
    const date = new Date(Date.UTC(Number(year), Number(month || 1) - 1, Number(day || 1)));
    if (date.getUTCFullYear() !== Number(year) || (month && date.getUTCMonth() + 1 !== Number(month)) ||
        (day && date.getUTCDate() !== Number(day))) {
      throw new Error("Enter a valid publication date.");
    }
    return { year, month: month ? Number(month) - 1 : null, day: day ? Number(day) : null };
  }

  function formatAuthors(value, organization, mla) {
    if (organization) return clean(value);
    const names = value.split(";").map(clean).filter(Boolean).map((name) => {
      const comma = name.indexOf(",");
      if (comma >= 0) return { last: clean(name.slice(0, comma)), first: clean(name.slice(comma + 1)) };
      const parts = name.split(" ");
      return { last: parts.pop(), first: parts.join(" ") };
    });
    if (!names.length) return "";
    if (mla) {
      const [first, second] = names;
      const initial = [first.last, first.first].filter(Boolean).join(", ");
      if (names.length > 2) return initial + ", et al.";
      return second ? initial + ", and " + [second.first, second.last].filter(Boolean).join(" ") : initial;
    }
    const formatted = names.map(({ last, first }) => {
      const initials = first.split(" ").filter(Boolean).map((part) =>
        part.split("-").filter(Boolean).map((name) => Array.from(name)[0].toUpperCase() + ".").join("-")).join(" ");
      return [last, initials].filter(Boolean).join(", ");
    });
    if (formatted.length > 20) return formatted.slice(0, 19).join(", ") + ", … " + formatted.at(-1);
    if (formatted.length === 1) return formatted[0];
    return formatted.slice(0, -1).join(", ") + ", & " + formatted.at(-1);
  }

  function format(data, normalizedURL) {
    // The native app validates the URL with Foundation before calling this formatter in JavaScriptCore.
    const url = normalizedURL || webURL(data.url);
    if (!url) throw new Error("Enter a complete web link beginning with https:// or http://.");
    const title = clean(data.title);
    if (!title) throw new Error("Enter the webpage title to create a citation.");
    const mla = data.style === "mla";
    const author = formatAuthors(clean(data.author), data.organization, mla);
    const site = clean(data.site);
    const publisher = clean(data.publisher);
    const published = publicationDate(clean(data.date));
    const accessed = publicationDate(clean(data.accessed));
    const same = (a, b) => a.toLowerCase() === b.toLowerCase();
    const segments = [];
    const add = (value, italic = false) => segments.push({ value, italic });
    const addTitle = (value) => {
      add(value, true);
      if (period(value) !== value) add(".");
    };
    const months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];
    const mlaMonths = ["Jan.", "Feb.", "Mar.", "Apr.", "May", "June", "July", "Aug.", "Sept.", "Oct.", "Nov.", "Dec."];
    const mlaDate = ({ year, month, day }) => [day, mlaMonths[month], year].filter(Boolean).join(" ");

    if (mla) {
      if (author && (!data.organization || (!same(author, publisher) && !same(author, site)))) add(period(author) + " ");
      add("“" + period(title) + "” ");
      if (site) {
        add(site, true);
        add(", ");
      }
      if (publisher && !same(publisher, site)) add(publisher + ", ");
      if (published) add(mlaDate(published) + ", ");
      add(period(url.replace(/^https?:\/\//, "")));
      if (accessed) add(" Accessed " + period(mlaDate(accessed)));
    } else {
      const apaDate = ({ year, month, day }) =>
        month === null ? year : year + ", " + months[month] + (day ? " " + day : "");
      const label = published ? apaDate(published) : "n.d.";
      if (author) {
        add(period(author) + " (" + label + "). ");
        addTitle(title);
        add(" ");
      } else {
        addTitle(title);
        add(" (" + label + "). ");
      }
      if (site && !(data.organization && same(author, site))) add(period(site) + " ");
      if (accessed) {
        if (!accessed.day) throw new Error("Enter the full access date for APA 7.");
        add("Retrieved " + months[accessed.month] + " " + accessed.day + ", " + accessed.year + ", from ");
      }
      add(url);
    }
    return {
      text: segments.map(({ value }) => value).join(""),
      html: "<p>" + segments.map(({ value, italic }) => italic ? "<i>" + escapeHTML(value) + "</i>" : escapeHTML(value)).join("") + "</p>",
    };
  }

  return { format, webURL, pageDetails };
})();
if (typeof module !== "undefined") module.exports = SmallThingsCitation;
