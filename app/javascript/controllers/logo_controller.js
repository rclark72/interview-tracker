import { Controller } from "@hotwired/stimulus"

// A Company logo hotlinked from Brandfetch. When it can't load, it is removed and the initials
// under it show instead.
export default class extends Controller {
  static targets = ["image"]

  connect() {
    const image = this.hasImageTarget && this.imageTarget
    if (image && image.complete && image.naturalWidth === 0) this.fallback()
  }

  fallback() {
    if (this.hasImageTarget) this.imageTarget.remove()
    this.element.classList.remove("has-logo")
  }
}
