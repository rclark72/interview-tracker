import { Controller } from "@hotwired/stimulus"

// Drag a card to a column to change its Stage by hand. Dropping on Closed asks which final
// Stage first.
export default class extends Controller {
  static targets = ["form", "stage", "dialog", "closeForm", "name"]

  start(event) {
    this.dragged = event.params
    event.dataTransfer.effectAllowed = "move"
    event.dataTransfer.setData("text/plain", event.params.name)
  }

  end() {
    this.dragged = null
    this.clearHighlight()
  }

  over(event) {
    if (!this.dragged) return
    event.preventDefault()
    this.clearHighlight()
    event.currentTarget.classList.add("over")
  }

  leave(event) {
    if (!event.currentTarget.contains(event.relatedTarget)) event.currentTarget.classList.remove("over")
  }

  drop(event) {
    if (!this.dragged) return
    event.preventDefault()
    const { url, from, name } = this.dragged
    const to = event.params.stage
    this.end()
    if (to === from) return

    if (to === "closed") {
      this.closeFormTarget.action = url
      this.nameTarget.textContent = name
      this.dialogTarget.showModal()
    } else {
      this.formTarget.action = url
      this.stageTarget.value = to
      this.formTarget.requestSubmit()
    }
  }

  cancel() {
    this.dialogTarget.close()
  }

  clearHighlight() {
    this.element.querySelectorAll(".col.over").forEach((column) => column.classList.remove("over"))
  }
}
