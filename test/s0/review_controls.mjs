import assert from "node:assert/strict"
import { tabTo } from "./broadcast_checks.mjs"

import { mkdtemp, mkdir, writeFile, rm } from "node:fs/promises"
import { tmpdir } from "node:os"
import { join } from "node:path"

// Use full Chromium's page zoom on a static copy of this synthetic review.
// No cookies, form data, scripts or subresource requests enter the new profile.
async function checkNativeZoom(page) {
  const snapshot = await page.evaluate(() => {
    const review = document.querySelector(".approval-review").cloneNode(true)
    for (const el of review.querySelectorAll("script, style, iframe, object, embed, input[type=hidden]")) el.remove()
    for (const el of [review, ...review.querySelectorAll("*")]) {
      for (const attr of [...el.attributes]) {
        if (!/^(id|class|role|type|open|disabled|autofocus|checked|required|lang|data-review-status)$/.test(attr.name)) {
          el.removeAttribute(attr.name)
        }
      }
      if (el.matches("a")) el.setAttribute("href", "#")
    }
    const styles = Array.from(document.styleSheets, sheet => Array.from(sheet.cssRules, r => r.cssText).join("\n")).join("\n")
    return { review: review.outerHTML, styles, language: document.documentElement.lang }
  })
  const root = await mkdtemp(join(tmpdir(), "review-zoom-"))
  try {
    await mkdir(join(root, "Default"))
    const level = Math.log(2) / Math.log(1.2)
    await writeFile(join(root, "Default", "Preferences"), JSON.stringify({
      partition: { default_zoom_level: { x: level } }, profile: { default_zoom_level: level }
    }))
    const context = await page.context().browser().browserType().launchPersistentContext(root, {
      channel: "chromium", viewport: null, args: ["--window-size=1440,900", "--disable-background-networking"]
    })
    try {
      const url = "http://127.0.0.1:48922/review"
      await context.route("**/*", route => route.request().url() === url ? route.fulfill({
        contentType: "text/html; charset=utf-8",
        headers: { "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; form-action 'none'", "Cache-Control": "no-store" },
        body: "<!doctype html><body></body>"
      }) : route.abort())
      const preview = context.pages()[0]
      await preview.goto(url)
      await preview.evaluate(({ review, styles, language }) => {
        document.documentElement.lang = language
        document.head.appendChild(document.createElement("style")).textContent = styles
        document.body.innerHTML = review
      }, snapshot)
      const result = await preview.evaluate(() => {
        const selectors = ".approval-review, dialog[open], .review-actions, button, [data-review-status]"
        return [devicePixelRatio, outerWidth, innerWidth, document.documentElement.scrollWidth <= innerWidth,
          Array.from(document.querySelectorAll(selectors)).every(el => el.scrollWidth <= el.clientWidth + 1)]
      })
      assert.deepEqual(result, [2, 1440, 720, true, true], "Native 200% review layout")
      console.error("PASS native 200% review layout on an isolated static copy")
    } finally {
      await context.close()
    }
  } finally {
    await rm(root, { recursive: true, force: true })
  }
}

