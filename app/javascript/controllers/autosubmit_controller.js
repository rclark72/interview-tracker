import { Controller } from "@hotwired/stimulus"

// Submits its form as soon as a value changes, like the Stage select.
export default class extends Controller {
  submit() {
    this.element.requestSubmit()
  }
}
