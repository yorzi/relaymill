import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const chinese = process.argv.includes("--post-send-review-zh")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 360, height: 780 } })
  page.setDefaultTimeout(7000)
  const errors = []
  page.on("pageerror", error => errors.push(error.message))
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const fit = async () => assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)
  const capture = async size => {
    const directory = process.env.RELAYMILL_SCREENSHOT_DIR
    if (!directory) return
    await mkdir(directory, { recursive: true })
    await page.screenshot({ path: join(directory, "review-" + (chinese ? "zh" : "en") + "-" + size + ".png"), fullPage: true })
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: chinese ? "邮件广播" : "Email broadcasts", exact: true }).click()
  await page.getByRole("link", { name: "Studio newsletter" }).click()
  await page.getByText("OpenAI · review-local").waitFor()
  const excluded = chinese ? "尝试前失败 1 人" : "Failed before an attempt was recorded (1)"
  const summary = page.locator("#delivery-summary")
  assert.ok((await summary.innerText()).includes(excluded))
  await summary.getByRole("link", { name: chinese ? "失败 2 人" : "2 failed", exact: true }).waitFor()
  await fit()
  const run = page.getByRole("button", { name: chinese ? "开始 AI 复盘" : "Run AI review" })
  await run.focus()
  await page.keyboard.press("Enter")
  await page.getByRole("heading", { name: chinese ? "AI 建议优先检查" : "AI priorities" }).waitFor()
  assert.equal(await page.locator("ol li").count(), 3)
  assert.match(await page.locator("ol li").last().innerText(), /50.0%/)
  assert.match(await page.locator("tr[data-metric=delivered]").innerText(), /71.4%/)
  assert.ok((await page.locator('[aria-labelledby="outcomes"]').innerText()).includes(excluded))
  assert.match(await page.locator("tr[data-metric=failed]").innerText(), /14\.3%[\s\S]*1 \/ 7[\s\S]*11\.1%[\s\S]*1 \/ 9/)
  assert.doesNotMatch(await page.locator("main").innerText(), /@example|private-path|Private subject/)
  await fit()
  await capture("mobile")
  const history = page.locator("details").first()
  await history.locator("summary").press("Enter")
  await history.getByRole("link", { name: "Workshop notes" }).waitFor()
  assert.ok((await history.innerText()).includes("—"))
  assert.ok((await history.innerText()).includes(excluded))
  await fit()
  await page.setViewportSize({ width: 1100, height: 860 })
  await capture("desktop")
  await page.reload()
  await run.waitFor()
  assert.equal(await page.locator("#advice").count(), 0)
  assert.deepEqual(errors, [])
  console.log("Chromium " + browser.version() + " verified " + (chinese ? "Chinese" : "English") +
    " keyboard review, three historical broadcasts, missing SMTP receipts and refresh without another model request")
} finally {
  await browser.close()
}
