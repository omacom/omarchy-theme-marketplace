import { Controller } from "@hotwired/stimulus"

// Theme page, below lg: shows the bottom install bar only while the install box is out of view,
// so the command is always one tap away without being on screen twice.
export default class extends Controller {
  static targets = ["box", "bar"]

  connect() {
    this.observer = new IntersectionObserver(([entry]) => {
      this.barTarget.toggleAttribute("data-visible", !entry.isIntersecting)
      this.barTarget.inert = entry.isIntersecting
    })
    this.observer.observe(this.boxTarget)
  }

  disconnect() { this.observer?.disconnect() }
}
