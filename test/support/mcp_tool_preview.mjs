import assert from "node:assert/strict"

export async function checkToolPreview(page, locale, expected) {
  const preview = page.locator("details.mcp-tool-preview")
  const summary = preview.locator("summary")
  await summary.waitFor()
  assert(await summary.evaluate(node => node.getBoundingClientRect().height >= 44))
  const title = locale === "en" ? "Tools for this selection" : "按当前选择可调用的工具"
  assert.equal(await summary.innerText(), title + " · " + expected.length)
  if (!await preview.evaluate(node => node.open)) await summary.press("Enter")
  await preview.locator("dl").waitFor()
  assert.deepEqual(await preview.locator("dt:visible").allInnerTexts(), expected)
  const descriptions = await preview.locator("dd:visible").allInnerTexts()
  assert.equal(descriptions.length, expected.length)
  for (const text of descriptions) {
    assert(text.trim() && !/translation missing/i.test(text))
    assert.equal(/\p{Script=Han}/u.test(text), locale === "zh-CN")
  }
  assert.equal(await preview.locator("[name]").count(), 0)
}
