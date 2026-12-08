import { Controller } from "@hotwired/stimulus"

// Drag a card to another column to change its Stage by hand. Dropping on Closed asks which final
// Stage. Built on pointer events, so it works with a mouse, a pen or a finger.
export default class extends Controller {
  static targets = ["card", "column", "form", "stage", "closeDialog", "closeName"]

  grab(event) {
    if (event.button !== 0 || this.drag) return

    const card = event.currentTarget
    this.drag = { card, from: card.closest("[data-column]"), x: event.clientX, y: event.clientY, moved: false }
    this.onMove = this.move.bind(this)
    this.onDrop = this.drop.bind(this)
    window.addEventListener("pointermove", this.onMove)
    window.addEventListener("pointerup", this.onDrop, { once: true })
    window.addEventListener("pointercancel", this.onDrop, { once: true })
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
    window.removeEventListener("pointermove", this.onMove)
    window.removeEventListener("pointerup", this.onDrop)
    window.removeEventListener("pointercancel", this.onDrop)
    const drag = this.drag
    this.drag = null
    if (!drag?.moved) return

    const column = event.type === "pointerup" ? this.columnAt(event) : null
    drag.card.classList.remove("dragging")
    drag.card.style.transform = ""
    this.highlight(null)
    if (!column || column === drag.from) return

    if (column.dataset.column === "closed") {
      this.pending = drag.card
      this.closeNameTarget.textContent = drag.card.dataset.name
      this.closeDialogTarget.showModal()
    } else {
      this.submit(drag.card, column.dataset.column)
    }
  }

  close(event) {
    const card = this.pending
    this.pending = null
    this.closeDialogTarget.close()
    if (card) this.submit(card, event.currentTarget.dataset.stage)
  }

  cancel() {
    this.pending = null
    if (this.closeDialogTarget.open) this.closeDialogTarget.close()
  }

  submit(card, stage) {
    this.formTarget.action = card.dataset.url
    this.stageTarget.value = stage
    this.formTarget.requestSubmit()
  }

  columnAt(event) {
    const element = document.elementFromPoint(event.clientX, event.clientY)
    return element?.closest("[data-board-target~='column']") || null
  }

  highlight(column) {
    this.columnTargets.forEach((each) => each.classList.toggle("over", each === column))
  }

  disconnect() {
    if (this.onMove) window.removeEventListener("pointermove", this.onMove)
  }
}
