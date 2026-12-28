import { Controller } from "@hotwired/stimulus"

// Simple accessible tab switcher for the home page's Top artists leaderboard.
// Keeps all panels in the markup (non-active ones hidden) so switching is instant
// and updates the "All artists" link to match the active tab's sort.
export default class extends Controller {
  static targets = ["tab", "panel", "more", "extra"]

  connect() {
    const selected = this.tabTargets.findIndex((tab) => tab.getAttribute("aria-selected") === "true")
    this.show(selected >= 0 ? selected : 0)
  }

  pick(event) {
    this.show(this.tabTargets.indexOf(event.currentTarget))
  }

  key(event) {
    const step = { ArrowLeft: -1, ArrowRight: 1 }[event.key]
    if (!step) return
    event.preventDefault()
    const count = this.tabTargets.length
    this.show((this.index + step + count) % count)
    this.tabTargets[this.index].focus()
  }

  show(index) {
    this.index = index
    this.tabTargets.forEach((tab, i) => {
      const active = i === index
      tab.setAttribute("aria-selected", active)
      tab.tabIndex = active ? 0 : -1
      if (active && this.hasMoreTarget && tab.dataset.href) {
        this.moreTarget.href = tab.dataset.href
      }
    })
    this.panelTargets.forEach((panel, i) => {
      panel.hidden = i !== index
    })
    // One button per tab, only the active one's showing.
    this.extraTargets.forEach((extra, i) => (extra.hidden = i !== index))
  }
}
