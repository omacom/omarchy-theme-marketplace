import { Controller } from "@hotwired/stimulus"

// Pixel-drawn OMARCHY wordmark for the home hero, ported from the Omarchy plugin marketplace
// (omacom/omarchy-plugin-marketplace, site/assets/js/app.js `setupHeroWordmark`, MIT, © 2026 HANCORE).
// It etches itself in with one of eight effects on load and on every click (`?etch=<name>` picks one),
// then a dissolve sweeps across it now and then and follows the mouse. Colors are bands mixed from
// --primary and --background, redone when the light/dark toggle flips. Under prefers-reduced-motion
// it draws the settled wordmark once. Changes from upstream: tokens, the `dark` class observer, and
// teardown on disconnect for Turbo navigation.
export default class extends Controller {
  static targets = ["canvas"]

  connect() {
    this.teardown = setupHeroWordmark(this.element, this.canvasTarget)
  }

  disconnect() {
    this.teardown?.()
  }
}

// Draws `draw` at up to framesPerSecond while the element is on screen and the tab is visible.
// Returns a function that stops it.
function runVisibleAnimation(element, draw, framesPerSecond = 60) {
  let frame = 0
  let visible = false
  let nextDrawAt = 0
  const frameInterval = 1000 / framesPerSecond
  const active = () => visible && document.visibilityState === "visible"
  const tick = (now) => {
    frame = 0
    if (!active()) return
    if (!nextDrawAt || now >= nextDrawAt) {
      nextDrawAt = now + frameInterval - 1
      draw(now)
    }
    frame = requestAnimationFrame(tick)
  }
  const sync = () => {
    if (active() && !frame) frame = requestAnimationFrame(tick)
    if (!active() && frame) {
      cancelAnimationFrame(frame)
      frame = 0
    }
  }
  const observer = new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting
    sync()
  })
  observer.observe(element)
  document.addEventListener("visibilitychange", sync)
  return () => {
    observer.disconnect()
    document.removeEventListener("visibilitychange", sync)
    if (frame) cancelAnimationFrame(frame)
    frame = 0
  }
}

let probe
// Any CSS color (oklch, color-mix, hex…) to [r, g, b], or null if the browser cannot paint it.
function resolveRgb(value) {
  if (!value?.trim()) return null
  probe ||= document.createElement("canvas").getContext("2d", { willReadFrequently: true })
  if (!probe) return null
  probe.clearRect(0, 0, 1, 1)
  probe.fillStyle = "#000"
  probe.fillStyle = value.trim()
  probe.fillRect(0, 0, 1, 1)
  const [r, g, b, a] = probe.getImageData(0, 0, 1, 1).data
  return a ? [r, g, b] : null
}

