import { Controller } from "@hotwired/stimulus"

const BLOCK = 12 // px, the squares the areas fade in

// The readout of a line chart (stats/_growth): a crosshair on the day nearest the pointer, or
// picked with the arrow keys, with every series' value that day and what it gained. Dragging
// across the plot, or Shift with the arrow keys, measures the change between two days. At rest the
// dots mark the last day, as rendered. With several lines the legend's buttons show and hide each,
// and the chart moves to the scale of the tallest one showing.
export default class extends Controller {
  static targets = ["plot", "toggle", "axis", "grid", "line", "wash", "blocks", "row", "range", "crosshair", "startDot", "dot", "tooltip", "date", "value", "change"]
  static values = { dates: Array, series: Array, tops: Array }

  connect() {
    this.index = this.last
    this.start = null
    this.dragging = false
    this.shown = this.seriesValue.map(() => true)
    this.drawnTop = Math.max(...this.topsValue)
    this.apply()
    this.resizes = new ResizeObserver(() => this.drawBlocks())
    this.resizes.observe(this.plotTarget)
  }

  disconnect() {
    this.resizes.disconnect()
  }

  // Hiding the only line left would empty the chart; that brings them all back instead.
  toggle(event) {
    const i = this.toggleTargets.indexOf(event.currentTarget)
    this.shown[i] = !this.shown[i]
    if (!this.shown.some(Boolean)) this.shown.fill(true)
    this.apply(true)
  }

