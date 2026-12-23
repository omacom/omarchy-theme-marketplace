import { Controller } from "@hotwired/stimulus"

// The gallery's search box. Submits its form (a GET that targets the gallery Turbo Frame) as the
// person types. Before submitting, copies the gallery's current mode/hue/sort/color from
// #gallery-state into the hidden fields so a search never resets what was picked.
// Clicking the box goes to the gallery, where a link to /#themes lands. "/" anywhere on the page
// does the same and puts the cursor in the box.
export default class extends Controller {
  static targets = ["state", "input"]
  static values = { delay: { type: Number, default: 200 } }

  syncState() {
    const state = document.getElementById("gallery-state")
    if (!state) return
    for (const field of this.stateTargets) {
      field.value = state.dataset[field.name] || ""
      field.disabled = !field.value
    }
  }

  submit() {
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      this.syncState()
      // Replace history on debounced typing so Back doesn't replay partial keystrokes.
      const prev = this.element.dataset.turboAction
      this.element.dataset.turboAction = "replace"
      this.element.requestSubmit()
      this.element.dataset.turboAction = prev || "advance"
    }, this.delayValue)
  }

  submitNow() {
    clearTimeout(this.timer)
    this.syncState()
  }

  keydown(event) {
    if (event.key !== "Escape") return
    if (this.inputTarget.value) {
      event.preventDefault()
      this.inputTarget.value = ""
      this.submit()
    } else {
      this.inputTarget.blur()
    }
  }

  reveal() {
    document.getElementById("themes")?.scrollIntoView({ block: "start" })
  }

  shortcut(event) {
    if (event.key !== "/" || event.metaKey || event.ctrlKey || event.altKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]")) return
    event.preventDefault()
    this.reveal()
    this.inputTarget.focus({ preventScroll: true })
    this.inputTarget.select()
  }

  disconnect() { clearTimeout(this.timer) }
}
