import { Controller } from "@hotwired/stimulus"

// Drag a card to a column to change its Stage by hand. Dropping on Closed asks which final
// Stage first. Built on pointer events rather than HTML drag and drop, so it works with a
// mouse, a pen or a finger.
export default class extends Controller {
  static targets = ["form", "stage", "dialog", "closeForm", "name", "column"]

  grab(event) {
    if (event.button !== 0 || this.drag) return

    const card = event.currentTarget
    this.drag = { card, params: event.params, x: event.clientX, y: event.clientY, moved: false }
    this.onMove = this.move.bind(this)
    this.onDrop = this.drop.bind(this)
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onDrop)
    window.addEventListener("pointercancel", this.onDrop)
  }

  move(event) {
    const drag = this.drag
    const dx = event.clientX - drag.x
    const dy = event.clientY - drag.y
    if (!drag.moved && Math.hypot(dx, dy) < 4) return

    if (!drag.moved) {
      drag.moved = true
      drag.card.classList.add("dragging")
    }
    event.preventDefault()
    drag.card.style.transform = `translate(${dx}px, ${dy}px)`
    this.highlight(this.columnAt(event))
  }

  drop(event) {
    this.stopListening()
    const drag = this.drag
    this.drag = null
    if (!drag?.moved) return

    // A drag ends with a click on the card, which must not follow the card's link.
    this.justDragged = true
    setTimeout(() => { this.justDragged = false }, 0)

    const column = event.type === "pointerup" ? this.columnAt(event) : null
    drag.card.classList.remove("dragging")
    drag.card.style.transform = ""
    this.highlight(null)
    if (!column) return

    const { url, from, name } = drag.params
    const to = column.dataset.boardStageParam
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

  swallow(event) {
    if (!this.justDragged) return
    event.preventDefault()
    event.stopPropagation()
  }

  cancel() {
    this.dialogTarget.close()
  }

  columnAt(event) {
    const element = document.elementFromPoint(event.clientX, event.clientY)
    return element?.closest("[data-board-target~='column']") || null
  }

  highlight(column) {
    this.columnTargets.forEach((each) => each.classList.toggle("over", each === column))
  }

  stopListening() {
    window.removeEventListener("pointermove", this.onMove)
    window.removeEventListener("pointerup", this.onDrop)
    window.removeEventListener("pointercancel", this.onDrop)
  }

  disconnect() {
    this.stopListening()
  }
}
