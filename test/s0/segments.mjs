import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const zh = process.argv.includes("--segments-zh")
const text = (en, cn) => zh ? cn : en
const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
async function capture(page, file) {
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (!dir) return
  await mkdir(dir, { recursive: true })
  await page.screenshot({ path: join(dir, file), fullPage: true })
}

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1250, height: 860 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: text("Segments", "联系人分群") }).click()
  await page.getByText(text("4 contacts", "4 人"), { exact: true }).waitFor()
  const name = text("Active paid readers", "已订阅的付费读者")
  const field = text("Field", "字段")
  const value = text("Value", "值")
  const locale = page.locator(".segment-rule").first()
  await locale.getByLabel(value, { exact: true }).fill("zh-CN")
  await page.getByText(text("No contacts match", "暂无匹配的联系人"), { exact: true }).waitFor()
  assert.ok(await page.locator(".audience-warning").isVisible())
  await locale.getByLabel(text("Operator", "运算符")).selectOption("exists")
  await page.getByText(text("4 contacts", "4 人"), { exact: true }).waitFor()
  assert.ok(await locale.getByLabel(value, { exact: true }).isHidden())
  await locale.getByLabel(text("Operator", "运算符")).selectOption("eq")
  await locale.getByLabel(value, { exact: true }).fill("en")
  await page.getByRole("button", { name: text("Add condition", "添加条件"), exact: true }).click()
  const channel = page.locator(".segment-rule").nth(1)
  await channel.getByLabel(field, { exact: true }).selectOption("channel")
  await page.getByRole("button", { name: text("Add group", "添加条件组"), exact: true }).click()
  const nested = page.locator("fieldset fieldset")
  await nested.getByLabel(text("Match", "匹配方式")).selectOption("OR")
  await nested.getByRole("button", { name: text("Add condition", "添加条件"), exact: true }).click()
  for (const [i, plan] of ["pro", "team"].entries()) {
    const rule = nested.locator(".segment-rule").nth(i)
    await rule.getByLabel(field, { exact: true }).selectOption("custom")
    await rule.getByLabel(text("Attribute key", "属性键名")).fill("plan")
    await rule.getByLabel(value, { exact: true }).fill(plan)
  }
  await page.getByLabel(text("Segment name", "分群名称")).fill(name)
  await page.getByText(text("2 contacts", "2 人"), { exact: true }).waitFor()
  await page.getByRole("button", { name: text("Refresh matches", "刷新人数") }).click()
  await page.getByText(text("2 contacts", "2 人"), { exact: true }).waitFor()
  assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder", "Sample Birch"])
  await capture(page, "builder.png")
  await page.setViewportSize({ width: 360, height: 640 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await page.getByRole("button", { name: text("Save segment", "保存分群") }).click()
  await page.getByRole("heading", { name }).waitFor()
  await page.getByText(text("Match any", "满足任一条件"), { exact: true }).waitFor()
  assert.equal(await page.locator("main").getAttribute("lang"), text("en", "zh-CN"))
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder", "Sample Birch"])
  await capture(page, "saved-mobile.png")
  console.log("Chromium " + browser.version() + text(" en", " zh-CN") + " checked zero, presence, refresh and two saved nested matches at 360px")
} finally {
  await browser.close()
}
