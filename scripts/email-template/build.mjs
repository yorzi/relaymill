import { readFile, writeFile } from "node:fs/promises"
import mjml2html from "mjml"

const template = new URL("../../app/email_templates/studio_letter.mjml", import.meta.url)
const compiled = new URL("studio_letter.html", template)
const source = await readFile(template, "utf8")
const { html } = await mjml2html(source, { validationLevel: "strict", fonts: {} })
await writeFile(compiled, html.trimEnd().replace(/[ \t]+$/gm, "") + "\n")
