import { Controller } from "@hotwired/stimulus"

// Narrows a list that is already on the page as the person types: an item stays when its
// data-text contains what was typed. Announces how many are left and shows `empty` for none.
export default class extends Controller {
  static targets = ["input", "item", "status", "empty"]

  connect() {
    try {
      const saved = sessionStorage.getItem(this.storageKey)
      if (saved && !this.inputTarget.value) {
        this.inputTarget.value = saved
        this.filter()
      }
    } catch {}
  }

  get storageKey() {
    return `list-filter:${window.location.pathname}`
  }

  filter() {
    const wanted = this.inputTarget.value.trim().toLowerCase()
    try {
      if (wanted) sessionStorage.setItem(this.storageKey, this.inputTarget.value)
      else sessionStorage.removeItem(this.storageKey)
    } catch {}
    let shown = 0
    for (const item of this.itemTargets) {
      const match = !wanted || item.dataset.text.includes(wanted)
      item.hidden = !match
      if (match) shown++
    }
    if (this.hasEmptyTarget) this.emptyTarget.hidden = shown > 0
    if (this.hasStatusTarget) this.statusTarget.textContent = wanted ? `${shown} of ${this.itemTargets.length} shown` : ""
  }

  shortcut(event) {
    if (event.key !== "/" || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]")) return
    event.preventDefault()
    this.inputTarget.focus()
    this.inputTarget.select()
  }
}
