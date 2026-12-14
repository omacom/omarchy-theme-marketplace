import { Controller } from "@hotwired/stimulus"

// Marks which sides of a sideways scroller still have content out of view, as
// data-overflow-start / data-overflow-end, which the `scroll-hint` utility turns into an edge fade.
// The scrollers hide their scrollbars, so the fade is the only sign that there is more.
export default class extends Controller {
  connect() {
    this.sync = () => {
      const { scrollLeft, scrollWidth, clientWidth } = this.element
      this.element.toggleAttribute("data-overflow-start", scrollLeft > 1)
      this.element.toggleAttribute("data-overflow-end", scrollLeft + clientWidth < scrollWidth - 1)
    }
    this.element.addEventListener("scroll", this.sync, { passive: true })
    this.observer = new ResizeObserver(this.sync)
    this.observer.observe(this.element)
    this.sync()
  }

  disconnect() {
    this.element.removeEventListener("scroll", this.sync)
    this.observer?.disconnect()
  }
}
