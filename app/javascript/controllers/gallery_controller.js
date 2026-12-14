import { Controller } from "@hotwired/stimulus"

// Runs after each swap of the gallery frame (filters, search, sort, pagination):
// - announces the new result count to screen readers, from `#gallery-state` inside the frame;
// - after a pagination link, brings the gallery back into view. Pagination links promote the
//   frame navigation to a Turbo visit (so the URL updates), and Turbo scrolls visits to the top of
//   the page. Filters and search are left alone: they are already near the gallery's top.
export default class extends Controller {
  static targets = ["status"]

  paginate() {
    this.pending = true
  }

  loaded() {
    const summary = document.getElementById("gallery-state")?.dataset.summary
    if (this.hasStatusTarget && summary) this.statusTarget.textContent = summary

    if (!this.pending) return
    this.pending = false
    requestAnimationFrame(() => this.element.scrollIntoView({ block: "start" }))
  }
}
