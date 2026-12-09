import { Controller } from "@hotwired/stimulus"

// A photo hotlinked from LinkedIn, such as a Possible match's. LinkedIn's photo links expire, so
// when it can't load it is removed and the initials under it show instead.
export default class extends Controller {
  connect() {
    if (this.element.complete && this.element.naturalWidth === 0) this.fallback()
  }

  fallback() {
    this.element.remove()
  }
}
