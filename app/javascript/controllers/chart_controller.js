import { Controller } from "@hotwired/stimulus"

// The readout of a line chart (stats/_growth): a crosshair on the day nearest the pointer, or
// picked with the arrow keys, with every series' value that day and what it gained. At rest the
// dots mark the last day, as rendered. With several lines the legend's buttons show and hide each,
// and the chart moves to the scale of the tallest one showing.
export default class extends Controller {
  static targets = ["plot", "toggle", "axis", "grid", "line", "row", "crosshair", "dot", "tooltip", "date", "value", "change"]
  static values = { dates: Array, series: Array, tops: Array }

  connect() {
    this.index = this.last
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

  point(event) {
    const box = this.plotTarget.getBoundingClientRect()
    this.show(Math.round(((event.clientX - box.left) / box.width) * this.last))
  }

  // A tap ends with pointerleave; its readout stays until the plot loses focus.
  leave(event) {
    if (event.pointerType === "mouse") this.hide()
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
    this.show(index)
  }

  show(index) {
    this.index = Math.min(Math.max(index, 0), this.last)
    const left = (this.index / this.last) * 100
    this.crosshairTarget.style.left = `${left}%`
    this.dateTarget.textContent = this.datesValue[this.index]
    this.seriesValue.forEach((values, i) => {
      const gained = this.index > 0 ? values[this.index] - values[this.index - 1] : 0
      this.valueTargets[i].textContent = values[this.index].toLocaleString("en-US")
      this.changeTargets[i].textContent = gained > 0 ? `+${gained.toLocaleString("en-US")}` : ""
    })
    this.placeDots(this.index)
    this.crosshairTarget.hidden = this.tooltipTarget.hidden = false

    // Beside the crosshair, on the side with room for it, and never past the plot's edges.
    const width = this.plotTarget.clientWidth
    const x = (left / 100) * width
    const own = this.tooltipTarget.offsetWidth
    const side = x + 12 + own <= width ? x + 12 : x - 12 - own
    this.tooltipTarget.style.left = `${Math.max(0, Math.min(side, width - own))}px`
  }

  hide() {
    this.crosshairTarget.hidden = this.tooltipTarget.hidden = true
    this.index = this.last
    this.placeDots(this.last)
  }

  placeDots(index) {
    this.dotTargets.forEach((dot, i) => {
      dot.style.left = `${(index / this.last) * 100}%`
      dot.style.top = `${100 - (this.seriesValue[i][index] / this.top) * 100}%`
    })
  }
}
