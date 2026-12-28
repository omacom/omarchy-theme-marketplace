import { Controller } from "@hotwired/stimulus"

// The share dialog on /stats (stats/_share_dialog). A share button passes the pictures it offers;
// they are fetched when the dialog opens, each to copy or download. The page's own button offers a
// set, and takes each chart as it stands: the section's button knows its timeframe and lines
// (chart_controller.js keeps it so).
export default class extends Controller {
  static targets = ["dialog", "title", "list", "item"]

  open({ params: { images, title } }) {
    this.clear()
    this.titleTarget.textContent = title
    this.listTarget.toggleAttribute("data-many", images.length > 1)
    this.dialogTarget.showModal()
    for (const image of images) this.load(this.current(image))
  }

  // The picture as the section's own button has it.
  current(image) {
    const button = this.element.querySelector(`[data-share-name="${image.name}"]`)
    return button ? JSON.parse(button.dataset.shareImagesParam)[0] : image
  }

  async load({ name, title, url }) {
    const item = this.itemTarget.content.firstElementChild.cloneNode(true)
    const [frame, img, caption, copy, download] = ["[data-loading]", "img", "span", "button", "a"].map((selector) => item.querySelector(selector))
    caption.textContent = title
    this.listTarget.append(item)
    try {
      const response = await fetch(url)
      if (!response.ok) throw new Error(response.status)
      const blob = await response.blob()
      if (!item.isConnected) return // closed meanwhile
      img.src = download.href = URL.createObjectURL(blob)
      img.alt = title
      img.hidden = false
      download.download = `omarchy-${name}.png`
      copy.blob = blob
      copy.disabled = false
    } catch {
      caption.textContent = `${title}: not available, try again`
    } finally {
      frame.removeAttribute("data-loading")
    }
  }

  async copy({ currentTarget: button }) {
    const label = button.querySelector("span")
    try {
      await navigator.clipboard.write([new ClipboardItem({ "image/png": button.blob })])
      label.textContent = "Copied"
    } catch {
      label.textContent = "Couldn't copy"
    }
    setTimeout(() => (label.textContent = "Copy"), 1500)
  }

  close() {
    this.dialogTarget.close()
  }

  // A click on the backdrop lands on the dialog itself.
  dismiss(event) {
    if (event.target === this.dialogTarget) this.close()
  }

  clear() {
    for (const img of this.listTarget.querySelectorAll("img[src]")) URL.revokeObjectURL(img.src)
    this.listTarget.replaceChildren()
  }

  // Turbo caches the page as it is when it is left; never with the dialog open.
  disconnect() {
    if (this.dialogTarget.open) this.close()
    this.clear()
  }
}
