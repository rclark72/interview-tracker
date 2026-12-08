import { Controller } from "@hotwired/stimulus"

// Opens the folded Conversation (and nothing else) that holds the message the URL points at, so
// a Timeline or Review list link to an Email lands on its text.
export default class extends Controller {
  connect() {
    this.reveal = this.reveal.bind(this)
    window.addEventListener("hashchange", this.reveal)
    this.reveal()
  }

  disconnect() {
    window.removeEventListener("hashchange", this.reveal)
  }

  reveal() {
    const id = decodeURIComponent(window.location.hash.slice(1))
    const target = id && document.getElementById(id)
    if (!target || !this.element.contains(target)) return

    const conversation = target.closest("details.conv")
    if (conversation && !conversation.open) conversation.open = true
    target.scrollIntoView({ block: "start" })
  }
}
