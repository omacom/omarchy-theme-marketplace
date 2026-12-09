import { Controller } from "@hotwired/stimulus"

// Pixel-grid hero background, ported from the Omarchy plugin marketplace
// (omacom/omarchy-plugin-marketplace, site/assets/js/app.js `setupHeroGrid`, MIT, © 2026 HANCORE).
// Accent squares cluster towards the hero's sides and bottom corners, leaving the centre clear
// for the wordmark and search; some twinkle, random ones spark, and the pointer lights up those
// near it. Colours come from --primary (squares) and --foreground (sparks), so it follows the
// light/dark toggle. Still under prefers-reduced-motion; paused while off screen or hidden.
const PITCH = 18
const SQUARE = 10
const FPS = 30

const hash2 = (x, y) => {
  const n = Math.sin(x * 127.1 + y * 311.7) * 43758.5453123
  return n - Math.floor(n)
}

export default class extends Controller {
  static targets = ["canvas"]

  connect() {
    this.ctx = this.canvasTarget.getContext("2d")
    if (!this.ctx) return

    this.reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.width = 0
    this.height = 0
    this.cells = []
    this.pointer = { x: -9999, y: -9999, active: false }
    this.lastSparkAt = 0
    this.startedAt = performance.now()
    this.frame = 0
    this.nextDrawAt = 0
    this.visible = false

    this.onPointerMove = (event) => {
      if (event.pointerType !== "mouse" || this.reducedMotion) return
      const bounds = this.element.getBoundingClientRect()
      this.pointer = { x: event.clientX - bounds.left, y: event.clientY - bounds.top, active: true }
    }
    this.onPointerLeave = () => { this.pointer.active = false }
    this.onVisibility = () => this.syncAnimation()
    this.element.addEventListener("pointermove", this.onPointerMove)
    this.element.addEventListener("pointerleave", this.onPointerLeave)
    document.addEventListener("visibilitychange", this.onVisibility)

    // The theme toggle flips the `dark` class on <html>.
    this.themeObserver = new MutationObserver(() => {
      this.updateColors()
      if (this.reducedMotion) this.draw(performance.now())
    })
    this.themeObserver.observe(document.documentElement, { attributes: true, attributeFilter: ["class"] })

    this.resizeObserver = new ResizeObserver(() => {
      const bounds = this.element.getBoundingClientRect()
      if (Math.ceil(bounds.width) === this.width && Math.ceil(bounds.height) === this.height) return
      clearTimeout(this.resizeTimer)
      this.resizeTimer = setTimeout(() => {
        this.rebuild()
        this.draw(performance.now())
      }, 80)
    })
    this.resizeObserver.observe(this.element)

    this.updateColors()
    this.rebuild()
    this.draw(this.startedAt)

    if (!this.reducedMotion) {
      this.intersectionObserver = new IntersectionObserver(([entry]) => {
        this.visible = entry.isIntersecting
        this.syncAnimation()
      })
      this.intersectionObserver.observe(this.element)
    }
  }

  disconnect() {
    this.element.removeEventListener("pointermove", this.onPointerMove)
    this.element.removeEventListener("pointerleave", this.onPointerLeave)
    document.removeEventListener("visibilitychange", this.onVisibility)
    this.themeObserver?.disconnect()
    this.resizeObserver?.disconnect()
    this.intersectionObserver?.disconnect()
    clearTimeout(this.resizeTimer)
    if (this.frame) cancelAnimationFrame(this.frame)
    this.frame = 0
  }

  get animating() {
    return this.visible && document.visibilityState === "visible"
  }

  syncAnimation() {
    if (this.animating && !this.frame) this.frame = requestAnimationFrame(this.tick)
    if (!this.animating && this.frame) {
      cancelAnimationFrame(this.frame)
      this.frame = 0
    }
  }

  tick = (now) => {
    this.frame = 0
    if (!this.animating) return
    if (!this.nextDrawAt || now >= this.nextDrawAt) {
      this.nextDrawAt = now + 1000 / FPS - 1
      this.draw(now)
    }
    this.frame = requestAnimationFrame(this.tick)
  }

