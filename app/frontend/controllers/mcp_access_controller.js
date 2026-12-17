import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["access", "choices", "preview", "tool", "count"]

  connect() {
    this.sync()
  }

  sync() {
    // Personal grants have an access selector. OAuth scopes are fixed by
    // the request, so Rails omits ineligible tools and choices entirely.
    const writable = !this.hasAccessTarget || this.accessTarget.value === "write"
    if (this.hasAccessTarget && this.hasChoicesTarget) {
      this.choicesTarget.disabled = !writable
      if (!writable) {
        for (const input of this.choicesTarget.querySelectorAll("input")) input.checked = false
      }
    }
    if (!this.hasPreviewTarget) return

    const fields = this.element.elements
    const selected = {
      read: true,
      write: writable,
      submit: writable && fields.broadcast_submission?.checked,
      schedule: writable && fields.broadcast_scheduling?.checked
    }
    let count = 0
    for (const tool of this.toolTargets) {
      tool.hidden = !selected[tool.dataset.permission]
      if (!tool.hidden) count++
    }
    if (this.countTarget.textContent !== String(count)) this.countTarget.textContent = String(count)
    this.previewTarget.hidden = false
  }
}
