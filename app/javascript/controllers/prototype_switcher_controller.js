// PROTOTYPE, throwaway: ← and → cycle the variants, keeping the rest of the URL.
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { variants: Array, current: String }

  connect() {
    this.onKey = (event) => {
      if (event.target.closest("input, textarea, select, [contenteditable]")) return
      if (event.key === "ArrowLeft") this.go(-1)
      if (event.key === "ArrowRight") this.go(1)
    }
    document.addEventListener("keydown", this.onKey)
  }

  disconnect() { document.removeEventListener("keydown", this.onKey) }

  prev() { this.go(-1) }
  next() { this.go(1) }

  scenario(event) { if (event.target.value) Turbo.visit(event.target.value) }

  go(step) {
    const keys = this.variantsValue
    const next = keys[(keys.indexOf(this.currentValue) + step + keys.length) % keys.length]
    const url = new URL(window.location)
    url.searchParams.set("variant", next)
    url.searchParams.delete("contact")
    url.searchParams.delete("prep")
    Turbo.visit(url.toString())
  }
}
