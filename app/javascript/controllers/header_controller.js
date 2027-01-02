import { Controller } from "@hotwired/stimulus"

// Home page only, as on the Omarchy plugin marketplace:
// - `data-transparent` keeps the header see-through until the page scrolls past 12px;
// - `data-over-hero` keeps the header's icon buttons borderless (the `nav_icon` variant) until the
//   hero has scrolled up behind the header.
export default class extends Controller {
  connect() {
    this.hero = document.getElementById("home")
    this.syncScroll = () => {
      this.element.toggleAttribute("data-transparent", window.scrollY <= 12)
    }
    this.syncScroll()
    window.addEventListener("scroll", this.syncScroll, { passive: true })

    if (this.hero && "IntersectionObserver" in window) {
      this.observer = new IntersectionObserver(
        ([entry]) => {
          this.element.toggleAttribute("data-over-hero", entry.isIntersecting)
        },
        { rootMargin: "-56px 0px 0px 0px", threshold: 0 }
      )
      this.observer.observe(this.hero)
    }
  }

  disconnect() {
    window.removeEventListener("scroll", this.syncScroll)
    this.observer?.disconnect()
  }
}
