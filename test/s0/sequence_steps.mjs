import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const zh = process.argv.includes("--steps-zh")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 360, height: 640 } })
  page.setDefaultTimeout(6000)
  const errors = []
  page.on("pageerror", error => errors.push(error.message))
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const fit = async () => assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  const capture = async label => {
    await fit()
    const dir = process.env.RELAYMILL_SCREENSHOT_DIR
    if (!dir) return
    await mkdir(dir, { recursive: true })
    await page.screenshot({ path: join(dir, "steps-" + label + ".png"), fullPage: true })
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: zh ? "邮件序列" : "Email sequences", exact: true }).click()
  await page.getByRole("link", { name: "Field guide" }).click()
  const held = page.locator("article:has([data-state=unknown])")
  const retry = page.locator(".retry-delivery")
  await retry.waitFor()
  assert.equal(await retry.count(), 1)
  assert.match(await held.innerText(), zh ? /受理待核/ : /Acceptance unconfirmed/)
  assert.match(await held.innerText(), zh ? /等待前步核实 · 尚未发送/ : /Waiting for confirmation of the previous step/)
  assert.equal(await held.locator(".retry-delivery").count(), 0)
  await held.locator("summary").press("Enter")
  assert.match(await held.locator(".step-attempt").innerText(), zh ? /原始响应/ : /Original response/)
  await capture("mobile")
  const confirm = retry.getByRole("checkbox")
  assert.equal(await confirm.isChecked(), false)
  assert.equal(await confirm.evaluate(input => input.checkValidity()), false)
  await confirm.press("Space")
  await retry.getByRole("button").press("Enter")
  const accepted = page.locator("[data-state=provider_accepted]")
  await accepted.waitFor()
  await page.getByRole("status").filter({ hasText: zh ? "已记录一次新尝试" : "One new attempt recorded" }).waitFor()
  assert.match(await accepted.innerText(), zh ? /服务商已受理/ : /Accepted by provider/)
  assert.equal(await page.locator("[data-state=delivered]").count(), 0)
  assert.equal(await page.locator("[data-state=scheduled]").count(), 1)
  await accepted.locator("summary").press("Enter")
  assert.equal(await accepted.locator(".step-attempt").count(), 2)
  assert.match(await accepted.innerText(), zh ? /授权重试/ : /authorized by user/)
  assert.equal(await retry.count(), 0)
  assert.equal(await held.count(), 1)
  await fit()
  await page.setViewportSize({ width: 1100, height: 850 })
  await capture("desktop")
  await page.reload()
  await accepted.waitFor()
  assert.equal(await retry.count(), 0)
  assert.deepEqual(errors, [])
  console.log("Chromium " + browser.version() + " " + (zh ? "zh-CN" : "en") +
    " isolated unknown, pending second step, one confirmed retry with history, accepted without delivery receipt")
} finally {
  await browser.close()
}
