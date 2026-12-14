import { Controller } from "@hotwired/stimulus"

// On any list of theme cards. When a card is opened, remembers the list (in sessionStorage, for
// this tab only) so the theme page can offer its previous and next theme and a way back to the
// same gallery view, and names the card's image for the view transition into the theme page.
export const STORAGE_KEY = "theme-list"

export default class extends Controller {
  remember(event) {
    const card = event.target.closest("a[href]")?.closest("[data-theme-slug]")
    if (!card || !this.element.contains(card)) return

    const items = [...this.element.querySelectorAll("[data-theme-slug]")].map((el) => ({ slug: el.dataset.themeSlug, name: el.dataset.themeName }))
    // Only a gallery view is somewhere to go "back" to; other lists keep the last gallery view.
    const galleryUrl = location.pathname === "/" ? `${location.pathname}${location.search}#themes` : read()?.galleryUrl
    try { sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ items, galleryUrl })) } catch {}

    // One element at a time may carry the name, or the browser aborts the transition. That
    // includes a theme page's own screenshot when the card clicked is on a theme page.
    document.querySelectorAll('[style*="view-transition-name"]').forEach((el) => { el.style.viewTransitionName = "none" })
    const image = card.querySelector("img")
    if (image) image.style.viewTransitionName = "theme-preview"
  }
}

export function read() {
  try { return JSON.parse(sessionStorage.getItem(STORAGE_KEY)) } catch { return null }
}
