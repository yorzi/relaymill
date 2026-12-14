import { spawnSync } from "node:child_process"
import { readFileSync, statSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dkimVerify } from "mailauth/lib/dkim/verify"

const limit = 10 * 1024 * 1024
const checker = fileURLToPath(new URL("../../bin/check-one-click-headers", import.meta.url))

async function verify(domain, selector, host, publicRecord) {
  const file = statSync(publicRecord)
  if (!file.isFile() || file.size > 16384) return false
  const record = readFileSync(publicRecord, "utf8").trim()
  if (!/^[\x20-\x7e]+$/.test(record) || !/(?:^|;)\s*p\s*=\s*[^;\s]/.test(record)) return false

  const chunks = []
  let length = 0
  for await (const chunk of process.stdin) {
    length += chunk.length
    if (length > limit) return false
    chunks.push(chunk)
  }
  const message = Buffer.concat(chunks)
  const end = message.indexOf("\r\n\r\n")
  if (end < 0 || end + 4 > 128 * 1024) return false
  // Keep the existing header check and the independent verifier on the
  // same input. Never forward message fields or a parser error to the log.
  const headers = spawnSync("ruby", [checker, domain, selector, host], {
    input: message.subarray(0, end + 4), timeout: 10000
  })
  if (headers.status !== 0) return false

  const expected = (selector + "._domainkey." + domain).toLowerCase()
  const { results } = await dkimVerify(message, {
    strict: true,
    resolver: async (name, type) => type === "TXT" && name.toLowerCase() === expected ? [[record]] : []
  })
  const selected = results.filter(row => row.signingDomain?.toLowerCase() === domain.toLowerCase()
    && row.selector?.toLowerCase() === selector.toLowerCase())
  if (selected.length !== 1) return false
  const signature = selected[0]
  if (signature.status.result !== "pass" || signature.status.testing || !signature.signatureTimeValid
    || signature.canonBodyLengthLimited !== false) return false
  const signed = signature.signingHeaders.headers.map(field => field.split(":", 1)[0].toLowerCase())
  return ["from", "list-unsubscribe", "list-unsubscribe-post"].every(name => signed.includes(name))
}

if (process.argv.length !== 6) {
  console.error("Usage: node verify.mjs DOMAIN SELECTOR UNSUBSCRIBE_HOST PUBLIC_TXT_FILE < original.eml")
  process.exitCode = 2
} else {
  const passed = await verify(...process.argv.slice(2)).catch(() => false)
  if (passed) {
    console.log("DKIM signature, full body hash and one-click fields verified with the supplied public key.")
  } else {
    console.error("Verification incomplete. Check the original message, selected signature and trusted public record.")
    process.exitCode = 1
  }
}
