import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["access", "choices", "preview", "tool", "count", "workspace", "resetNotice"]

  connect() {
    this.sync()
  }

  sync(event) {
    // Optional operations are chosen for one workspace. Switching the
    // destination must not carry those choices into the new preview.
    if (this.hasWorkspaceTarget && this.hasChoicesTarget && event?.type === "change") {
      const selected = this.choicesTarget.querySelectorAll("input:checked")
      const reset = event.target === this.workspaceTarget && selected.length > 0
      if (reset) {
        for (const input of selected) input.checked = false
      }
      this.resetNoticeTarget.hidden = !reset
    }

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
