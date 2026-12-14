import { Controller } from "@hotwired/stimulus"

// A sideways, scroll-snapping row (`track`) with previous / next buttons. The buttons move it by
// one view; the one with nowhere to go is disabled. The buttons stay hidden when everything
// already fits, and without JavaScript, where the row still scrolls and snaps on its own.
export default class extends Controller {
  static targets = ["track", "controls", "prev", "next"]

  connect() {
    this.sync = this.sync.bind(this)
    this.observer = new ResizeObserver(this.sync)
    this.observer.observe(this.trackTarget)
    this.sync()
  }

  disconnect() { this.observer?.disconnect() }

  prev() { this.move(-1) }
  next() { this.move(1) }

  move(direction) {
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    this.trackTarget.scrollBy({ left: direction * this.trackTarget.clientWidth, behavior: reduced ? "auto" : "smooth" })
  }

  sync() {
    const { scrollLeft, scrollWidth, clientWidth } = this.trackTarget
    this.controlsTarget.hidden = scrollWidth <= clientWidth + 1
    this.prevTarget.disabled = scrollLeft <= 1
    this.nextTarget.disabled = scrollLeft + clientWidth >= scrollWidth - 1
  }
}
