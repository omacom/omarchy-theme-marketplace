import { Controller } from "@hotwired/stimulus"
import { read } from "controllers/theme_list_controller"

// Theme page: previous / next within the list the theme was opened from (see
// theme_list_controller.js), also on the left and right arrow keys, and "Themes" in the
// breadcrumb pointing back at that gallery view. Nothing shows for a theme opened directly.
export default class extends Controller {
  static targets = ["nav", "prev", "next", "back"]
  static values = { slug: String }

  connect() {
    const list = read()
    if (!list) return
    if (list.galleryUrl && this.hasBackTarget) this.backTarget.href = list.galleryUrl

    const index = (list.items || []).findIndex((item) => item.slug === this.slugValue)
    if (index < 0) return
    const shown = [this.fill(this.prevTarget, list.items[index - 1], "Previous"), this.fill(this.nextTarget, list.items[index + 1], "Next")]
    this.navTarget.hidden = !shown.some(Boolean)
  }

  fill(link, item, label) {
    link.hidden = !item
    if (!item) return false
    link.href = `/themes/${encodeURIComponent(item.slug)}`
    link.setAttribute("aria-label", `${label} theme: ${item.name}`)
    link.querySelector("[data-name]").textContent = item.name
    return true
  }

  key(event) {
    if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]") || document.querySelector("dialog[open]")) return
    const link = { ArrowLeft: this.prevTarget, ArrowRight: this.nextTarget }[event.key]
    if (link && !link.hidden) link.click()
  }
}
