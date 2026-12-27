import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["link", "message"]

  disconnect() {
    this.request?.abort()
  }

  async refresh(event) {
    if (event.ctrlKey || event.metaKey || event.shiftKey || event.altKey || event.button !== 0) return
    event.preventDefault()
    if (this.request) return

    const link = this.linkTarget
    const message = this.messageTarget
    const request = new AbortController()
    this.request = request
    const timeout = setTimeout(() => request.abort(), 15000)
    link.setAttribute("aria-disabled", "true")
    delete message.dataset.error
    message.textContent = message.dataset.loading
    try {
      const response = await fetch(link.href, {
        mode: "same-origin", redirect: "manual", cache: "no-store", signal: request.signal,
        headers: { "X-RelayMill-Report": "refresh" }
      })
      if (!this.element.isConnected) return
      // Re-enter the normal sign-in or access-denied page if access changed.
      if (response.type === "opaqueredirect" || [401, 403, 404].includes(response.status)) {
        window.location.replace(link.href)
        return
      }
      if (!response.ok || !response.headers.get("content-type")?.startsWith("text/html")) throw new Error()
      const page = new DOMParser().parseFromString(await response.text(), "text/html")
      if (!this.element.isConnected) return
      const next = page.getElementById(this.element.id)
      if (!next?.querySelector(".report-data > p") || !next.querySelector(".report-refresh time[datetime]") ||
          next.querySelector(".report-refresh a")?.getAttribute("href") !== link.getAttribute("href")) throw new Error()
      if (next.lang !== this.element.lang || next.dataset.approvalStatus !== this.element.dataset.approvalStatus ||
          next.querySelector(".report-copy")?.outerHTML !== this.element.querySelector(".report-copy")?.outerHTML ||
          next.dataset.reviewBlocked !== this.element.dataset.reviewBlocked) {
        window.location.replace(link.href)
        return
      }

      const rows = next.querySelector(".delivery-rows")
      const previous = this.element.querySelector(".delivery-rows")
      if (rows && previous) rows.open = previous.open
      const status = page.getElementById("broadcast-status")
      if (status) document.getElementById("broadcast-status")?.replaceWith(status)
      this.element.querySelector(".report-refresh time").replaceWith(next.querySelector(".report-refresh time"))
      this.element.querySelector(".report-data").replaceWith(next.querySelector(".report-data"))
      message.textContent = message.dataset.updated
    } catch {
      message.dataset.error = ""
      message.textContent = message.dataset.failure
    } finally {
      clearTimeout(timeout)
      this.request = null
      link.removeAttribute("aria-disabled")
    }
  }
}
