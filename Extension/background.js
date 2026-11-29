const STILL = "http://127.0.0.1:47311/captions";

chrome.runtime.onMessage.addListener((report) => {
  fetch(STILL, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(report),
  }).catch(() => {});
});
