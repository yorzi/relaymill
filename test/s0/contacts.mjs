import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
const chinese = process.argv[2] === "--contacts-zh"
const text = (en, zh) => chinese ? zh : en
const language = text("en", "zh-CN")
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: chinese ? 360 : 1280, height: 820 } })
  page.setDefaultTimeout(6000)
  async function checkLayout(stage) {
    assert.equal(await page.locator("html").getAttribute("lang"), language)
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth))
    if (folder) {
      await mkdir(folder, { recursive: true, mode: 0o700 })
      await page.screenshot({ path: join(folder, stage + "-" + language + ".png"), fullPage: true })
    }
  }
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  if (chinese) await page.getByRole("button", { name: "简体中文", exact: true }).press("Enter")
  await page.getByRole("link", { name: text("Contacts", "联系人"), exact: true }).click()
  await page.getByLabel(text("Contact name (optional)", "联系人姓名（选填）")).fill("Synthetic contact")
  assert.equal(await page.locator(".order-lookup").count(), 0)
  await page.getByLabel(text("Channel", "通道"), { exact: true }).selectOption("feishu")
  await page.getByLabel(text("Channel address or ID", "通道地址或账号 ID")).fill("member-42")
  await page.getByRole("button", { name: text("Create contact", "创建联系人") }).click()
  await page.getByRole("heading", { name: "Synthetic contact" }).waitFor()
  const detail = page.url()
  assert.equal(await page.locator(".order-lookup").count(), 0)

  for (const [channel, address, expected] of [
    ["email", "First@Example.TEST", "first@example.test"],
    ["slack", "U123", "U123"],
  ]) {
    await page.getByLabel(text("Channel", "通道"), { exact: true }).selectOption(channel)
    await page.getByLabel(text("Channel address or ID", "通道地址或账号 ID")).fill(address)
    await page.getByRole("button", { name: text("Add channel identity", "添加通道身份") }).click()
    await page.getByText(expected, { exact: true }).waitFor()
  }

  await page.getByRole("link", { name: text("Contacts", "联系人"), exact: true }).click()
  await page.getByRole("link", { name: "Synthetic contact" }).waitFor()
  await checkLayout("directory")
  const lookup = page.getByRole("search")
  const address = lookup.getByRole("textbox")
  const requests = []
  page.on("request", request => {
    if (request.isNavigationRequest()) requests.push([request.method(), request.url()])
  })
  await lookup.getByRole("combobox").selectOption("slack")
  await address.fill("u123")
  await address.press("Enter")
  await page.locator("#lookup-result").waitFor()
  assert.equal(await address.inputValue(), "")
  assert.equal(await lookup.getByRole("combobox").inputValue(), "slack")
  assert(await address.evaluate(field => document.activeElement === field))
  await checkLayout("lookup-miss")
  await address.fill("U123")
  await lookup.getByRole("button").press("Enter")
  await page.getByRole("heading", { name: "Synthetic contact" }).waitFor()
  const match = page.locator(".identity-row:target")
  assert.equal(await match.locator("dd").textContent(), "U123")
  assert.equal(page.url().split("#")[0], detail)
  assert.equal(requests.filter(([method, url]) => method === "POST" && url.endsWith("/contacts/lookup")).length, 2)
  assert(requests.every(([, url]) => !url.toLowerCase().includes("u123") && !new URL(url).search))
  await checkLayout("lookup-hit")
  console.log("PASS " + language + " keyboard lookup, no query string, focus on miss and exact identity on match")
  assert.deepEqual(await page.locator("dd").allTextContents(), ["member-42", "first@example.test", "U123"])
  const edit = page.getByRole("link", { name: text("Edit contact", "编辑联系人"), exact: true })
  const tags = page.getByRole("textbox", { name: text("Tags", "标签"), exact: true })
  await edit.press("Enter")
  await tags.fill("Studio, weekly\n试读\n试读")
  await page.getByLabel(text("Language", "语言")).selectOption("zh-CN")
  await page.getByLabel(text("Contact name (optional)", "联系人姓名（选填）")).fill("Rowan Chen")
  await checkLayout("edit")
  await page.getByRole("button", { name: text("Save changes", "保存修改") }).press("Enter")
  await page.getByRole("status").waitFor()
  await page.getByRole("heading", { name: "Rowan Chen" }).waitFor()
  assert.equal(page.url(), detail)
  assert.deepEqual(await page.locator(".contact-tags li").allTextContents(), ["Studio, weekly", "试读"])
  await checkLayout("profile")
  await edit.press("Enter")
  assert.equal(await tags.inputValue(), "Studio, weekly\n试读")
  await tags.fill("Discard")
  await page.getByRole("link", { name: text("Cancel", "取消") }).press("Enter")
  await edit.waitFor()
  assert.deepEqual(await page.locator(".contact-tags li").allTextContents(), ["Studio, weekly", "试读"])
  assert.deepEqual(await page.locator("dd").allTextContents(), ["member-42", "first@example.test", "U123"])
  console.log("PASS Chromium " + browser.version() + " " + language + " keyboard save, cancel, three channel identities")
} finally {
  await browser.close()
}
