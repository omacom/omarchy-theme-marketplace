import { Controller } from "@hotwired/stimulus"

// "On this page": marks the link of the section being read with aria-current. The current
// section is the last heading that has passed the top third of the window.
export default class extends Controller {
  static targets = ["link"]

  connect() {
    this.headings = this.linkTargets.map((link) => document.getElementById(decodeURIComponent(link.hash.slice(1)))).filter(Boolean)
    this.sync = () => {
      const line = window.innerHeight / 3
      let current = this.headings[0]
      for (const heading of this.headings) if (heading.getBoundingClientRect().top <= line) current = heading
      for (const link of this.linkTargets) {
        if (current && link.hash === `#${current.id}`) link.setAttribute("aria-current", "true")
        else link.removeAttribute("aria-current")
      }
    }
    window.addEventListener("scroll", this.sync, { passive: true })
    window.addEventListener("resize", this.sync, { passive: true })
    this.sync()
  }

  disconnect() {
    window.removeEventListener("scroll", this.sync)
    window.removeEventListener("resize", this.sync)
  }
}
