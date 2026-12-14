import { Controller } from "@hotwired/stimulus"

const comparisons = ["eq", "neq", "gt", "gte", "lt", "lte", "in", "not_in", "exists", "not_exists"]
function select(label, entries) {
  const el = document.createElement("select")
  for (const [value, text] of Object.entries(entries)) el.add(new Option(text, value))
  return control(label, el)
}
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
  static targets = ["builder", "name", "count", "samples", "error", "empty", "limit",
    "brief", "review", "generate", "conditions", "estimate", "applied", "failure", "busy"]
  static values = { preview: String, save: String, copy: Object }

  connect() {
    this.copy = this.copyValue
    this.builderTarget.replaceChildren(this.group(1))
    this.changed()
  }
  disconnect() { clearTimeout(this.timer); this.previewRequest?.abort(); this.suggestionRequest?.abort() }

  revisit() {
    if (!document.hidden && !this.saving) this.changed()
  }

  discard() {
    this.suggestionRequest?.abort()
    this.proposed = null
    this.reviewTarget.hidden = true
    this.conditionsTarget.replaceChildren()
    this.failureTarget.textContent = ""
    this.busyTarget.hidden = true
    this.generateTarget.disabled = false
  }

  async suggest() {
    this.discard()
    const request = new AbortController()
    this.suggestionRequest = request
    const { value: brief, dataset: { url, revision } } = this.briefTarget
    this.generateTarget.disabled = true
    this.busyTarget.hidden = false
    try {
      const { predicate, count } = await this.post(url, { suggestion: { brief, revision } }, request.signal)
      if (request.signal.aborted) return
      this.conditionsTarget.replaceChildren(this.summary(predicate))
      this.estimateTarget.textContent = this.total(count)
      this.proposed = predicate
      this.reviewTarget.hidden = false
      this.reviewTarget.querySelector("button").focus()
    } catch (error) {
      if (!request.signal.aborted) this.failureTarget.textContent = error instanceof TypeError ? this.copy.fail : error.message
    } finally {
      if (!request.signal.aborted) {
        this.busyTarget.hidden = true
        this.generateTarget.disabled = false
      }
    }
  }

  summary(group) {
    const container = document.createElement("div")
    const heading = document.createElement("strong")
    heading.textContent = group.op === "AND" ? this.copy.all : this.copy.any
    const list = document.createElement("ul")
    for (const rule of group.rules) {
      const item = document.createElement("li")
      if (rule.rules) item.append(this.summary(rule))
      else {
        const [family, key] = rule.field.split(".")
        const label = family === "contacts" ? this.copy.fields[key] :
          this.copy.fields[family] + " · " + (family === "channel" ? this.copy.channels[key] : key)
        const value = typeof rule.value === "boolean" ? (rule.value ? this.copy.yes_label : this.copy.no_label) :
          JSON.stringify(rule.value)
        item.textContent = [label, this.copy.operators[rule.operator], value].filter(Boolean).join(" ")
      }
      list.append(item)
    }
    container.append(heading, list)
    return container
  }

  apply() {
    if (!this.proposed) return
    const group = this.group(1, this.proposed)
    this.previous = this.builderTarget.firstElementChild
    this.builderTarget.replaceChildren(group)
    this.discard()
    this.appliedTarget.hidden = false
    this.changed()
    this.builderTarget.querySelector("select").focus()
  }

  undo() {
    if (!this.previous) return
    this.builderTarget.replaceChildren(this.previous)
    this.previous = null
    this.appliedTarget.hidden = true
    this.changed()
    this.builderTarget.querySelector("select").focus()
  }

  total(count) {
    return count === 0 ? this.copy.none : count === 1 ? this.copy.one : this.copy.many.replace("{count}", count)
  }

  group(depth, source) {
    const group = document.createElement("fieldset")
    const join = select(this.copy.match, { AND: this.copy.all, OR: this.copy.any })
    const children = document.createElement("div")
    const actions = document.createElement("div")
    actions.className = "segment-actions"
    const add = item => {
      if (children.children.length >= 20) {
        this.errorTarget.textContent = this.copy.limit
        return
      }
      children.append(item)
      this.changed()
    }
    const addRule = button(this.copy.condition, () => add(this.rule()))
    actions.append(addRule)
    if (depth < 3) actions.append(button(this.copy.group, () => add(this.group(depth + 1))))
    if (depth > 1) actions.append(button(this.copy.remove_group, () => { group.remove(); this.changed() }))
    join.addEventListener("change", () => this.changed())
    if (source) {
      join.value = source.op
      for (const rule of source.rules) children.append(rule.rules ? this.group(depth + 1, rule) : this.rule(rule))
    } else children.append(this.rule())
    group.append(join.parentNode, children, actions)
    group.read = () => ({ op: join.value, rules: Array.from(children.children, child => child.read()) })
    return group
  }

  rule(source) {
    const row = document.createElement("div")
    row.className = "segment-rule"
    const fields = Object.fromEntries(Object.entries(this.copy.fields).map(([key, label]) =>
      [["custom", "channel"].includes(key) ? key : "contacts." + key, label]))
    const field = select(this.copy.field, fields)
    const remove = button(this.copy.remove, () => { row.remove(); this.changed() })
    if (source) field.value = source.field.startsWith("contacts.") ? source.field : source.field.split(".")[0]
    const draw = initial => {
      const kind = field.value
      const key = kind === "custom" ? input(this.copy.key) : kind === "channel" ? select(this.copy.channel, this.copy.channels) : null
      const ops = kind === "channel" ? ["eq", "neq", "exists", "not_exists"] : kind === "contacts.tags" ? ["contains", "exists", "not_exists"] :
        [...comparisons, kind === "contacts.created_at" ? "within_days" : "contains"]
      const op = select(this.copy.operator, Object.fromEntries(ops.map(id => [id, this.copy.operators[id]])))
      const value = kind === "channel" ? select(this.copy.value, { true: this.copy.yes_label, false: this.copy.no_label }) : input(this.copy.value)
      if (kind === "contacts.locale") value.value = "en"
      if (initial) {
        if (key) key.value = initial.field.split(".")[1]
        op.value = initial.operator
        if ("value" in initial) {
          value.value = kind === "custom" || Array.isArray(initial.value) ? JSON.stringify(initial.value) : String(initial.value)
        }
      }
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
          try { v = JSON.parse(v) } catch { throw new Error(this.copy.list) }
        } else if (kind === "channel" || op.value === "within_days" || kind === "custom") {
          try { v = JSON.parse(v) } catch { /* Plain text is a custom attribute value. */ }
        }
        for (const item of Array.isArray(v) ? v : [v]) {
          if (Number.isInteger(item) && !Number.isSafeInteger(item)) throw new Error(this.copy.identifier)
        }
        return { ...rule, value: v }
      }
    }
    field.addEventListener("change", () => draw())
    row.addEventListener("input", () => this.changed())
    row.addEventListener("change", () => this.changed())
    draw(source)
    return row
  }

  changed() {
    clearTimeout(this.timer)
    this.previewRequest?.abort()
    this.countTarget.textContent = this.copy.loading
    this.emptyTarget.hidden = true
    this.limitTarget.hidden = true
    this.samplesTarget.replaceChildren()
    this.timer = setTimeout(() => this.preview(), 180)
  }

  async request(url, signal) {
    const predicate = this.builderTarget.firstElementChild.read()
    return this.post(url, { segment: { name: this.hasNameTarget ? this.nameTarget.value : "", predicate } }, signal)
  }

  async post(url, payload, signal) {
    const response = await fetch(url, { method: "POST", signal, headers: {
      "Content-Type": "application/json", Accept: "application/json",
      "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content,
    }, body: JSON.stringify(payload) })
    if (!response.headers.get("content-type")?.includes("application/json")) throw new Error(this.copy.reload)
    const data = await response.json()
    if (!response.ok) throw new Error([data.path, data.error].filter(Boolean).join(" · ") || this.copy.fail)
    return data
  }

  async preview() {
    const request = new AbortController()
    this.previewRequest = request
    try {
      const result = await this.request(this.previewValue, request.signal)
      if (request.signal.aborted) return
      this.errorTarget.textContent = ""
      this.countTarget.textContent = this.total(result.count)
      this.emptyTarget.hidden = result.count !== 0
      this.limitTarget.hidden = result.count === 0
      this.samplesTarget.replaceChildren(...result.samples.map(sample => {
        const li = document.createElement("li")
        li.textContent = sample.name
        return li
      }))
    } catch (error) {
      if (request.signal.aborted) return
      this.countTarget.textContent = this.copy.unavailable
      this.errorTarget.textContent = error instanceof TypeError ? this.copy.fail : error.message
    }
  }

  async save(event) {
    event.preventDefault()
    const submit = event.submitter
    this.saving = true
    submit.disabled = true
    clearTimeout(this.timer)
    this.previewRequest?.abort()
    try {
      const result = await this.request(this.saveValue)
      window.location.assign(result.location)
    } catch (error) {
      this.saving = false
      this.errorTarget.textContent = error instanceof TypeError ? this.copy.fail : error.message
      submit.disabled = false
      if (this.countTarget.textContent === this.copy.loading) this.countTarget.textContent = this.copy.unavailable
    }
  }
}
