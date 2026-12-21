import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"
import { checkToolPreview } from "../support/mcp_tool_preview.mjs"

const origin = "https://localhost"
const path = "/oauth/authorize"
const base = ["workspace_summary", "suggest_email_draft"]
const submit = ["preview_broadcast_approval", "request_broadcast_approval"]
const schedule = "schedule_broadcast"

async function check(context, locale, markup, assets) {
  const page = await context.newPage()
  page.setDefaultTimeout(8000)
  const requested = new Set()
  const unexpected = []
  await page.route("**/*", route => {
    const request = route.request()
    const url = new URL(request.url())
    if (request.method() === "GET" && url.origin === origin && !url.search) {
      if (url.pathname === path) return route.fulfill({ contentType: "text/html; charset=utf-8", body: markup })
      if (Object.hasOwn(assets, url.pathname)) {
        requested.add(url.pathname)
        const contentType = url.pathname.endsWith(".js") ? "text/javascript" : "text/css"
        return route.fulfill({ contentType, body: assets[url.pathname] })
      }
    }
    unexpected.push(request.resourceType())
    return route.abort()
  })
  await page.goto(origin + path)
  assert.equal(await page.locator("html").getAttribute("lang"), locale)
  assert.deepEqual(requested, new Set(Object.keys(assets)))
  const select = page.getByRole("combobox")
  const boxes = page.getByRole("checkbox")
  assert.equal(await select.inputValue(), "")
  assert.equal(await select.locator("option").count(), 3)
  assert.equal(await boxes.count(), 2)
  assert.equal(await page.locator("input:checked").count(), 0)
  await checkToolPreview(page, locale, base)
  await select.press("ArrowDown")
  const first = await select.inputValue()
  for (const box of [boxes.first(), boxes.last()]) await box.press("Space")
  await checkToolPreview(page, locale, [...base, ...submit, schedule])
  await select.press("ArrowDown")
  const second = await select.inputValue()
  assert(first && second && first !== second)
  if (await boxes.first().isChecked() && await boxes.last().isChecked()) {
    await checkToolPreview(page, locale, [...base, ...submit, schedule])
    process.exitCode = 16
    throw new Error("Retained choices")
  }

  const notice = page.locator("#workspace-change")
  const cleared = async () => {
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, locale, base)
    assert.equal(await notice.getAttribute("role"), "status")
    assert.match(await notice.innerText(), locale === "en" ? /choose.*again/i : /重新勾选/)
  }
  await cleared()
  const english = locale === "en"
  if (english) {
    await boxes.first().press("Space")
    await checkToolPreview(page, locale, [...base, ...submit])
    await select.press("ArrowUp")
    assert.equal(await select.inputValue(), first)
    await cleared()
  }
  await (english ? boxes.last() : boxes.first()).press("Space")
  await checkToolPreview(page, locale, english ? [...base, schedule] : [...base, ...submit])
  assert.equal((await notice.innerText()).trim(), "")
  const pairs = await page.locator("button[name=decision][value=allow]").evaluate(button =>
    [...new FormData(button.form, button)])
  const fields = Object.fromEntries(pairs)
  assert.equal(pairs.length, 3)
  assert.deepEqual(fields, {
    decision: "allow", membership_id: english ? first : second,
    [english ? "broadcast_scheduling" : "broadcast_submission"]: "1"
  })
  await page.close()
  assert.deepEqual(unexpected, [])
  return fields
}

let browser
try {
  const { pages, assets } = JSON.parse(readFileSync(0, "utf8"))
  browser = await chromium.launch()
  const context = await browser.newContext({ offline: true, serviceWorkers: "block" })
  const choices = {}
  for (const locale of ["en", "zh-CN"]) choices[locale] = await check(context, locale, pages[locale], assets)
  await context.close()
  process.stdout.write(JSON.stringify(choices))
} catch {
  process.exitCode ||= 1
} finally {
  await browser?.close()
}
