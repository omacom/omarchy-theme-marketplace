import { Controller } from "@hotwired/stimulus"

// Narrows a list that is already on the page as the person types: an item stays when its
// data-text contains what was typed. Announces how many are left and shows `empty` for none.
export default class extends Controller {
  static targets = ["input", "item", "status", "empty"]

  filter() {
    const wanted = this.inputTarget.value.trim().toLowerCase()
    let shown = 0
    for (const item of this.itemTargets) {
      const match = !wanted || item.dataset.text.includes(wanted)
      item.hidden = !match
      if (match) shown++
    }
    if (this.hasEmptyTarget) this.emptyTarget.hidden = shown > 0
    if (this.hasStatusTarget) this.statusTarget.textContent = wanted ? `${shown} of ${this.itemTargets.length} shown` : ""
  }
}