// Text enlargement and half-width reflow exercise separate failure modes.
// Neither changes the browser's native page zoom.
async function checkLayout(page) {
  const original = page.viewportSize()
  const html = page.locator("html")
  const size = await html.evaluate(el => el.style.fontSize)
  await page.evaluate(() => document.fonts.ready)
  if (process.env.RELAYMILL_TEST_ZOOM === "1") await checkNativeZoom(page)
  try {
    for (const [width, height] of [[360, 640], [768, 1024], [1440, 900], [720, 450]]) {
      await page.setViewportSize({ width, height })
      let normal
      for (const scale of width === 720 ? [1] : [1, 2]) {
        const fits = await html.evaluate((root, scale) => {
          root.style.fontSize = 100 * scale + "%"
          if (root.scrollWidth > innerWidth) return false
          if (innerWidth === 360 && scale === 2 && root.scrollHeight <= innerHeight) return false
          const review = root.querySelector(".approval-review")
          const controls = review.querySelectorAll("button, [data-review-status], a[autofocus]")
          return Array.from(controls).every(el => {
            if (!el.getClientRects().length) return true
            const bounds = el.getBoundingClientRect()
            return bounds.left >= 6 && bounds.right <= innerWidth - 6 &&
              (el.matches("[data-review-status]") || bounds.height >= 44) &&
              el.scrollWidth <= el.clientWidth + 1 && el.scrollHeight <= el.clientHeight + 1
          })
        }, scale)
        assert.ok(fits, "Review layout at " + width + "px, text " + scale * 100 + "%")
        const pixels = await page.locator(".approval-review").evaluate(el => parseFloat(getComputedStyle(el).fontSize))
        if (scale === 1) normal = pixels
        else assert.equal(pixels, normal * 2)
      }
    }
  } finally {
    await html.evaluate((el, original) => { el.style.fontSize = original }, size)
    await page.setViewportSize(original)
  }
}

async function checkFocus(locator) {
  assert.ok(await locator.evaluate(el => {
    const css = getComputedStyle(el)
    return el === document.activeElement && el.matches(":focus-visible") &&
      css.outlineStyle === "solid" && parseFloat(css.outlineWidth) >= 3 && parseFloat(css.outlineOffset) >= 3
  }), "Expected a visible keyboard focus ring")
}

async function checkButton(button, kind) {
  await checkFocus(button)
  assert.ok(await button.evaluate((el, kind) => {
    const css = getComputedStyle(el)
    const white = "rgb(255, 255, 255)"
    return el.matches("button.review-" + kind + ":enabled") && el.type === "submit" &&
      el.form.method === "post" && css.color !== css.backgroundColor &&
      (kind === "primary" ? css.color === white : css.backgroundColor === white && css.color === css.borderColor)
  }, kind), "Expected a " + kind + " submit button")
}

export async function checkReviewStatus(page, status) {
  const badge = page.locator(".approval-review [role=status][data-review-status]")
  await badge.waitFor()
  assert.equal(await badge.getAttribute("data-review-status"), status)
  assert.ok(await badge.evaluate(el => {
    const css = getComputedStyle(el)
    return el.innerText.trim() && !/translation missing/i.test(el.innerText) &&
      css.color === css.borderInlineStartColor && parseInt(css.fontWeight) >= 600
  }), "Expected a visible approval state")
}

export async function checkApprovalReview(page) {
  await checkReviewStatus(page, "pending")
  await checkLayout(page)
  const actions = page.locator(".approval-review .review-actions")
  const approve = actions.getByRole("button", { name: /^Approve\b|^批准/ })
  const reject = actions.getByRole("button", { name: /^Reject\b|^拒绝|^驳回/ })
  await tabTo(page, approve)
  await checkButton(approve, "primary")
  await page.keyboard.press("Tab")
  await checkButton(reject, "danger")
  await page.keyboard.press("Shift+Tab")
  await checkFocus(approve)
}

export async function checkScheduleReview(page) {
  const dialog = page.locator(".schedule-review dialog[open]")
  const cancel = dialog.locator("a[autofocus]")
  await cancel.waitFor()
  assert.ok(await cancel.evaluate(el => el === document.activeElement && el.hasAttribute("href") &&
    getComputedStyle(el).textDecorationLine.includes("underline")), "Expected focus on the cancel link")
  await checkLayout(page)
  await page.keyboard.press("Tab")
  await page.keyboard.press("Shift+Tab")
  await checkFocus(cancel)
  await page.keyboard.press("Tab")
  const elapsed = dialog.locator("input[name=confirm_elapsed]")
  if (await elapsed.count()) {
    await checkFocus(elapsed)
    assert.ok(await elapsed.evaluate(el => el.required && !el.checked))
    await page.keyboard.press("Tab")
  }
  await checkButton(dialog.getByRole("button"), "primary")
}
