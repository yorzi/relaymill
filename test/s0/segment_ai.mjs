import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const zh = process.argv.includes("--segment-ai-zh")
const text = (en, cn) => zh ? cn : en
const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1250, height: 900 } })
  page.setDefaultTimeout(6000)
  const errors = [], writes = []
  page.on("pageerror", error => errors.push(error.message))
  page.on("request", request => {
    if (request.method() === "POST" && request.url().endsWith("/segments")) writes.push(request.postDataJSON())
  })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: text("Segments", "联系人分群") }).click()
  const assistant = page.locator(".segment-assistant")
  const action = (en, cn) => assistant.getByRole("button", { name: text(en, cn), exact: true }).click()
  const review = assistant.locator('[data-segments-target="review"]')
  const rules = page.locator(".segment-rule")
  const initial = rules.first().getByLabel(text("Value", "值"), { exact: true })
  const name = page.getByLabel(text("Segment name", "分群名称"))
  const draft = text("Subscribers on Pro", "订阅邮件的专业版读者")
  const brief = assistant.locator("textarea")
  await name.fill(draft)
  await initial.fill("fr")
  await page.locator(".audience-warning").waitFor()
  assert.match(await assistant.textContent(), zh ? /Anthropic/ : /OpenAI/)
  await brief.fill(await brief.getAttribute("placeholder"))
  const request = async () => {
    await action("Suggest conditions", "生成分群建议")
    await review.getByText(text("2 contacts", "2 人"), { exact: true }).waitFor()
    assert.match(await review.textContent(), /plan.*"pro"/)
    assert.match(await review.textContent(), /"team"/)
    assert.doesNotMatch(await review.textContent(), /Sample|@example/)
    assert.equal(await rules.count(), 1)
    assert.equal(await initial.inputValue(), "fr")
    assert.equal(await name.inputValue(), draft)
  }
  await request()
  await action("Discard suggestion", "放弃建议")
  assert.ok(await review.isHidden())
  await request()
  const capture = async file => {
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    const dir = process.env.RELAYMILL_SCREENSHOT_DIR
    if (!dir) return
    await mkdir(dir, { recursive: true })
    await assistant.screenshot({ path: join(dir, file) })
  }
  await capture("review-desktop.png")
  await page.setViewportSize({ width: 360, height: 700 })
  await capture("review-mobile.png")
  const apply = async () => {
    await action("Use these conditions", "采用这些条件")
    await page.locator(".segment-matches").getByText(text("2 contacts", "2 人"), { exact: true }).waitFor()
    assert.equal(await rules.count(), 4)
    assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder", "Sample Birch"])
  }
  await apply()
  await action("Undo replacement", "撤回替换")
  await page.locator(".audience-warning").waitFor()
  await request()
  await apply()
  await rules.last().getByRole("button", { name: text("Remove", "移除"), exact: true }).click()
  await page.getByText(text("1 contact", "1 人"), { exact: true }).waitFor()
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.equal(await name.inputValue(), draft)
  assert.equal(writes.length, 0)
  await page.getByRole("button", { name: text("Save segment", "保存分群") }).click()
  await page.getByRole("heading", { name: draft }).waitFor()
  assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder"])
  assert.deepEqual(writes, [{ segment: { name: draft, predicate: { op: "AND", rules: [
    { field: "contacts.locale", operator: "eq", value: text("en", "zh-CN") },
    { field: "channel.email.active", operator: "eq", value: true },
    { op: "OR", rules: [{ field: "custom.plan", operator: "eq", value: "pro" }] }
  ] } } }])
  assert.deepEqual(errors, [])
  console.log("Chromium " + browser.version() + text(" en", " zh-CN") + " checked suggestion, discard, undo and explicit save after editing two matches to one at 360px")
} finally {
  await browser.close()
}
