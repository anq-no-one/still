const ids = new WeakMap();
let nextID = 1;
let wasInMeeting = false;
let lastCaptionsAttempt = 0;

function inMeeting() {
  return Boolean(
    document.querySelector('[data-call-ended="false"]') ||
      document.querySelector('button[aria-label*="Leave call" i]')
  );
}

function captionsRegion() {
  return document.querySelector('[role="region"][aria-label="Captions"]');
}

function idOf(node) {
  if (!ids.has(node)) {
    ids.set(node, `meet-${nextID++}`);
  }
  return ids.get(node);
}

function captionRows(region) {
  const rows = [];
  for (const block of region.children) {
    const lines = block.innerText
      .split("\n")
      .map((line) => line.trim())
      .filter(Boolean);
    if (lines.length < 2) {
      continue;
    }
    rows.push({ id: idOf(block), speaker: lines[0], text: lines.slice(1).join(" ") });
  }
  return rows;
}

function turnCaptionsOn() {
  const now = Date.now();
  if (now - lastCaptionsAttempt < 60000) {
    return;
  }
  lastCaptionsAttempt = now;
  const button = document.querySelector(
    'button[aria-label="Turn on captions"], button[aria-label="Turn on live captions"]'
  );
  button?.click();
}

function tick() {
  const active = inMeeting();
  if (!active && !wasInMeeting) {
    return;
  }
  wasInMeeting = active;

  const region = active ? captionsRegion() : null;
  if (active && !region) {
    turnCaptionsOn();
  }
  chrome.runtime.sendMessage({
    inMeeting: active,
    title: document.title.replace(/^Meet - /, ""),
    rows: region ? captionRows(region) : [],
  });
}

setInterval(tick, 1000);
