import assert from "node:assert/strict"
import { chromium, devices } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const passphrase = process.env.RELAYMILL_BROWSER_PASSWORD
assert.equal(new URL(origin).hostname, "127.0.0.1")
assert.ok(passphrase, "The browser runner supplies a disposable operator credential")

// Stimulus 3 connects every registration through its router's module map. Observe
// that specific operation even when the library silently replaces an identifier.
// Runs in the browser test context before either unmodified bundle executes.
function observeRegistrations() {
  const registrations = []
  const originalSet = Map.prototype.set
  Map.prototype.set = function (identifier, value) {
    if (typeof identifier === "string" && value?.definition?.identifier === identifier &&
        value.application?.router?.modulesByIdentifier === this) {
      registrations.push(identifier)
    }
    return originalSet.call(this, identifier, value)
  }
  window.relaymillBrowserCheck = { registrations }
}

async function checkRuntime(page, side) {
  const info = await page.evaluate(() => ({
    modules: [...window.relaymillBrowserCheck.registrations],
    scripts: [...document.scripts].filter(s => s.src).map(s => new URL(s.src).pathname),
    importMaps: document.querySelectorAll('script[type="importmap"]').length,
  }))
  const admin = side === "admin"
  assert.equal(info.importMaps, 0, side + " loaded an import map")
  assert.equal(info.modules.length, new Set(info.modules).size, side + " registered a Stimulus identifier twice")
  assert.equal(info.modules.includes("raa-menu"), admin)
  assert.equal(info.scripts.filter(s => /\/rails_ai_admin[-.]/.test(s)).length, +admin)
  assert.equal(info.scripts.filter(s => /\/vite(?:-[^/]+)?\/assets\/application[-.]/.test(s)).length, +!admin)
  if (admin) {
    assert.ok(info.modules.every(id => id.startsWith("raa-") || id === "rails-tool-views"), "workspace module on admin")
  } else {
    const identifier = await page.locator("#connection-details").evaluate(el =>
      el.closest("[data-controller]").dataset.controller)
    assert.ok(info.modules.includes(identifier), "workspace controller did not register")
    assert.ok(info.modules.every(id => !id.startsWith("raa-")), "admin module on workspace")
  }
  return info.modules.length
}

// Assert one DOM state transition per physical action. Merely checking its
// final value would allow an odd number of duplicate event handlers to pass.
async function checkToggle(page, button, attribute, selector, touch) {
  const target = page.locator(selector)
  await button.waitFor({ state: "visible" })
  await target.evaluate((el, name) => {
    const observer = new MutationObserver(records => { el.s0Mutations += records.length })
    el.s0Mutations = 0
    observer.observe(el, { attributes: true, attributeFilter: [name] })
  }, attribute)
  const initial = await target.getAttribute(attribute)
  for (const expected of [1, 2]) {
    if (touch) await button.tap()
    else await button.click()
    await page.evaluate(() => new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve))))
    const mutations = await target.evaluate(el => el.s0Mutations)
    assert.equal(mutations, expected, selector + " did not transition exactly once per action")
    assert.equal((await target.getAttribute(attribute)) === initial, expected === 2)
  }
}

async function navigate(page, linkName, path, touch) {
  const link = page.getByRole("link", { name: linkName, exact: true })
  await Promise.all([
    page.waitForURL(url => url.pathname.replace(/\/$/, "") === path.replace(/\/$/, ""), { waitUntil: "load" }),
    touch ? link.tap() : link.click(),
  ])
}

async function exercise(browser, label, options, touch) {
  const context = await browser.newContext({ ...options, baseURL: origin, serviceWorkers: "block" })
  try {
    await context.addInitScript(observeRegistrations)
    const issues = []
    await context.route("**/*", async route => {
      if (new URL(route.request().url()).origin === origin) return route.continue()
      issues.push("Off-origin request from the local host")
      await route.abort()
    })
    const page = await context.newPage()
    page.setDefaultTimeout(8000)
    page.on("console", msg => {
      if (msg.type() === "error" || (msg.type() === "warning" && /stimulus|register|turbo/i.test(msg.text())))
        issues.push("console: " + msg.text())
    })
    page.on("pageerror", error => issues.push("page: " + error.message))
    page.on("response", response => {
      if (response.status() >= 400) issues.push(response.status() + " " + new URL(response.url()).pathname)
    })
    page.on("requestfailed", req => issues.push("failed " + new URL(req.url()).pathname + " " + req.failure()?.errorText))

    await page.goto("/admin")
    await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
    await page.locator("input[name=password]").fill(passphrase)
    await page.getByRole("button", { name: "Sign in" }).click()
    await page.locator("nav.raa-menu-collapsible").waitFor()
    await navigate(page, "Workspace", "/", touch)
    let workspaceModules
    let adminModules
    for (let cycle = 0; cycle < 3; cycle++) {
      const workspaceButton = page.getByRole("button", { name: /connection details/i })
      await checkToggle(page, workspaceButton, "hidden", "#connection-details", touch)
      workspaceModules = await checkRuntime(page, "workspace")
      await navigate(page, "Administration", "/admin", touch)
      await page.locator("nav.raa-menu-collapsible").waitFor()
      adminModules = await checkRuntime(page, "admin")
      if (!touch) {
        // Exercise the engine's visible wide-screen navigation with Turbo active.
        // A document reload would discard this observer and fail the check.
        await page.evaluate(() => {
          window.relaymillBrowserCheck.overviewVisit = 0
          document.addEventListener("turbo:load", () => window.relaymillBrowserCheck.overviewVisit++)
        })
        await page.getByRole("link", { name: "Overview", exact: true }).click()
        await page.waitForFunction(() => window.relaymillBrowserCheck.overviewVisit === 1)
        await page.locator("nav.raa-menu-collapsible").waitFor()
        await checkRuntime(page, "admin")
      }
      // The engine makes its menu toggle visible only at <=768px. Navigate at
      // desktop size and resize the desktop window to operate its real control.
      if (!touch) await page.setViewportSize({ width: 760, height: options.viewport.height })
      await checkToggle(page, page.locator("[data-raa-menu-target=toggle]"), "aria-expanded",
        "[data-raa-menu-target=toggle]", touch)
      if (!touch) await page.setViewportSize(options.viewport)
      await navigate(page, "Workspace", "/", touch)
      await page.locator("#connection-details").waitFor({ state: "attached" })
    }
    await checkRuntime(page, "workspace")
    assert.deepEqual(issues, [], "Browser reported navigation, script or resource errors")
    console.log(`${label} ${options.viewport.width}x${options.viewport.height}: 3 round trips, 12 single-action transitions, ${workspaceModules}/${adminModules} workspace/admin registrations per visit, 0 browser or resource errors`)
  } finally {
    await context.close()
  }
}

const browser = await chromium.launch()
try {
  console.log("Chromium " + browser.version())
  await exercise(browser, "Desktop", { viewport: { width: 1440, height: 900 } }, false)
  await exercise(browser, "Android touch emulation", devices["Pixel 7"], true)
} finally {
  await browser.close()
}
