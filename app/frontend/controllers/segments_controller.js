import { Controller } from "@hotwired/stimulus"

const fields = { "contacts.locale": "Language", "contacts.name": "Name", "contacts.email_domain": "Email domain",
  "contacts.created_at": "Created at", "contacts.tags": "Tags", custom: "Custom attribute", channel: "Channel active" }
const channels = ["email", "feishu", "wecom", "phone", "slack", "telegram", "dingtalk"]
const operatorLabels = { eq: "is", neq: "is not", gt: "greater than", gte: "at least", lt: "less than", lte: "at most",
  in: "is one of", not_in: "is not one of", exists: "is present", not_exists: "is absent", contains: "contains", within_days: "within days" }
const comparisons = ["eq", "neq", "gt", "gte", "lt", "lte", "in", "not_in", "exists", "not_exists"]
function select(label, entries) {
  const el = document.createElement("select")
  for (const [value, text] of Object.entries(entries)) el.add(new Option(text, value))
  return control(label, el)
}
function choices(items) { return Object.fromEntries(items.map(value => [value, value])) }
function control(label, el) {
  const wrapper = document.createElement("label")
  el.setAttribute("aria-label", label)
  wrapper.append(label, el)
  return el
}
function input(label) { return control(label, document.createElement("input")) }
function button(text, click) {
  const el = document.createElement("button")
  el.type = "button"
  el.textContent = text
  el.addEventListener("click", click)
  return el
}

export default class extends Controller {
  static targets = ["builder", "name", "count", "samples", "error"]
  static values = { preview: String, save: String }

  connect() {
    this.builderTarget.replaceChildren(this.group(1))
    this.changed()
  }
  disconnect() { clearTimeout(this.timer); this.previewRequest?.abort() }

  group(depth) {
    const group = document.createElement("fieldset")
    const join = select("Match", { AND: "All (AND)", OR: "Any (OR)" })
    const children = document.createElement("div")
    const actions = document.createElement("div")
    actions.className = "segment-actions"
    const add = item => {
      if (children.children.length >= 20) {
        this.errorTarget.textContent = "Each group can contain up to 20 conditions or groups."
        return
      }
      children.append(item)
      this.changed()
    }
    const addRule = button("Add condition", () => add(this.rule()))
    actions.append(addRule)
    if (depth < 3) actions.append(button("Add group", () => add(this.group(depth + 1))))
    if (depth > 1) actions.append(button("Remove group", () => { group.remove(); this.changed() }))
    join.addEventListener("change", () => this.changed())
    children.append(this.rule())
    group.append(join.parentNode, children, actions)
    group.read = () => ({ op: join.value, rules: Array.from(children.children, child => child.read()) })
    return group
  }

  rule() {
    const row = document.createElement("div")
    row.className = "segment-rule"
    const field = select("Field", fields)
    const remove = button("Remove", () => { row.remove(); this.changed() })
    const draw = () => {
      const kind = field.value
      const key = kind === "custom" ? input("Attribute key") : kind === "channel" ? select("Channel", choices(channels)) : null
      const ops = kind === "channel" ? ["eq", "neq"] : kind === "contacts.tags" ? ["contains", "exists", "not_exists"] :
        [...comparisons, kind === "contacts.created_at" ? "within_days" : "contains"]
      const op = select("Operator", Object.fromEntries(ops.map(id => [id, operatorLabels[id]])))
      const value = kind === "channel" ? select("Value", choices(["true", "false"])) : input("Value")
      if (kind === "contacts.locale") value.value = "en"
      const showValue = () => {
        value.parentNode.hidden = ["exists", "not_exists"].includes(op.value)
        if (["in", "not_in"].includes(op.value)) value.placeholder = '["pro","team"]'
        else if (kind === "contacts.created_at") value.placeholder = op.value === "within_days" ? "30" : "2026-01-01T00:00:00Z"
        else value.placeholder = ""
      }
      row.replaceChildren(field.parentNode)
      if (key) row.append(key.parentNode)
      row.append(op.parentNode, value.parentNode, remove)
      op.addEventListener("change", showValue)
      showValue()
      row.read = () => {
        const rule = { field: kind === "custom" ? "custom." + key.value : kind === "channel" ? "channel." + key.value + ".active" : kind, operator: op.value }
        if (value.parentNode.hidden) return rule
        let v = value.value
        if (["in", "not_in"].includes(op.value)) {
          try { v = JSON.parse(v) } catch { throw new Error("Enter the list as a JSON array.") }
        } else if (kind === "channel" || op.value === "within_days" || kind === "custom") {
          try { v = JSON.parse(v) } catch { /* Plain text is a custom attribute value. */ }
        }
        for (const item of Array.isArray(v) ? v : [v]) {
          if (Number.isInteger(item) && !Number.isSafeInteger(item)) throw new Error("Enter long identifiers as quoted text.")
        }
        return { ...rule, value: v }
      }
    }
    field.addEventListener("change", draw)
    row.addEventListener("input", () => this.changed())
    row.addEventListener("change", () => this.changed())
    draw()
    return row
  }

  changed() {
    clearTimeout(this.timer)
    this.previewRequest?.abort()
    this.countTarget.textContent = "Updating…"
    this.samplesTarget.replaceChildren()
    this.timer = setTimeout(() => this.preview(), 180)
  }

  async request(url, signal) {
    const predicate = this.builderTarget.firstElementChild.read()
    const response = await fetch(url, { method: "POST", signal, headers: {
      "Content-Type": "application/json", Accept: "application/json",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content,
    }, body: JSON.stringify({ segment: { name: this.hasNameTarget ? this.nameTarget.value : "", predicate } }) })
    if (!response.headers.get("content-type")?.includes("application/json")) throw new Error("Reload the page and check your workspace access.")
    const data = await response.json()
    if (!response.ok) throw new Error([data.path, data.error].filter(Boolean).join(" · ") || "Request failed.")
    return data
  }

  async preview() {
    const request = new AbortController()
    this.previewRequest = request
    try {
      const result = await this.request(this.previewValue, request.signal)
      if (request.signal.aborted) return
      this.errorTarget.textContent = ""
      this.countTarget.textContent = result.count === 0 ? "No contacts match" : result.count + (result.count === 1 ? " contact" : " contacts")
      this.samplesTarget.replaceChildren(...result.samples.map(sample => {
        const li = document.createElement("li")
        li.textContent = sample.name
        return li
      }))
    } catch (error) {
      if (request.signal.aborted) return
      this.countTarget.textContent = "Preview unavailable"
      this.errorTarget.textContent = error.message
    }
  }

  async save(event) {
    event.preventDefault()
    const submit = event.submitter
    submit.disabled = true
    clearTimeout(this.timer)
    this.previewRequest?.abort()
    try {
      const result = await this.request(this.saveValue)
      window.location.assign(result.location)
    } catch (error) { this.errorTarget.textContent = error.message; submit.disabled = false }
  }
}
