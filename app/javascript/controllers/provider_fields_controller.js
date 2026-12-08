import { Controller } from "@hotwired/stimulus"

// Add an Inbox: shows the chosen provider's app-password help, and the server fields only for
// Other IMAP server. Hidden fields are disabled so they aren't sent or required.
export default class extends Controller {
  static targets = ["select", "part"]

  connect() {
    this.change()
  }

  change() {
    const provider = this.selectTarget.value
    this.partTargets.forEach((part) => {
      const shown = part.dataset.providers.split(" ").includes(provider)
      part.hidden = !shown
      part.querySelectorAll("input, select").forEach((field) => { field.disabled = !shown })
    })
  }
}
