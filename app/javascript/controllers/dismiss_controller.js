import { Controller } from "@hotwired/stimulus"

// Puts away a question the owner answered "Not now", on the page only: nothing is saved.
export default class extends Controller {
  dismiss() {
    this.element.remove()
  }
}
