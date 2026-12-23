import { Controller } from "@hotwired/stimulus"

// Sets of themes that take turns in one space (the collections on the home
// page). Every `interval` the next panel fades in, on a loop. The line under the current
// tab fills as its turn runs, and that animation is the clock: pausing it pauses the rotation.
//
// A set with more themes than fit shows the next `group` of them each time its turn comes round,
// so the strip is not the same three on every lap. The pictures of the group that is up next are
// fetched as the set leaves, ahead of its return.
//
// It waits while the pointer is over the cards or the focus is inside, while the section is off screen and while
// the page is in the background. Picking a tab ends the rotation: from then on it stays where the
// person put it. With reduced motion it never moves by itself.
export default class extends Controller {
  static targets = ["tab", "panel", "more", "bar"]
  static values = { interval: { type: Number, default: 8000 }, group: { type: Number, default: 3 } }

  connect() {
    this.holds = new Set()
    this.stopped = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    // Left hidden in the markup so that without JavaScript only the first shows.
    this.panelTargets.forEach((panel) => { panel.hidden = false })
    this.onVisibility = () => this.hold("background", document.hidden)
    document.addEventListener("visibilitychange", this.onVisibility)
    this.observer = new IntersectionObserver(([entry]) => this.hold("offscreen", !entry.isIntersecting))
    this.observer.observe(this.element)
    this.show(0)
  }

  disconnect() {
    this.countdown?.cancel()
    this.observer?.disconnect()
    document.removeEventListener("visibilitychange", this.onVisibility)
  }

  pick(event) {
    this.stopped = true
    this.show(this.tabTargets.indexOf(event.currentTarget))
  }

  // Left and right move between the tabs, as in any tab list.
  key(event) {
    const step = { ArrowLeft: -1, ArrowRight: 1 }[event.key]
    if (!step) return
    event.preventDefault()
    const count = this.tabTargets.length
    this.stopped = true
    this.show((this.index + step + count) % count)
    this.tabTargets[this.index].focus()
  }

  hover() { this.hold("hover", true) }
  unhover() { this.hold("hover", false) }
  focus() { this.hold("focus", true) }
  blur(event) { if (!this.element.contains(event.relatedTarget)) this.hold("focus", false) }

  hold(reason, on) {
    on ? this.holds.add(reason) : this.holds.delete(reason)
    if (!this.countdown) return
    this.holds.size ? this.countdown.pause() : this.countdown.play()
  }

  show(index) {
    const leaving = this.panelTargets[this.index]
    const arriving = this.panelTargets[index]
    if (leaving && leaving !== arriving) {
      this.cards(leaving, 1).forEach((card) => card.querySelectorAll("img").forEach((img) => { img.loading = "eager" }))
      leaving.dataset.shown = ""
    }
    // Its second turn onwards: on to the next group, while it is still out of sight.
    if (arriving !== leaving && "shown" in arriving.dataset) this.advance(arriving)
    this.index = index
    this.tabTargets.forEach((tab, i) => {
      tab.setAttribute("aria-selected", i === index)
      tab.tabIndex = i === index ? 0 : -1
    })
    // On phones the tabs can be wider than their row; keep the current one in view.
    const tab = this.tabTargets[index]
    tab.parentElement.scrollLeft = tab.offsetLeft - (tab.parentElement.clientWidth - tab.offsetWidth) / 2
    this.panelTargets.forEach((panel, i) => { panel.inert = i !== index })
    this.moreTargets.forEach((link) => { link.hidden = Number(link.dataset.index) !== index })
    this.run()
  }

  // The cards of the group `ahead` turns on from the one showing in `panel`.
  cards(panel, ahead) {
    const all = [...panel.querySelectorAll("li")]
    if (all.length <= this.groupValue) return all
    const first = Math.max(all.findIndex((card) => !card.hidden), 0)
    const start = (first + ahead * this.groupValue) % all.length
    return all.slice(start, start + this.groupValue)
  }

  advance(panel) {
    const next = this.cards(panel, 1)
    panel.querySelectorAll("li").forEach((card) => { card.hidden = !next.includes(card) })
    panel.querySelectorAll("[data-controller~=scroll-hint]").forEach((row) => { row.scrollLeft = 0 })
  }

  run() {
    this.countdown?.cancel()
    this.countdown = null
    if (this.stopped || this.panelTargets.length < 2) return
    this.countdown = this.barTargets[this.index].animate(
      [{ scale: "0 1" }, { scale: "1 1" }], { duration: this.intervalValue, easing: "linear" })
    this.countdown.onfinish = () => this.show((this.index + 1) % this.panelTargets.length)
    if (this.holds.size) this.countdown.pause()
  }
}
