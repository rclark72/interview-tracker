import { Controller } from "@hotwired/stimulus"

// The hand merge dialog: a link aimed at its frame opens it over the current page, and closing
// it empties the frame so the next merge starts fresh. The merge itself leaves the frame and
// reloads the page underneath.
export default class extends Controller {
  static targets = ["frame"]

  open() {
    if (!this.element.open) this.element.showModal()
  }

  close() {
    this.element.close()
  }

  clear() {
    this.frameTarget.removeAttribute("src")
    this.frameTarget.innerHTML = ""
  }

  // A click on the backdrop, outside the dialog's box, closes it.
  backdrop(event) {
    if (event.target === this.element) this.close()
  }
}
