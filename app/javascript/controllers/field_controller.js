import { Controller } from "@hotwired/stimulus"

// Click a value to edit it in place; Escape or Cancel puts the value back.
export default class extends Controller {
  static targets = ["show", "form"]

  edit() {
    this.showTarget.hidden = true
    this.formTarget.hidden = false
    const input = this.formTarget.querySelector("[name=value]")
    input.focus()
    if (input.select) input.select()
  }

  cancel() {
    this.formTarget.reset()
    this.formTarget.hidden = true
    this.showTarget.hidden = false
  }
}
