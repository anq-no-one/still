const STILL = "http://127.0.0.1:47311/captions";

async function updatedOnDisk() {
  const manifest = await fetch(chrome.runtime.getURL("manifest.json"), { cache: "no-store" });
  return (await manifest.json()).version !== chrome.runtime.getManifest().version;
}

chrome.runtime.onMessage.addListener((message, _sender, reply) => {
  if (message === "opened") {
    updatedOnDisk().then((updated) => {
      reply(updated);
      if (updated) {
        setTimeout(() => chrome.runtime.reload(), 100);
      }
    });
    return true;
  }
  fetch(STILL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(message),
  }).catch(() => {});
});
