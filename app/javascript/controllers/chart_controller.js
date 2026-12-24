import { Controller } from "@hotwired/stimulus"

// The readout of a line chart (stats/_growth): a crosshair on the day nearest the pointer, or
// picked with the arrow keys, with every series' value that day and what it gained. Dragging
// across the plot, or Shift with the arrow keys, measures the change between two days. At rest the
// dots mark the last day, as rendered. With several lines the legend's buttons show and hide each,
// and the chart moves to the scale of the tallest one showing.
export default class extends Controller {
  static targets = ["plot", "toggle", "axis", "grid", "line", "row", "range", "crosshair", "startDot", "dot", "tooltip", "date", "value", "change"]
  static values = { dates: Array, series: Array, tops: Array }

  connect() {
    this.index = this.last
    this.start = null
    this.dragging = false
    this.shown = this.seriesValue.map(() => true)
    this.drawnTop = Math.max(...this.topsValue)
    this.apply()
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

    const from = this.dotTargets.map((dot) => dot.style.top)
    this.placeDots(this.index)
    if (!animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    // With the lines' own transition.
    this.dotTargets.forEach((dot, i) => {
      dot.animate([{ top: from[i] }, { top: dot.style.top }], { duration: 300, easing: "cubic-bezier(0, 0, 0.2, 1)" })
    })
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
