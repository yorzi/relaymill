import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["button", "details"]

  toggle() {
    const open = this.detailsTarget.hidden
    this.detailsTarget.hidden = !open
    this.buttonTarget.setAttribute("aria-expanded", String(open))
    const { hide, show } = this.buttonTarget.dataset
    this.buttonTarget.textContent = open ? hide : show
  }
}
