import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { text } from "node:stream/consumers"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
const chinese = process.argv.includes("--password-recovery-zh")
const label = (en, zh) => chinese ? zh : en
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()

async function visit(width) {
  const page = await browser.newPage({ viewport: { width, height: 844 } })
  page.setDefaultTimeout(8000)
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  return page
}

async function checkEntry(page, stage, locale) {
  assert.equal(await page.locator("html").getAttribute("lang"), locale)
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.equal(await page.locator("main input:not([type=hidden],[type=submit])").evaluateAll(inputs =>
    inputs.every(input => input.value === "")), true)
  if (folder) {
    await mkdir(folder, { recursive: true })
    await page.screenshot({ path: join(folder, stage + "-" + locale + ".png"), fullPage: true })
  }
}

async function signIn(page, password, zh = false) {
  await page.getByLabel(zh ? "邮箱" : "Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel(zh ? "密码" : "Password", { exact: true }).fill(password)
  await page.getByRole("button", { name: zh ? "登录" : "Sign in", exact: true }).click()
  await page.getByRole("button", { name: zh ? "退出登录" : "Sign out" }).waitFor()
}

try {
  const desktop = await visit(1280)
  await checkEntry(desktop, "desktop", "en")
  await signIn(desktop, process.env.RELAYMILL_BROWSER_PASSWORD)
  if (chinese) {
    await desktop.getByRole("button", { name: "简体中文", exact: true }).press("Enter")
    await desktop.getByRole("button", { name: "退出登录" }).waitFor()
  }
  const width = chinese ? 320 : 390
  const phone = await visit(width)
  const locale = label("en", "zh-CN")
  const link = name => phone.getByRole("link", { name, exact: true }).press("Enter")
  const heading = name => phone.getByRole("heading", { name, exact: true }).waitFor()
  if (chinese) await link("简体中文")
  await heading(label("Sign in", "登录"))
  await checkEntry(phone, "sign-in", locale)
  await link(label("Forgot your password?", "忘记密码？"))
  await heading(label("Reset your password", "重置密码"))
  await checkEntry(phone, "request", locale)
  await phone.getByLabel(label("Email", "邮箱"), { exact: true }).fill("operator@example.test")
  await phone.getByRole("button", { name: label("Request a reset code", "申请重置码") }).press("Enter")
  await heading(label("Choose a new password", "设置新密码"))
  assert.equal(phone.url(), origin + "/password/edit" + label("", "?locale=zh-CN"))
  await checkEntry(phone, "reset", locale)

  // The synthetic SMTP fixture hands off the message in memory.
  const code = (await text(process.stdin)).trim()
  assert(code.length > 0)
  const password = randomBytes(24).toString("hex")
  await phone.getByLabel(label("Reset code", "重置码"), { exact: true }).fill(code)
  await phone.getByLabel(label("New password (12 characters minimum)", "新密码（至少 12 个字符）")).fill(password)
  await phone.getByLabel(label("Confirm new password", "确认新密码")).fill(password)
  await phone.getByRole("button", { name: label("Change password", "修改密码") }).press("Enter")
  await phone.getByRole("status").filter({ hasText: label("Your password has been changed", "密码已修改") }).waitFor()
  assert.equal(phone.url(), origin + "/session/new" + label("", "?locale=zh-CN"))
  await checkEntry(phone, "changed", locale)
  await desktop.reload()
  await desktop.getByRole("button", { name: "Sign in" }).waitFor()
  await signIn(phone, password, chinese)
  await phone.getByRole("link", { name: label("Contacts", "联系人"), exact: true }).waitFor()
  console.log("PASS " + locale + " operator recovered at " + width + "px via local TLS SMTP and signed in again. Desktop sign-in ended.")
} finally {
  await browser.close()
}
