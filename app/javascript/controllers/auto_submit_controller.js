import { Controller } from "@hotwired/stimulus"

// Submits the surrounding form on change without relying on inline onchange handlers (CSP-safe).
export default class extends Controller {
  submit() {
    this.element.form?.requestSubmit()
  }
}
