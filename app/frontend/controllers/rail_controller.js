import { Controller } from "@hotwired/stimulus"

// Keep a single set of destinations. On a small home screen it also serves
// as the directory after Today's work. Without JS every link remains usable.
export default class extends Controller {
  static targets = ["rail", "menu", "button", "directory"]

  connect() {
    this.desktop = window.matchMedia("(min-width: 54rem)")
    this.resize = () => {
      const wide = this.desktop.matches
      this.buttonTarget.hidden = wide || this.hasDirectoryTarget
      const parent = wide || !this.hasDirectoryTarget ? this.railTarget : this.directoryTarget
      if (this.menuTarget.parentElement !== parent) parent.append(this.menuTarget)
      this.show(wide || this.hasDirectoryTarget)
    }
    this.desktop.addEventListener("change", this.resize)
    this.resize()
  }

  disconnect() {
    this.desktop.removeEventListener("change", this.resize)
  }

  toggle() {
    this.show(this.menuTarget.hidden)
  }

  close() {
    if (this.buttonTarget.hidden || this.menuTarget.hidden) return
    this.show(false)
    this.buttonTarget.focus()
  }

  show(open) {
    this.menuTarget.hidden = !open
    this.buttonTarget.setAttribute("aria-expanded", String(open))
  }
}
