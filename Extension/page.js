const requestFrame = window.requestAnimationFrame.bind(window);
const cancelFrame = window.cancelAnimationFrame.bind(window);
const waiting = new Map();

function runSoon(callback) {
  return -setTimeout(() => callback(performance.now()), 16);
}

window.requestAnimationFrame = (callback) => {
  if (document.hidden) {
    return runSoon(callback);
  }
  const id = requestFrame((time) => {
    waiting.delete(id);
    callback(time);
  });
  waiting.set(id, callback);
  return id;
};

window.cancelAnimationFrame = (id) => {
  if (id < 0) {
    clearTimeout(-id);
    return;
  }
  cancelFrame(id);
  const timer = waiting.get(id);
  waiting.delete(id);
  if (typeof timer === "number") {
    clearTimeout(-timer);
  }
};

document.addEventListener("visibilitychange", () => {
  if (!document.hidden) {
    return;
  }
  for (const [id, callback] of waiting) {
    if (typeof callback === "function") {
      cancelFrame(id);
      waiting.set(id, runSoon((time) => {
        waiting.delete(id);
        callback(time);
      }));
    }
  }
});
