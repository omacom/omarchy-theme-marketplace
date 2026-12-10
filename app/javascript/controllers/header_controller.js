import { Controller } from "@hotwired/stimulus"

// Home page only: keeps the header see-through over the hero until the page scrolls past 12px,
// as on the Omarchy plugin marketplace. The `data-transparent` attribute drives the styles.
export default class extends Controller {
  connect() {
    this.sync = () => this.element.toggleAttribute("data-transparent", window.scrollY <= 12)
    this.sync()
    window.addEventListener("scroll", this.sync, { passive: true })
  }

  disconnect() {
    window.removeEventListener("scroll", this.sync)
  }
}