  apply(animate = false) {
    const tops = this.topsValue.map((top, i) => (this.shown[i] ? top : 0))
    this.top = Math.max(...tops)
    const scale = tops.indexOf(this.top)
    for (const target of [...this.axisTargets, ...this.gridTargets]) target.toggleAttribute("data-off", true)
    this.axisTargets[scale].removeAttribute("data-off")
    this.gridTargets[scale].removeAttribute("data-off")

    this.shown.forEach((on, i) => {
      this.toggleTargets[i]?.setAttribute("aria-pressed", on)
      this.lineTargets[i].toggleAttribute("data-off", !on)
      this.lineTargets[i].style.transform = `scaleY(${this.drawnTop / this.top})`
      this.dotTargets[i].hidden = this.rowTargets[i].hidden = !on
    })

    this.drawBlocks()

    const from = this.dotTargets.map((dot) => dot.style.top)
    this.placeDots(this.index)
    if (!animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    // With the lines' own transition.
    this.dotTargets.forEach((dot, i) => {
      dot.animate([{ top: from[i] }, { top: dot.style.top }], { duration: 300, easing: "cubic-bezier(0, 0, 0.2, 1)" })
    })
  }

  // Fills the area under each line with squares that get fainter downwards, each a little off its
  // neighbors so they read as squares rather than bands. They are drawn
  // in the lines' own stretched units, so they are square once the lines settle on their scale;
  // the area's outline cuts off the top ones.
  drawBlocks() {
    const { clientWidth: width, clientHeight: height } = this.plotTarget
    if (!width || !height) return
    const w = (BLOCK / width) * 100
    const h = ((BLOCK / height) * 100 * this.top) / this.drawnTop

    this.seriesValue.forEach((values, i) => {
      const squares = {} // path data by opacity
      for (let column = 0; column * w < 100; column++) {
        const x = column * w
        const highest = Math.max(this.valueAt(values, x), this.valueAt(values, Math.min(x + w, 100)))
        const rows = Math.ceil(((highest / this.top) * height) / BLOCK)
        for (let row = 0; row < rows; row++) {
          const fade = ((row + 1) / rows) * (0.82 + 0.36 * this.scatter(column, row))
          const opacity = (this.blocksTargets[i].dataset.opacity * fade).toFixed(2)
          // The top one is double height, for where the curve bulges over the straight line between days.
          const above = row === rows - 1 ? row + 2 : row + 1
          const [left, right, bottom, top] = [x, x + w, 100 - row * h, 100 - above * h].map((n) => n.toFixed(3))
          squares[opacity] = `${squares[opacity] ?? ""}M${left},${bottom}H${right}V${top}H${left}z`
        }
      }
      this.blocksTargets[i].innerHTML = Object.entries(squares).map(([opacity, d]) => `<path d="${d}" fill-opacity="${opacity}"/>`).join("")
      this.washTargets[i].setAttribute("visibility", "hidden")
    })
  }

  // 0 to 1, looking random but the same for a square every time.
  scatter(column, row) {
    const n = Math.sin(column * 127.1 + row * 311.7) * 43758.5453
    return n - Math.floor(n)
  }

  // A series' value `x` percent of the way across, between days too.
  valueAt(values, x) {
    const day = (x / 100) * this.last
    const before = Math.floor(day)
    return values[before] + ((values[before + 1] ?? values[before]) - values[before]) * (day - before)
  }

  get last() {
    return this.datesValue.length - 1
  }

  // The day nearest the pointer.
  at(event) {
    const box = this.plotTarget.getBoundingClientRect()
    return this.clamp(Math.round(((event.clientX - box.left) / box.width) * this.last))
  }

  clamp(index) {
    return Math.min(Math.max(index, 0), this.last)
  }

  // A measured period stays up, whatever the pointer does, until the next press, Escape or blur.
  point(event) {
    if (this.start === null || this.dragging) this.show(this.at(event))
  }

  // Dragging measures a period with a mouse or pen; a finger moves the readout, as before.
  press(event) {
    if (event.button !== 0) return
    const index = this.at(event)
    this.start = null
    if (event.pointerType !== "touch") {
      this.dragging = true
      this.start = index
      this.plotTarget.setPointerCapture(event.pointerId)
    }
    this.show(index)
  }

  release() {
    this.dragging = false
    if (this.start === this.index) this.start = null
  }

  // A tap ends with pointerleave; its readout stays until the plot loses focus.
  leave(event) {
    if (event.pointerType === "mouse" && this.start === null) this.hide()
  }

  focus() {
    if (this.tooltipTarget.hidden) this.show(this.last)
  }

  key(event) {
    const index = {
      ArrowLeft: this.index - 1,
      ArrowRight: this.index + 1,
      Home: 0,
      End: this.last,
    }[event.key]
    if (event.key === "Escape") return this.hide()
    if (index === undefined) return
    event.preventDefault()
    if (!event.shiftKey) this.start = null
    else this.start ??= this.index
    this.show(index)
  }

  // The readout for one day, or for the period from `start` to it, whichever way it was dragged.
  show(index) {
    this.index = this.clamp(index)
    const measuring = this.start !== null && this.start !== this.index
    const [from, to] = measuring ? [this.start, this.index].sort((a, b) => a - b) : [this.index - 1, this.index]

    this.dateTarget.textContent = measuring ? this.period(from, to) : this.datesValue[to]
    this.seriesValue.forEach((values, i) => {
      const gained = from >= 0 ? values[to] - values[from] : 0
      const signed = `${gained > 0 ? "+" : ""}${gained.toLocaleString("en-US")}`
      const percent = values[from] ? Math.round((gained / values[from]) * 100).toLocaleString("en-US") : null
      this.valueTargets[i].textContent = measuring ? signed : values[to].toLocaleString("en-US")
      this.changeTargets[i].textContent = measuring ? (percent && gained ? `+${percent}%` : "") : gained ? signed : ""
    })

    const left = (from / this.last) * 100
    const right = (to / this.last) * 100
    this.rangeTarget.style.left = `${left}%`
    this.rangeTarget.style.width = `${right - left}%`
    this.crosshairTarget.style.left = `${right}%`
    this.rangeTarget.hidden = !measuring
    this.crosshairTarget.hidden = measuring
    this.tooltipTarget.hidden = false
    this.placeDots(this.index)

    // Over the middle of a period; beside the crosshair for a day, on the side with room for it.
    // Never past the plot's edges.
    const width = this.plotTarget.clientWidth
    const own = this.tooltipTarget.offsetWidth
    const x = (right / 100) * width
    const beside = x + 12 + own <= width ? x + 12 : x - 12 - own
    const wanted = measuring ? ((left + right) / 200) * width - own / 2 : beside
    this.tooltipTarget.style.left = `${Math.max(0, Math.min(wanted, width - own))}px`
  }

  // "Nov 1 – Dec 10, 2026 · 39 days"
  period(from, to) {
    const [first, last] = [this.datesValue[from], this.datesValue[to]]
    const sameYear = first.slice(-4) === last.slice(-4)
    const days = to - from
    return `${sameYear ? first.slice(0, -6) : first} – ${last} · ${days} ${days === 1 ? "day" : "days"}`
  }

  hide() {
    this.rangeTarget.hidden = this.crosshairTarget.hidden = this.tooltipTarget.hidden = true
    this.start = null
    this.dragging = false
    this.index = this.last
    this.placeDots(this.last)
  }

  // On the day shown, and on the first day of a period being measured.
  placeDots(index) {
    const measuring = this.start !== null && this.start !== index
    this.dotTargets.forEach((dot, i) => {
      this.placeDot(dot, i, index)
      this.startDotTargets[i].hidden = !measuring || !this.shown[i]
      if (measuring) this.placeDot(this.startDotTargets[i], i, this.start)
    })
  }

  placeDot(dot, i, index) {
    dot.style.left = `${(index / this.last) * 100}%`
    dot.style.top = `${100 - (this.seriesValue[i][index] / this.top) * 100}%`
  }
}
