import { Controller } from "@hotwired/stimulus"

// Opens a <dialog> holding the full-size image instead of following the link to the image file.
// Escape closes it natively; so does a click anywhere, the image included.
export default class extends Controller {
  static targets = ["dialog"]

  open(event) {
    if (event.metaKey || event.ctrlKey || event.shiftKey || !this.dialogTarget.showModal) return
    event.preventDefault()
    this.dialogTarget.showModal()
  }

  close() { this.dialogTarget.close() }

  // Turbo caches the page as it is when it is left; never with the dialog open.
  disconnect() { if (this.dialogTarget.open) this.dialogTarget.close() }
}
