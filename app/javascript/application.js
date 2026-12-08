// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import "@hotwired/turbo-rails"
import "controllers"

// A page refresh morphs the page in place. A modal dialog open at the time keeps its element, and
// the morph only takes away its open attribute: the dialog vanishes but stays modal, so the rest of
// the page ignores every click. Close it properly instead, which also fires its close event.
addEventListener("turbo:before-morph-attribute", (event) => {
  const { target, detail } = event
  if (target instanceof HTMLDialogElement && detail.attributeName === "open" &&
      detail.mutationType === "remove" && target.open) {
    event.preventDefault()
    target.close()
  }
})

// Nor should a modal dialog be in the snapshot Turbo keeps for going back to this page.
addEventListener("turbo:before-cache", () => {
  document.querySelectorAll("dialog:modal").forEach((dialog) => dialog.close())
})
