import { Controller } from "@hotwired/stimulus"

// Narrows the hand merge picker's cards to those whose name, Role, domains or addresses hold
// what is typed, hiding groups left empty.
export default class extends Controller {
  static targets = ["input", "card", "group"]

  filter() {
    const query = this.inputTarget.value.trim().toLowerCase()
    this.cardTargets.forEach((card) => { card.hidden = query !== "" && !card.dataset.text.includes(query) })
    this.groupTargets.forEach((group) => { group.hidden = !group.querySelector(".mg-card:not([hidden])") })
  }
}
