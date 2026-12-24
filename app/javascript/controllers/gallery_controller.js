import { Controller } from "@hotwired/stimulus"

// The home gallery: a filter bar outside the Turbo Frame, results inside it.
// After each frame swap (filter, search, sort) `loaded`:
// - moves the fresh chips, count and sort the response carries in a <template> into the bar,
//   putting keyboard focus and the color row's scroll position back where they were;
// - announces the new result count to screen readers;
// - scrolls back to the top of the gallery when the person was further down it, so new results
//   are read from the start (the bar is sticky, so filters get used from deep in the grid).
// `more` is "Load more": it fetches the next page's cards, appends them and keeps the address
// in step, without moving the page. On phones the themes come up `step` at a time: cards past that
// are in the page but folded away (max-sm:hidden), and "Load more" brings those up before it
// fetches. Which are folded is read from the cards, so a page restored by Back keeps its place.
export default class extends Controller {
  static targets = ["status", "facets", "facetsUpdate", "grid", "footer", "shown", "summary", "phoneSummary", "phoneCount", "more"]
  static values = { step: Number }

  // Before a frame request leaves: was the top of the gallery already scrolled past?
  remember() {
    this.wasPast = this.element.getBoundingClientRect().top < 0
  }

  loaded() {
    const state = document.getElementById("gallery-state")?.dataset
    this.refreshFacets()

    // The search box is outside the frame; follow the results unless someone is typing in it.
    const search = document.getElementById("gallery-search")
    if (search && state && document.activeElement !== search) search.value = state.q || ""

    if (state?.summary) this.announce(state.summary)

    if (this.wasPast) requestAnimationFrame(() => this.element.scrollIntoView({ block: "start" }))
    this.wasPast = false
  }

  refreshFacets() {
    if (!this.hasFacetsTarget || !this.hasFacetsUpdateTarget) return
    const facets = this.facetsTarget
    const focusedKey = facets.contains(document.activeElement) ? document.activeElement.closest("[data-key]")?.dataset.key : null
    const scrollLeft = facets.querySelector("[data-gallery-scroller]")?.scrollLeft || 0

    facets.replaceChildren(this.facetsUpdateTarget.content.cloneNode(true))

    const scroller = facets.querySelector("[data-gallery-scroller]")
    if (scroller) scroller.scrollLeft = scrollLeft
    if (focusedKey) facets.querySelector(`[data-key="${focusedKey}"]`)?.focus({ preventScroll: true })
  }

  async more(event) {
    event.preventDefault()
    const link = event.currentTarget
    const phone = window.matchMedia("(width < 40rem)").matches
    const onPhone = this.cards.filter((card) => !card.classList.contains("max-sm:hidden")).length
    if (phone && onPhone < this.cards.length) {
      this.fold(onPhone + this.stepValue)
      return this.arrive(this.cards[onPhone])
    }

    if (link.getAttribute("aria-busy") === "true") return
    const originalLabel = link.textContent
    link.setAttribute("aria-busy", "true")
    link.textContent = "Loading…"

    try {
      const response = await fetch(link.href, { headers: { "X-Gallery-Append": "1", Accept: "text/html" } })
      if (!response.ok) throw new Error(`HTTP ${response.status}`)
      const fragment = document.createElement("template")
      fragment.innerHTML = await response.text()
      const cards = fragment.content.querySelector("[data-cards]")
      const footer = fragment.content.querySelector("[data-footer]")
      if (!cards || !footer) throw new Error("unexpected response")

      const firstNew = cards.firstElementChild
      this.gridTarget.append(...cards.children)
      this.footerTarget.replaceChildren(...footer.children)
      this.fold(phone ? onPhone + this.stepValue : Infinity)
      // Same history entry, new address: Back from a theme returns to everything loaded so far.
      history.replaceState(history.state, "", link.href)
      this.arrive(firstNew)
    } catch {
      link.removeAttribute("aria-busy")
      link.textContent = originalLabel
      // The address is a real page with the same themes: go there instead.
      window.location.href = link.href
    }
  }

  get cards() {
    return [...this.gridTarget.children]
  }

  // Phones show the first `count` cards; the footer says so while any are left. Wider screens
  // always show them all.
  fold(count) {
    this.cards.forEach((card, i) => card.classList.toggle("max-sm:hidden", i >= count))
    const folded = count < this.cards.length
    this.summaryTarget.classList.toggle("max-sm:hidden", folded)
    this.phoneSummaryTarget.hidden = !folded
    if (folded) this.phoneCountTarget.textContent = count.toLocaleString("en-US")
    // The last page's link is only there for the folded cards.
    if (this.hasMoreTarget && this.moreTarget.dataset.last === "true") this.moreTarget.hidden = !folded
  }

  // After "Load more": keyboard focus goes to the first new card, and the new count is read out.
  arrive(card) {
    card?.querySelector("a")?.focus({ preventScroll: true })
    // innerText: only the summary that is showing.
    if (this.hasShownTarget) this.announce(this.shownTarget.innerText.trim())
  }

  announce(text) {
    if (this.hasStatusTarget) this.statusTarget.textContent = text
  }
}
