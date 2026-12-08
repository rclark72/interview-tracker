import { Controller } from "@hotwired/stimulus"

// The browser's own time zone. The setup checklist's time zone select gets it preselected, when
// Rails names it, until the owner has chosen one; a hidden field (Try it with demo data) gets its
// name to send.
export default class extends Controller {
  static targets = ["select", "field"]
  static values = { preselect: Boolean }

  connect() {
    const zone = Intl.DateTimeFormat().resolvedOptions().timeZone
    if (this.hasFieldTarget) this.fieldTarget.value = zone
    if (!this.preselectValue || !this.hasSelectTarget) return

    const option = Array.from(this.selectTarget.options).find((option) => option.dataset.tzinfo === zone)
    if (option) this.selectTarget.value = option.value
  }
}
