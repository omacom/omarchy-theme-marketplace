import { Controller } from "@hotwired/stimulus"

// Gives every <pre> inside the element a copy button: a clone of the `button` <template>, which
// is a `copy` controller button, pointed at that block's code.
export default class extends Controller {
  static targets = ["button"]

  connect() {
    this.buttons = [...this.element.querySelectorAll("pre")].map((pre) => {
      const button = this.buttonTarget.content.firstElementChild.cloneNode(true)
      button.dataset.copyTextValue = pre.querySelector("code")?.innerText.trim() ?? ""
      pre.append(button)
      return button
    })
  }

  // Turbo caches the page as it is left; without this a restored page would get a second set.
  disconnect() {
    this.buttons?.forEach((button) => button.remove())
  }
}
