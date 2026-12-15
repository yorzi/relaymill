import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const context = await browser.newContext({ viewport: { width: 360, height: 800 } })
  context.setDefaultTimeout(6000)
  await context.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const page = await context.newPage()
  const enter = (name, role = "button") => page.getByRole(role, { name, exact: true }).press("Enter")
  const fill = (label, value) => page.getByLabel(label, { exact: true }).fill(value)
  const capture = async name => {
    assert.equal(await page.locator("html").getAttribute("lang"), "zh-CN")
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    if (folder) {
      await mkdir(folder, { recursive: true, mode: 0o700 })
      await page.screenshot({ path: join(folder, name + ".png"), fullPage: true })
    }
  }
  await page.goto(origin)
  await fill("Email", "operator@example.test")
  await fill("Password", process.env.RELAYMILL_BROWSER_PASSWORD)
  await enter("Sign in")
  await enter("Contacts", "link")
  await enter("Sample reader", "link")
  await page.locator(".identity-row").filter({ hasText: "reader@example.test" }).getByRole("link", { name: "主题许可" }).press("Enter")
  await page.getByText("当前地址版本尚未记录订阅许可。").waitFor()
  const inputTime = offset => new Date(Date.now() + offset).toISOString().slice(0, 16)
  await fill("主题标识", "product-updates")
  await fill("订阅来源", "试读申请")
  await fill("许可时间（UTC）", inputTime(-7200000))
  await enter("保存订阅许可")
  const add = page.getByRole("button", { name: "加入《产品周报》" })
  await add.waitFor()
  const tracking = page.locator(".tracking-permission")
  await tracking.locator("summary").press("Enter")
  await fill("跟踪许可来源", "独立选项")
  await fill("跟踪许可时间（UTC）", inputTime(-3600000))
  await fill("事件保留截止时间（UTC）", inputTime(86400000))
  await tracking.getByRole("checkbox").press("Space")
  await capture("separate-consent")
  await enter("记录跟踪许可")
  await tracking.getByText(/已记录跟踪许可/).waitFor()

  const reader = await browser.newPage()
  await reader.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const link = new URL("/unsubscribe", origin)
  link.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)
  await reader.goto(link.href)
  await reader.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await reader.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  await reader.close()
  await page.reload()
  await page.getByText("已退订", { exact: true }).waitFor()
  await tracking.getByText(/当前主题状态禁止跟踪/).waitFor()
  assert.equal(await add.count(), 0)
  await tracking.locator("summary").press("Enter")
  await capture("withdrawn")
  await enter("撤销跟踪许可")
  await tracking.getByText(/未开启/).waitFor()
  await page.getByText("已退订", { exact: true }).waitFor()
  assert.equal(await add.count(), 0)
  console.log("PASS Chinese 360 px separate consent, anonymous opt-out, blocked tracking and independent revocation")
} finally {
  await browser.close()
}
