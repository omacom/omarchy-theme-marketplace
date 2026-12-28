import { Controller } from "@hotwired/stimulus"

const BLOCK = 12 // px, the squares the areas fade in

// The readout of a line chart (stats/_growth): a crosshair on the day nearest the pointer, or
// picked with the arrow keys, with every series' value that day and what it gained. Dragging
// across the plot, or Shift with the arrow keys, measures the change between two days. At rest the
// dots mark the last day, as rendered. The timeframe buttons zoom in on the days up to the last one,
// and with several lines the legend's buttons show and hide each. Either way the chart moves to the
// scale of what is showing, worked out by ChartHelper#chart_frames.
export default class extends Controller {
  static targets = ["plot", "timeframe", "toggle", "axis", "grid", "days", "line", "wash", "blocks", "row", "range", "crosshair", "startDot", "dot", "tooltip", "date", "value", "change", "share"]
  static values = { dates: Array, series: Array, frames: Array }

  connect() {
    this.last = this.datesValue.length - 1
    this.index = this.last
    this.start = null
    this.dragging = false
    this.shown = this.seriesValue.map(() => true)
    this.zoom(this.framesValue.length - 1)
    this.drawnTop = this.scale.at(-1)
    this.apply()
    this.resizes = new ResizeObserver(() => this.drawBlocks())
    this.resizes.observe(this.plotTarget)
  }

  disconnect() {
    this.resizes.disconnect()
  }

  timeframe(event) {
    this.zoom(this.timeframeTargets.indexOf(event.currentTarget))
    this.hide()
    this.apply(true)
  }

  zoom(i) {
    this.frame = this.framesValue[i]
    this.timeframeTargets.forEach((button, j) => button.setAttribute("aria-pressed", i === j))
  }

  // Hiding the only line left would empty the chart; that brings them all back instead.
  toggle(event) {
    const i = this.toggleTargets.indexOf(event.currentTarget)
    this.shown[i] = !this.shown[i]
    if (!this.shown.some(Boolean)) this.shown.fill(true)
    this.apply(true)
  }

