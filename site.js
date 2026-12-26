// This runs before the page shows, so that it never flashes the wrong colors.
const root = document.currentScript.dataset.root;
let mode;
try {
  mode = localStorage.getItem("themeMode");
} catch {}
mode ??= matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
document.documentElement.classList.toggle("dark", mode === "dark");

document.addEventListener("DOMContentLoaded", () => {
  for (const pre of document.querySelectorAll("pre")) {
    const box = document.createElement("div");
    const button = document.createElement("button");
    box.className = "code";
    button.className = "copy";
    button.textContent = "Copy";
    button.onclick = async () => {
      await navigator.clipboard.writeText(pre.innerText);
      button.textContent = "Copied";
      setTimeout(() => (button.textContent = "Copy"), 1500);
    };
    pre.replaceWith(box);
    box.append(pre, button);
  }

  const dialog = document.querySelector("#search");
  const input = dialog.querySelector("input");
  const list = dialog.querySelector("ul");
  let index;

  const open = async () => {
    dialog.showModal();
    input.select();
    index ??= await (await fetch(`${root}search.json`)).json();
    show();
  };

  // Names count more than text.
  const score = (entry, words) => {
    const title = `${entry.page} ${entry.heading}`.toLowerCase();
    const text = entry.text.toLowerCase();
    let total = 0;
    for (const word of words) {
      if (title.split(/\W+/).includes(word)) total += 4;
      else if (title.includes(word)) total += 3;
      else if (text.includes(word)) total += 1;
      else return 0;
    }
    return total + (entry.heading ? 0 : 0.5);
  };

  const show = () => {
    const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    const shown = {}; // at most three sections of a page
    const found = (words.length ? index : [])
      .map((entry) => ({ entry, score: score(entry, words) }))
      .filter((x) => x.score > 0)
      .sort((a, b) => b.score - a.score)
      .filter(({ entry }) => (shown[entry.page] = (shown[entry.page] ?? 0) + 1) < 4)
      .slice(0, 12);
    list.replaceChildren(
      ...found.map(({ entry }, i) => {
        const item = document.createElement("li");
        const link = document.createElement("a");
        const about = document.createElement("small");
        link.href = root + entry.url;
        link.className = i === 0 ? "first" : "";
        link.textContent = [entry.page, entry.heading].filter(Boolean).join(": ");
        about.textContent = entry.text.slice(0, 120);
        link.append(about);
        item.append(link);
        return item;
      }),
    );
    if (words.length && !found.length) list.textContent = "Nothing matches.";
  };

  document.querySelector("#search-button").onclick = open;
  input.oninput = () => index && show();
  dialog.onclick = (event) => {
    if (event.target === dialog || event.target.closest("a")) dialog.close();
  };
  document.addEventListener("keydown", (event) => {
    const typing = event.target.closest("input, textarea");
    const shortcut = event.key === "k" && (event.metaKey || event.ctrlKey);
    if (shortcut || (event.key === "/" && !typing)) {
      event.preventDefault();
      if (!dialog.open) open();
    } else if (event.key === "Enter" && event.target === input) {
      list.querySelector("a")?.click();
    }
  });
});
