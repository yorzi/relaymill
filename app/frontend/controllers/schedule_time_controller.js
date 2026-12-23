import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { timestamp: String, label: String }

  connect() {
    // Use the offset at the approved instant, including daylight saving changes.
    const instant = new Date(this.timestampValue.replace(/(\.\d{3})\d+Z$/, "$1Z"))
    try {
      const format = new Intl.DateTimeFormat(document.documentElement.lang || "en", {
        year: "numeric", month: "2-digit", day: "2-digit",
        hour: "2-digit", minute: "2-digit", second: "2-digit", hourCycle: "h23",
        timeZoneName: "shortOffset"
      })
      this.element.textContent = `${this.labelValue} · ${format.format(instant)}`
      this.element.dataset.timeZone = format.resolvedOptions().timeZone
    } catch {
      // Keep the server-rendered UTC time and fallback for older browsers.
    }
  }
}
