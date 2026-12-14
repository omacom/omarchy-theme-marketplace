import { Controller } from "@hotwired/stimulus"

// Sets --fit-scale on the element to how much a child laid out at `width` pixels must shrink to
// fit it (never above 1). The theme page's desktop mock uses it below md.
export default class extends Controller {
  static values = { width: Number }

  connect() {
    this.observer = new ResizeObserver(() => {
      this.element.style.setProperty("--fit-scale", Math.min(1, this.element.clientWidth / this.widthValue))
    })
    this.observer.observe(this.element)
  }

  disconnect() { this.observer?.disconnect() }
}
