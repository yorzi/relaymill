// Exercise the offline receiver check with loopback SMTP DATA or a synthetic
// MIME message reconstructed from an intercepted SES request.
// The test signer never publishes a key, the signed message or its fields.
import { spawnSync } from "node:child_process"
import { generateKeyPairSync } from "node:crypto"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { fileURLToPath } from "node:url"
import { dkimSign } from "mailauth/lib/dkim/sign"

const command = fileURLToPath(new URL("./verify.mjs", import.meta.url))
const kind = process.argv[2]
const domain = "example.test"
const selector = "synthetic"

async function check() {
  if (!["marketing", "operator"].includes(kind)) return false
  const chunks = []
  let size = 0
  for await (const chunk of process.stdin) {
    size += chunk.length
    if (size > 1024 * 1024) return false
    chunks.push(chunk)
  }
  const original = Buffer.concat(chunks)
  const split = original.indexOf("\r\n\r\n")
  if (split <= 0 || split + 4 >= original.length) return false
  const fields = original.subarray(0, split).toString("latin1")
  if (!/^From: [a-z]+@example\.test\r?$/im.test(fields)) return false
  const marketing = kind === "marketing"
  if (!marketing && /^List-Unsubscribe(?:-Post)?:/im.test(fields)) return false

  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 })
  const { signatures, errors } = await dkimSign(original, {
    canonicalization: "relaxed/relaxed", algorithm: "rsa-sha256",
    headerList: ["from", "to", "subject", "list-unsubscribe", "list-unsubscribe-post"],
    signatureData: [{ signingDomain: domain, selector, privateKey: privateKey.export({type: "pkcs8", format: "pem"}) }]
  })
  if (errors.length || !signatures) return false
  const signed = Buffer.concat([Buffer.from(signatures), original])
  const dir = mkdtempSync(join(tmpdir(), "relaymill-smtp-"))
  try {
    const record = join(dir, "public.txt")
    const key = publicKey.export({type: "spki", format: "der"}).toString("base64")
    writeFileSync(record, "v=DKIM1; k=rsa; p=" + key, { flag: "wx", mode: 0o600 })
    function matches(input, expected) {
      const child = spawnSync(process.execPath, [command, domain, selector, "studio.example.test", record],
        { input, timeout: 10000, encoding: "utf8" })
      return expected
        ? child.status === 0 && child.stderr === "" && child.stdout.includes("full body hash")
        : child.status === 1 && child.stdout === "" && child.stderr.startsWith("Verification incomplete.")
    }
    if (!matches(signed, marketing)) return false
    if (!marketing) return true

    // Keep the same URL shape and valid MIME while changing signed bytes.
    const link = /https:\/\/studio\.example\.test\/unsubscribe\?token=([A-Za-z0-9_-])/i.exec(fields)
    if (!link) return false
    const changed = Buffer.from(signed)
    const offset = Buffer.byteLength(signatures) + link.index + link[0].length - 1
    changed[offset] = changed[offset] === 65 ? 66 : 65
    return matches(changed, false) && matches(Buffer.concat([signed, Buffer.from("changed\r\n")]), false)
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

if (await check().catch(() => false)) console.log("PASS " + kind)
else process.exitCode = 1
