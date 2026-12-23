import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["guide", "notice"]

  edit() {
    if (!this.hasGuideTarget) return

    this.guideTarget.hidden = true
    this.noticeTarget.hidden = false
  }
}