  apply(animate = false) {
    const scale = this.scale
    this.bottom = scale[0]
    this.top = scale.at(-1)
    this.place(this.axisTarget, scale, (label, tick) => {
      label.textContent = tick.toLocaleString("en-US")
      label.style.top = `${this.y(tick)}%`
    })
    this.place(this.gridTarget, scale, (line, tick) => (line.style.top = `${this.y(tick)}%`))
    this.place(this.daysTarget, this.frame.dates, (label, [date, left]) => {
      label.textContent = date
      label.style.left = `${left}%`
      label.style.translate = left === 0 ? "0" : left === 100 ? "-100%" : "-50%"
    })

    // The lines are drawn for every day, from zero to drawnTop.
    const across = this.last / (this.last - this.frame.from)
    const up = this.drawnTop / (this.top - this.bottom)
    const transform = `translate(${this.x(0)}px, ${this.y(0) - 100 * up}px) scale(${across}, ${up})`

    this.shown.forEach((on, i) => {
      this.toggleTargets[i]?.setAttribute("aria-pressed", on)
      this.lineTargets[i].toggleAttribute("data-off", !on)
      this.lineTargets[i].style.transform = transform
      this.dotTargets[i].hidden = this.rowTargets[i].hidden = !on
    })

    this.drawBlocks()
    this.updateShare()

    const from = this.dotTargets.map((dot) => dot.style.top)
    this.placeDots(this.index)
    if (!animate || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    for (const target of [this.axisTarget, this.gridTarget, this.daysTarget]) target.animate({ opacity: [0, 1] }, 300)
    // With the lines' own transition.
    this.dotTargets.forEach((dot, i) => {
      dot.animate([{ top: from[i] }, { top: dot.style.top }], { duration: 300, easing: "cubic-bezier(0, 0, 0.2, 1)" })
    })
  }

  // Points the share button at a picture of the chart as it stands (OgImagesController#stats).
  updateShare() {
    if (!this.hasShareTarget) return
    const [image] = JSON.parse(this.shareTarget.dataset.shareImagesParam)
    const url = new URL(image.url, location.href)
    const timeframe = this.timeframeTargets.find((button) => button.getAttribute("aria-pressed") === "true").textContent
    url.searchParams.set("timeframe", timeframe)
    url.searchParams.set("lines", this.shown.map(Number).join(""))
    this.shareTarget.dataset.shareImagesParam = JSON.stringify([{ ...image, url: url.pathname + url.search }])
  }

  // One copy of the container's first child per item, each set up by `fill`.
  place(container, items, fill) {
    const model = container.firstElementChild
    container.replaceChildren(...items.map((item) => {
      const element = model.cloneNode()
      fill(element, item)
      return element
    }))
  }

  // Fills the area under each line with squares that get fainter downwards, each a little off its
  // neighbors so they read as squares rather than bands. They are drawn in the lines' own stretched
  // units, so they are square once the lines settle on their scale; the area's outline cuts off the
  // top ones.
  drawBlocks() {
    const { clientWidth: width, clientHeight: height } = this.plotTarget
    if (!width || !height) return
    const { from } = this.frame
    const days = ((this.last - from) * BLOCK) / width // per column
    const amount = ((this.top - this.bottom) * BLOCK) / height // per row
    const x = (day) => ((day / this.last) * 100).toFixed(5)
    const y = (value) => (100 - (value / this.drawnTop) * 100).toFixed(5)

    this.seriesValue.forEach((values, i) => {
      const squares = {} // path data by opacity
      for (let column = 0; from + column * days < this.last; column++) {
        const left = from + column * days
        const right = Math.min(left + days, this.last)
        const highest = Math.max(this.valueAt(values, left), this.valueAt(values, right))
        // A hidden line can be far above the scale.
        const rows = Math.ceil((Math.min(highest, this.top) - this.bottom) / amount)
        for (let row = 0; row < rows; row++) {
          const fade = ((row + 1) / rows) * (0.82 + 0.36 * this.scatter(column, row))
          const opacity = (this.blocksTargets[i].dataset.opacity * fade).toFixed(2)
          const low = this.bottom + row * amount
          squares[opacity] = `${squares[opacity] ?? ""}M${x(left)},${y(low)}H${x(right)}V${y(low + amount)}H${x(left)}z`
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

  // A series' value on a day, between days too, along the curve ChartHelper#chart_path draws.
  valueAt(values, day) {
    const i = Math.min(Math.floor(day), this.last - 1)
    const t = day - i
    const rise = (n) => values[n + 1] - values[n]
    const slope = (n) => {
      if (n === 0) return rise(0)
      if (n === this.last) return rise(n - 1)
      const [a, b] = [rise(n - 1), rise(n)]
      return a * b <= 0 ? 0 : (2 * a * b) / (a + b)
    }
    const eased = t * t * (3 - 2 * t)
    return values[i] + rise(i) * eased + slope(i) * t * (1 - t) ** 2 - slope(i + 1) * t * t * (1 - t)
  }

  // Percent from the left of the plot for a day, and from its top for a value.
  x(day) {
    return ((day - this.frame.from) / (this.last - this.frame.from)) * 100
  }

  y(value) {
    return 100 - ((value - this.bottom) / (this.top - this.bottom)) * 100
  }

  // The ticks for the timeframe and the lines showing.
  get scale() {
    return this.frame.scales[this.shown.map(Number).join("")]
  }

  // The day nearest the pointer.
  at(event) {
    const box = this.plotTarget.getBoundingClientRect()
    return this.clamp(this.frame.from + Math.round(((event.clientX - box.left) / box.width) * (this.last - this.frame.from)))
  }

  clamp(index) {
    return Math.min(Math.max(index, this.frame.from), this.last)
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
      Home: this.frame.from,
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

    const left = this.x(from)
    const right = this.x(to)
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
    dot.style.left = `${this.x(index)}%`
    dot.style.top = `${this.y(this.seriesValue[i][index])}%`
  }
}
