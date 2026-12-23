import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"

const origin = "https://localhost"
const titles = {
  en: { submit: "IDs for MCP review submission", schedule: "IDs for MCP scheduling" },
  "zh-CN": { submit: "MCP 提审所需编号", schedule: "MCP 排期所需编号" }
}

async function check(context, assets, locale, operation, markup) {
  const page = await context.newPage()
  page.setDefaultTimeout(6000)
  const requested = new Set()
  const errors = []
  page.on("pageerror", () => errors.push("script"))
  await page.route("**/*", route => {
    const request = route.request()
    const url = new URL(request.url())
    if (request.method() === "GET" && url.origin === origin && !url.search) {
      if (url.pathname === "/reference") return route.fulfill({ contentType: "text/html; charset=utf-8", body: markup })
      if (Object.hasOwn(assets, url.pathname)) {
        requested.add(url.pathname)
        const contentType = url.pathname.endsWith(".js") ? "text/javascript" : "text/css"
        return route.fulfill({ contentType, body: assets[url.pathname] })
      }
    }
    errors.push("unexpected request")
    return route.abort()
  })
  await page.goto(origin + "/reference")
  assert.equal(await page.locator("html").getAttribute("lang"), locale)
  assert.deepEqual(requested, new Set(Object.keys(assets)))
  const panel = page.locator("#mcp-broadcast-reference")
  assert.equal(await panel.getAttribute("data-operation"), operation)
  const title = panel.locator("summary")
  assert.equal(await title.innerText(), titles[locale][operation])
  const ids = panel.locator('code[dir="ltr"]')
  assert(await ids.isHidden())
  await title.press("Enter")
  await ids.waitFor()
  const values = JSON.parse(await ids.innerText())
  const keys = ["workspace_id", "broadcast_id"]
  if (operation === "schedule") keys.push("approval_id")
  assert.deepEqual(Object.keys(values), keys)
  const numbers = Object.values(values)
  assert(numbers.every(value => Number.isSafeInteger(value) && value > 0))
  assert.equal(new Set(numbers).size, keys.length)
  assert(await panel.locator("[data-require-confirmation]").isVisible())
  const fits = () => page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)
  assert(await fits())
  if (operation === "submit") {
    const notice = page.locator("#mcp-save-first")
    assert(await notice.isHidden())
    await page.locator("#broadcast_subject").fill("Unsaved change")
    await notice.waitFor()
    assert(await panel.isHidden())
    assert(await fits())
    await page.reload()
    await panel.waitFor()
    assert(await notice.isHidden() && await ids.isHidden())
  }
  await page.close()
  assert.deepEqual(errors, [])
  return values
}

let browser
try {
  const { pages, assets } = JSON.parse(readFileSync(0, "utf8"))
  assert.equal(Object.keys(assets).length, 2)
  browser = await chromium.launch()
  const context = await browser.newContext({ offline: true, serviceWorkers: "block", viewport: { width: 320, height: 700 } })
  for (const locale of ["en", "zh-CN"]) {
    const submission = await check(context, assets, locale, "submit", pages[locale].submit)
    const { approval_id, ...schedule } = await check(context, assets, locale, "schedule", pages[locale].schedule)
    assert.deepEqual(submission, schedule)
    assert(approval_id)
  }
  await context.close()
  process.stdout.write("verified")
} catch {
  process.exitCode = 1
} finally {
  await browser?.close()
}
