import assert from "node:assert/strict"
import { readFile, mkdir } from "node:fs/promises"
import { join } from "node:path"

const folder = process.env.RELAYMILL_SCREENSHOT_DIR

async function screenshot(page, name) {
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  if (!folder) return
  await mkdir(folder, { recursive: true })
  await page.screenshot({ path: join(folder, name + ".png"), fullPage: true })
}

async function download(page, button) {
  const [file] = await Promise.all([
    page.waitForEvent("download"),
    page.getByRole("button", { name: button, exact: true }).click()
  ])
  assert.match(file.suggestedFilename(), /^contact-report-[0-9a-f]{8}(-part-[12])?\.csv$/)
  const csv = await readFile(await file.path(), "utf8")
  const lines = csv.split("\r\n")
  assert.equal(lines.shift(), "\uFEFFrow,language,created_month_utc,email_count,phone_count,slack_count,feishu_count,wecom_count,dingtalk_count,telegram_count,subscribed_identity_count")
  assert.equal(lines.pop(), "")
  return lines
}

export async function checkContactReport(page, count, locale) {
  page.setDefaultTimeout(12000)
  const chinese = locale === "zh-CN"
  const title = chinese ? "导出脱敏联系人 CSV" : "Export a redacted contact CSV"
  await page.getByRole("link", { name: title }).first().click()
  await page.getByRole("heading", { name: title }).waitFor()
  await page.getByText(chinese ? /全部 502 位/ : /All 125 contacts/).waitFor()
  await screenshot(page, "export-review-" + locale)
  await page.getByRole("button", { name: chinese ? "生成 CSV" : "Prepare CSV" }).click()
  await page.getByRole("status").first().waitFor()
  const ready = page.getByText(chinese ? "可下载" : "Ready to download", { exact: true })
  for (let i = 0; i < 40 && !(await ready.isVisible()); i++) {
    await page.waitForTimeout(250)
    await page.reload()
  }
  await ready.waitFor()
  const path = page.url()
  await page.getByRole("link", { name: chinese ? "查看记录或重新导出" : "Review exports or start again" }).first().click()
  await page.getByRole("link", { name: new RegExp(count + "/" + count) }).click()
  await page.waitForURL(path)
  const rows = await download(page, chinese ? "下载完整 CSV" : "Download full CSV")
  assert.equal(rows.length, count)
  for (const [index, row] of rows.entries()) {
    assert.match(row, /^\d+,(en|zh-CN),\d{4}-\d{2},1,0,0,0,0,0,0,0$/)
    assert.equal(row.split(",")[0], String(index + 1))
    assert.equal(row.split(",")[1], locale)
  }
  if (chinese) {
    await page.getByText("按批次下载").click()
    const first = await download(page, "下载第 1 至 500 行")
    const second = await download(page, "下载第 501 至 502 行")
    assert.deepEqual([...first, ...second], rows)
  }
  await screenshot(page, "export-ready-" + locale)
  console.log("PASS Chromium " + locale + " validated " + count + " redacted rows from the retained admin report")
}