function setupHeroWordmark(frame, canvas) {
  const context = canvas.getContext("2d");
  if (!context) return null;

  // Official OMARCHY brand wordmark pixel matrix (81 cols x 19 rows, from omarchy-wordmark.svg)
  const wordmark = [
    "                 ###                                                             ",
    "  #####      ###########      #######    #######    #######    #   #      #   #  ",
    " #######    #############    ########   ########   ########   ##   ##    ##   ## ",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   ###  ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   ###  ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   ##   ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   #    ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###        ###   ###  ###   ###",
    "###   ###  ###   ###   ### ########## #########   ###       ########### #########",
    "###   ###  ###   ###   ### ########## ########    ###      ###########  #########",
    "###   ###  ###   ###   ###  ###   ###  ###        ###        ###   ###        ###",
    "###   ###  ###   ###   ###  ###   ### ##########  ###   #    ###   ###   ##   ###",
    "###   ###  ###   ###   ###  ###   ### ##########  ###   ##   ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   ###  ###   ###  ###   ###",
    "###   ###  ###   ###   ###  ###   ###  ###   ###  ###   ###  ###   ###  ###   ###",
    " #######    ##   ###   ##   ###   ##   ###   ###  ########   ###   ##    ####### ",
    "  #####      #   ###   #    ###   #    ###   ###  #######    ###   #      #####  ",
    "                                       ###   ##                                  ",
    "                                       ###   #                                   ",
  ];

  // Signature omarchy.org wordmark etch effects (random on load & click, or ?etch=<name>)
  const effects = ["laseretch", "beams", "rain", "decrypt", "scattered", "middleout", "waves", "wipe"];
  const rows = wordmark.length;
  const cols = wordmark[0].length;
  const cells = [];
  for (let y = 0; y < rows; y += 1) {
    const line = wordmark[y];
    for (let x = 0; x < cols; x += 1) {
      if (line[x] === " ") continue;
      const hash = Math.abs(Math.sin(x * 12.9898 + y * 78.233) * 43758.5453) % 1;
      const hash2 = Math.abs(Math.sin(x * 39.3468 + y * 11.135) * 24634.6345) % 1;
      cells.push({
        x,
        y,
        order: cells.length,
        hash,
        scatterX: (hash - 0.5) * cols * 1.15,
        scatterY: (hash2 - 0.5) * rows * 2.2,
      });
    }
  }
  const totalCells = cells.length;
  const cellSize = 12;
  const logicalWidth = cols * cellSize;
  const logicalHeight = rows * cellSize;

  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  let accentColorValue = "#9ece6a";
  let sparkColorValue = "#daecc6";
  let bandPalette = ["#daecc6", "#bbdd97", "#9ece6a", "#678549", "#39482e"];
  let isLight = false;
  let pointerCol = -999;
  let pointerRow = -999;
  let pointerActive = false;
  const startedAt = performance.now();

  let lastEffect = "";
  const pickEffect = (preferred = "") => {
    if (preferred && effects.includes(preferred)) {
      lastEffect = preferred;
      return preferred;
    }
    const pool = effects.filter((name) => name !== lastEffect);
    const chosen = pool[Math.floor(Math.random() * pool.length)];
    lastEffect = chosen;
    return chosen;
  };
  const requestedEffect = (() => {
    try {
      const value = new URLSearchParams(window.location.search).get("etch") || "";
      return effects.includes(value) ? value : "";
    } catch {
      return "";
    }
  })();

  let activeEffect = pickEffect(requestedEffect);
  let effectStartedAt = reducedMotion ? -99999 : 0;
  const effectDuration = (name) => {
    if (name === "laseretch") return 2.1;
    if (name === "rain" || name === "scattered") return 1.85;
    if (name === "decrypt" || name === "beams") return 1.75;
    return 1.55;
  };

  const mixRgb = (a, b, ratio) => {
    const ch = (i) => Math.round(a[i] * (1 - ratio) + b[i] * ratio).toString(16).padStart(2, "0");
    return `#${ch(0)}${ch(1)}${ch(2)}`;
  };

  let needsRedraw = true;

  const updateColors = () => {
    // Resolve the tokens to RGB through a 1x1 canvas: they are oklch(), and the band mixing needs numbers.
    const styles = getComputedStyle(frame);
    isLight = !document.documentElement.classList.contains("dark");
    const accentRgb = resolveRgb(styles.getPropertyValue("--primary")) || [158, 206, 106];
    const bgRgb = resolveRgb(styles.getPropertyValue("--background")) || (isLight ? [250, 250, 250] : [10, 10, 10]);
    accentColorValue = mixRgb(accentRgb, accentRgb, 0); // as hex
    const peakRgb = isLight ? [0, 0, 0] : [255, 255, 255];
    // Exact omarchy.org 5-band stepped palette: crest, hover, lit, mid, dim
    bandPalette = [
      mixRgb(accentRgb, peakRgb, 0.62),
      mixRgb(accentRgb, peakRgb, 0.30),
      accentColorValue,
      mixRgb(accentRgb, bgRgb, 0.38),
      mixRgb(accentRgb, bgRgb, 0.70),
    ];
    sparkColorValue = bandPalette[0];
    needsRedraw = true;
  };

  const resize = () => {
    const density = Math.min(window.devicePixelRatio || 1, 2);
    canvas.width = logicalWidth * density;
    canvas.height = logicalHeight * density;
    context.setTransform(density, 0, 0, density, 0, 0);
    needsRedraw = true;
  };

  const bandColor = (row) => {
    if (row <= 4) return bandPalette[0];
    if (row <= 6) return bandPalette[1];
    if (row <= 10) return bandPalette[2];
    if (row <= 13) return bandPalette[3];
    return bandPalette[4];
  };

  let lastFill = "";
  let lastAlpha = 1;
  const setFill = (color, alpha = 1) => {
    if (lastFill !== color) {
      context.fillStyle = color;
      lastFill = color;
    }
    if (lastAlpha !== alpha) {
      context.globalAlpha = alpha;
      lastAlpha = alpha;
    }
  };

  const drawRestCell = (cell, px, py, boost = 0) => {
    const color = boost > 0.55 ? bandPalette[0] : boost > 0.2 ? bandPalette[1] : bandColor(cell.y);
    setFill(color, 1);
    context.fillRect(px, py, cellSize, cellSize);
  };

  const drawSubpixelLace = (cell, px, py, intensity, t) => {
    const flicker = Math.floor(t * 9 + cell.hash * 29);
    for (let sy = 0; sy < 3; sy += 1) {
      for (let sx = 0; sx < 3; sx += 1) {
        const bit = ((cell.x * 11 + cell.y * 17 + sx * 5 + sy * 7 + flicker) % 13) / 13;
        if (intensity > 0.68 && bit < 0.42) continue;
        if (intensity > 0.36 && bit < 0.18) continue;
        const isSpark = bit > 0.38;
        setFill(isSpark ? sparkColorValue : accentColorValue, isSpark ? 0.86 : 0.7);
        context.fillRect(px + sx * 4 + 1, py + sy * 4 + 1, 2, 2);
      }
    }
  };

  const draw = (now) => {
    if (!effectStartedAt) effectStartedAt = now;
    const t = (now - startedAt) * 0.001;
    const elapsed = (now - effectStartedAt) * 0.001;
    const duration = effectDuration(activeEffect);
    const p = reducedMotion ? 1 : Math.max(0, Math.min(1, elapsed / duration));
    const etching = !reducedMotion && p < 1;
    const sweepCycle = (t + 2.1) % 11.5;
    const sweepActive = !reducedMotion && sweepCycle < 4.6;

    if (!etching && !sweepActive && !pointerActive && !needsRedraw) return;
    context.clearRect(0, 0, logicalWidth, logicalHeight);
    lastFill = "";
    lastAlpha = -1;

    if (etching) {
      needsRedraw = true;
      if (activeEffect === "laseretch") {
        const head = p * totalCells;
        const headCell = cells[Math.min(totalCells - 1, Math.floor(head))];
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          if (index > head) continue;
          const dist = head - index;
          const px = cell.x * cellSize;
          const py = cell.y * cellSize;
          if (dist < 18) {
            drawRestCell(cell, px, py, 1 - dist / 18);
          } else {
            drawRestCell(cell, px, py, 0);
          }
        }
        // Twin laser diagonal beam + sparks at active carve point
        if (headCell) {
          const hx = headCell.x * cellSize + cellSize * 0.5;
          const hy = headCell.y * cellSize + cellSize * 0.5;
          context.strokeStyle = sparkColorValue;
          context.lineWidth = 2;
          context.globalAlpha = 0.82;
          lastAlpha = 0.82;
          context.beginPath();
          context.moveTo(hx - 44, 0);
          context.lineTo(hx, hy);
          context.moveTo(hx + 28, 0);
          context.lineTo(hx, hy);
          context.stroke();
          for (let s = 0; s < 10; s += 1) {
            const ang = (s * 2.1 + t * 22) % (Math.PI * 2);
            const rad = 6 + ((s * 17 + Math.floor(t * 60)) % 28);
            setFill(s % 2 === 0 ? sparkColorValue : accentColorValue, 0.85 * (1 - rad / 36));
            context.fillRect(hx + Math.cos(ang) * rad, hy + Math.sin(ang) * rad, 3, 3);
          }
        }
        context.globalAlpha = 1;
        lastAlpha = 1;
        return;
      }

      if (activeEffect === "beams") {
        const beamCol = p * (cols + 10) - 5;
        const beamRow = p * (rows + 6) - 3;
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const px = cell.x * cellSize;
          const py = cell.y * cellSize;
          const dx = cell.x - beamCol;
          const dy = cell.y - beamRow;
          const revealed = dx <= 0 || dy <= 0;
          if (!revealed) continue;
          const near = Math.max(
            Math.abs(dx) < 3.5 ? 1 - Math.abs(dx) / 3.5 : 0,
            Math.abs(dy) < 2.2 ? 1 - Math.abs(dy) / 2.2 : 0,
          );
          drawRestCell(cell, px, py, near);
        }
        setFill(sparkColorValue, 0.22);
        if (beamCol >= 0 && beamCol < cols) context.fillRect(beamCol * cellSize, 0, cellSize * 0.5, logicalHeight);
        if (beamRow >= 0 && beamRow < rows) context.fillRect(0, beamRow * cellSize, logicalWidth, cellSize * 0.4);
        context.globalAlpha = 1;
        lastAlpha = 1;
        return;
      }

      if (activeEffect === "rain") {
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const delay = ((cell.x * 13) % 29) / 29 * 0.36 + (1 - cell.y / rows) * 0.16;
          const local = Math.max(0, Math.min(1, (p - delay) / 0.48));
          if (local <= 0) continue;
          const ease = 1 - Math.pow(1 - local, 2.2);
          const startY = -rows * 0.7 - cell.hash * 8;
          const cy = startY + (cell.y - startY) * ease;
          const px = cell.x * cellSize;
          const py = cy * cellSize;
          if (local < 0.92) {
            setFill(local < 0.35 ? sparkColorValue : accentColorValue, Math.min(0.95, 0.4 + local * 0.6));
            context.fillRect(px, py, cellSize, cellSize);
          } else {
            drawRestCell(cell, cell.x * cellSize, cell.y * cellSize, (1 - local) * 10);
          }
        }
        context.globalAlpha = 1;
        lastAlpha = 1;
        return;
      }

      if (activeEffect === "decrypt") {
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const lockAt = 0.24 + cell.hash * 0.56 + (cell.x / cols) * 0.18;
          const px = cell.x * cellSize;
          const py = cell.y * cellSize;
          if (p < lockAt) {
            drawSubpixelLace(cell, px, py, 0.55, t * 2.4);
          } else {
            const settle = Math.max(0, 1 - (p - lockAt) / 0.16);
            drawRestCell(cell, px, py, settle);
          }
        }
        context.globalAlpha = 1;
        return;
      }

      if (activeEffect === "scattered") {
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const delay = cell.hash * 0.25;
          const local = Math.max(0, Math.min(1, (p - delay) / 0.75));
          const ease = 1 - Math.pow(1 - local, 3);
          const cx = cell.x + cell.scatterX * (1 - ease);
          const cy = cell.y + cell.scatterY * (1 - ease);
          drawRestCell(cell, cx * cellSize, cy * cellSize, (1 - ease) * 0.75);
        }
        context.globalAlpha = 1;
        return;
      }

      if (activeEffect === "middleout") {
        const mid = cols * 0.5;
        const reach = p * (mid + 8);
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const d = Math.abs(cell.x - mid);
          if (d > reach) continue;
          const edge = Math.max(0, 1 - (reach - d) / 6.5);
          drawRestCell(cell, cell.x * cellSize, cell.y * cellSize, edge);
        }
        context.globalAlpha = 1;
        return;
      }

      if (activeEffect === "waves") {
        const waveFront = p * (cols + 18) - 9;
        for (let index = 0; index < totalCells; index += 1) {
          const cell = cells[index];
          const offset = Math.sin(cell.y * 0.55 + p * 8) * 3.5;
          const d = waveFront - (cell.x + offset);
          if (d < 0) continue;
          const crest = d < 8 ? Math.sin((d / 8) * Math.PI) : 0;
          drawRestCell(cell, cell.x * cellSize, cell.y * cellSize, crest);
        }
        context.globalAlpha = 1;
        return;
      }

      // Default: crisp diagonal wipe
      const diagFront = p * (cols + rows + 10) - 5;
      for (let index = 0; index < totalCells; index += 1) {
        const cell = cells[index];
        const pos = cell.x + cell.y * 0.9;
        if (pos > diagFront) continue;
        const edge = Math.max(0, 1 - (diagFront - pos) / 5.5);
        drawRestCell(cell, cell.x * cellSize, cell.y * cellSize, edge);
      }
      context.globalAlpha = 1;
      return;
    }

    // Settled state: crisp 5-band OMARCHY wordmark + calm traveling dissolve & interactive mouse shimmer
    const sweepCol = -9 + (cols + 18) * (sweepCycle / 4.6);
    const sweepRow = 8.5 + Math.sin(sweepCycle * 1.4) * 3.6;

    for (let index = 0; index < totalCells; index += 1) {
      const cell = cells[index];
      const px = cell.x * cellSize;
      const py = cell.y * cellSize;
      const organicJitter = Math.sin(cell.x * 0.52 + t * 0.9) * 0.16
        + Math.cos(cell.y * 0.64 - t * 0.7) * 0.16
        + (cell.hash - 0.5) * 0.24;

      let dissolve = 0;
      if (sweepActive) {
        const d = Math.hypot((cell.x - sweepCol) / 7.2, (cell.y - sweepRow) / 7.4) + organicJitter;
        if (d < 1.08) dissolve = Math.max(dissolve, 1 - d / 1.08);
      }
      if (pointerActive && !reducedMotion) {
        const d = Math.hypot((cell.x - pointerCol) / 5.8, (cell.y - pointerRow) / 5.8) + organicJitter * 0.6;
        if (d < 1.15) dissolve = Math.max(dissolve, (1 - d / 1.15) * 1.15);
      }

      if (dissolve <= 0.18) {
        drawRestCell(cell, px, py, 0);
      } else {
        drawSubpixelLace(cell, px, py, dissolve, t);
      }
    }
    context.globalAlpha = 1;
    needsRedraw = sweepActive || pointerActive;
  };

  const onPointerMove = (event) => {
    if (event.pointerType !== "mouse" || reducedMotion) return;
    const bounds = canvas.getBoundingClientRect();
    if (!bounds.width || !bounds.height) return;
    pointerCol = ((event.clientX - bounds.left) / bounds.width) * cols;
    pointerRow = ((event.clientY - bounds.top) / bounds.height) * rows;
    pointerActive = true;
    needsRedraw = true;
  };
  const onPointerLeave = () => {
    pointerActive = false;
    needsRedraw = true;
  };
  const onClick = () => {
    if (reducedMotion) return;
    activeEffect = pickEffect();
    effectStartedAt = performance.now();
    needsRedraw = true;
  };

  frame.addEventListener("pointermove", onPointerMove);
  frame.addEventListener("pointerleave", onPointerLeave);
  frame.addEventListener("click", onClick);

  // The theme toggle flips the `dark` class on <html>.
  const themeObserver = new MutationObserver(() => {
    updateColors();
    if (reducedMotion) window.requestAnimationFrame((now) => draw(now));
  });
  themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] });

  updateColors();
  resize();
  let stopAnimation = () => {};
  if (reducedMotion) {
    draw(startedAt);
  } else {
    stopAnimation = runVisibleAnimation(frame, draw, 60);
  }

  return () => {
    frame.removeEventListener("pointermove", onPointerMove);
    frame.removeEventListener("pointerleave", onPointerLeave);
    frame.removeEventListener("click", onClick);
    themeObserver.disconnect();
    stopAnimation();
  };
}
