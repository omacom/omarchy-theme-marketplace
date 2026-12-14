import { Controller } from "@hotwired/stimulus"

// The gallery's search box. Submits its form (a GET that targets the gallery Turbo Frame) as the
// person types. Before submitting, copies the gallery's current mode/hue/sort/color from
// #gallery-state into the hidden fields so a search never resets what was picked.
// "/" anywhere on the page puts the cursor in the box.
export default class extends Controller {
  static targets = ["state", "input"]
  static values = { delay: { type: Number, default: 200 } }

  submit() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      const state = document.getElementById("gallery-state")
      if (state) {
        for (const field of this.stateTargets) {
          field.value = state.dataset[field.name] || ""
          field.disabled = !field.value
        }
      }
      this.element.requestSubmit()
    }, this.delayValue)
  }

  shortcut(event) {
    if (event.key !== "/" || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]")) return
    event.preventDefault()
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  disconnect() { clearTimeout(this.timer) }
}
