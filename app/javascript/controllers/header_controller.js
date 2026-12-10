import { Controller } from "@hotwired/stimulus"

// Home page only, as on the Omarchy plugin marketplace:
// - `data-transparent` keeps the header see-through until the page scrolls past 12px;
// - `data-over-hero` keeps the header buttons quiet (the `nav` button variants) until the hero
//   has scrolled up behind the header.
export default class extends Controller {
  connect() {
    this.hero = document.getElementById("home")
    this.sync = () => {
      this.element.toggleAttribute("data-transparent", window.scrollY <= 12)
      const heroBottom = this.hero?.getBoundingClientRect().bottom ?? 0
      this.element.toggleAttribute("data-over-hero", heroBottom > this.element.offsetHeight)
    }
    this.sync()
    window.addEventListener("scroll", this.sync, { passive: true })
    window.addEventListener("resize", this.sync, { passive: true })
  }

  disconnect() {
    window.removeEventListener("scroll", this.sync)
    window.removeEventListener("resize", this.sync)
  }
}