  updateColors() {
    const styles = getComputedStyle(this.element)
    this.isLight = !document.documentElement.classList.contains("dark")
    this.accentColor = styles.getPropertyValue("--primary").trim() || "#587539"
    this.sparkColor = styles.getPropertyValue("--foreground").trim() || "#fafafa"
  }

  rebuild() {
    const bounds = this.element.getBoundingClientRect()
    if (bounds.width < 10 || bounds.height < 10) return
    const density = Math.min(window.devicePixelRatio || 1, 2)
    this.width = Math.ceil(bounds.width)
    this.height = Math.ceil(bounds.height)
    this.canvasTarget.width = Math.round(this.width * density)
    this.canvasTarget.height = Math.round(this.height * density)
    this.ctx.setTransform(density, 0, 0, density, 0, 0)

    const cols = Math.ceil(this.width / PITCH)
    const rows = Math.ceil(this.height / PITCH)
    const cells = []
    for (let row = 0; row < rows; row += 1) {
      const ny = (row + 0.5) / Math.max(1, rows)
      for (let col = 0; col < cols; col += 1) {
        const nx = (col + 0.5) / Math.max(1, cols)
        // Keep an open stage in the centre for the wordmark, copy and search.
        const cx = (nx - 0.5) / 0.36
        const cy = (ny - 0.48) / 0.44
        if (Math.hypot(cx, cy) < 0.96) continue

        const edgeX = Math.abs(nx - 0.5) * 2
        const bottomWeight = Math.pow(ny, 1.8) * 0.78
        const topWeight = Math.pow(1 - ny, 2.0) * 0.46
        const cornerScore = edgeX * 0.42 + bottomWeight * edgeX + topWeight * edgeX

        const noise = hash2(col, row)
        const cluster = hash2(Math.floor(col / 3), Math.floor(row / 3)) * 0.45 + noise * 0.55
        const threshold = 1.12 - cornerScore * 0.68
        if (cluster < threshold) continue

        cells.push({
          x: col * PITCH + 2,
          y: row * PITCH + 2,
          baseAlpha: Math.min(0.36, 0.06 + (cluster - threshold) * 0.56 + bottomWeight * edgeX * 0.16),
          glow: 0,
          spark: 0,
          twinkle: noise > 0.45,
          phase: noise * Math.PI * 2,
          speed: 0.65 + hash2(col + 19, row + 7) * 0.85
        })
      }
    }
    this.cells = cells
  }

  draw(now) {
    const { ctx, cells, reducedMotion, pointer } = this
    ctx.clearRect(0, 0, this.width, this.height)
    const t = (now - this.startedAt) * 0.001
    const themeScale = this.isLight ? 0.62 : 1

    // A steady trickle of sparks across the side fields.
    if (!reducedMotion && cells.length && now - this.lastSparkAt >= 220) {
      const burst = 1 + Math.floor(Math.random() * 2)
      for (let b = 0; b < burst; b += 1) {
        const pick = cells[Math.floor(Math.random() * cells.length)]
        if (pick) pick.spark = 0.78 + Math.random() * 0.22
      }
      this.lastSparkAt = now
    }

    for (const cell of cells) {
      let alpha = cell.baseAlpha
      if (cell.twinkle && !reducedMotion) {
        const wave = 0.5 + 0.5 * Math.sin(t * cell.speed + cell.phase)
        alpha *= 0.45 + wave * 1.25
      }
      if (!reducedMotion) {
        if (pointer.active) {
          const d = Math.hypot(cell.x + SQUARE * 0.5 - pointer.x, cell.y + SQUARE * 0.5 - pointer.y)
          if (d < 135) {
            const hit = Math.pow(1 - d / 135, 1.35) * 0.65
            if (hit > cell.glow) cell.glow = hit
          }
        }
        cell.glow *= 0.92
        if (cell.glow < 0.004) cell.glow = 0
        cell.spark *= 0.92
        if (cell.spark < 0.008) cell.spark = 0
        alpha += cell.glow + cell.spark * 0.85
      }
      const hot = !reducedMotion && (cell.spark > 0.58 || cell.glow > 0.48)
      ctx.fillStyle = hot ? this.sparkColor : this.accentColor
      ctx.globalAlpha = Math.min(0.95, alpha * themeScale)
      ctx.fillRect(cell.x, cell.y, SQUARE, SQUARE)
    }
    ctx.globalAlpha = 1
  }
}
