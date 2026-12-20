import assert from "node:assert/strict"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 360, height: 780 } })
  page.setDefaultTimeout(7000)
  const errors = []
  page.on("pageerror", error => errors.push(error.message))
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    errors.push("unexpected origin")
    return route.abort()
  })
  const link = name => page.getByRole("link", { name, exact: true })
  const fit = async () => assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  const started = page.locator("#started-broadcasts")
  const check = async (size, results, total) => {
    await started.waitFor()
    assert.equal(await started.locator("li").count(), size)
    assert.doesNotMatch(await started.innerText(), /example\.test|Private|synthetic/)
    assert.equal(await page.locator("main form, main button").count(), 0)
    await fit()
    const target = started.locator('a[href*="results=' + results + '"]').first()
    await target.press("Enter")
    const report = page.locator("#delivery-report details[open]")
    await report.waitFor()
    assert.equal(new URL(page.url()).searchParams.get("results"), results)
    assert.equal(new URL(page.url()).hash, "#delivery-report")
    assert.equal(await report.locator("article").count(), total)
    assert.equal(await report.locator("button").count(), 0)
    await fit()
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await link("Broadcast guide and help").click()
  await started.getByText(/Do not resend/).waitFor()
  const checks = page.locator("#restore-checks")
  assert.equal(await checks.locator("a").count(), 2)
  await checks.getByRole("link", { name: "Check broadcast deliveries" }).press("Enter")
  assert.equal(new URL(page.url()).hash, "#started-broadcasts")
  assert(await started.evaluate(node => node === document.activeElement))
  await link("Older delivery reports").press("Enter")
  await link("Latest delivery reports").waitFor()
  await link("简体中文").press("Enter")
  await started.getByText(/不要重发/).waitFor()
  const query = new URL(page.url()).search
  assert(new URLSearchParams(query).has("deliveries_before"))
  await checks.getByRole("link", { name: "核对广播投递" }).press("Enter")
  assert.equal(new URL(page.url()).search, query)
  assert(await started.evaluate(node => node === document.activeElement))
  await check(1, "unconfirmed", 2)
  await link("Broadcast guide and help").click()
  await page.setViewportSize({ width: 1280, height: 870 })
  await check(10, "awaiting_submission", 1)
  assert.deepEqual(errors, [])
  console.log("PASS paused guide, two languages, keyboard paging and both filtered reports at 360 and 1280 px")
} finally {
  await browser.close()
}
