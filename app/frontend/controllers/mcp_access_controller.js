import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["access", "choices"]

  connect() {
    this.sync()
  }

  sync() {
    if (!this.hasChoicesTarget) return
    const disabled = this.accessTarget.value !== "write"
    this.choicesTarget.disabled = disabled
    if (disabled) {
      for (const input of this.choicesTarget.querySelectorAll("input")) input.checked = false
    }
  }
}
