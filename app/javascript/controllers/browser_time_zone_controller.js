import { Controller } from "@hotwired/stimulus"

// The setup checklist's time zone: selects the browser's own zone, when Rails names it, until
// the owner has chosen one.
export default class extends Controller {
  static targets = ["select"]
  static values = { preselect: Boolean }

  connect() {
    if (!this.preselectValue) return

    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    const option = Array.from(this.selectTarget.options).find((option) => option.dataset.tzinfo === zone)
    if (option) this.selectTarget.value = option.value
  }
}
