import { Controller } from "@hotwired/stimulus"

// Closes the mobile navigation popover when a link inside it is tapped (including same-page anchors).
export default class extends Controller {
  close() {
    this.element.hidePopover?.()
  }
}
