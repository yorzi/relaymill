import assert from "node:assert/strict"
import { spawnSync } from "node:child_process"
import { createHash, generateKeyPairSync, sign } from "node:crypto"
import { mkdtempSync, rmSync, writeFileSync } from "node:fs"
import { tmpdir } from "node:os"
import { join } from "node:path"
import { after, test } from "node:test"
import { fileURLToPath } from "node:url"
import { dkimSign } from "mailauth/lib/dkim/sign"

const dir = mkdtempSync(join(tmpdir(), "relaymill message "))
after(() => rmSync(dir, {recursive: true, force: true}))
const command = fileURLToPath(new URL("./verify.mjs", import.meta.url))
const { privateKey, publicKey } = generateKeyPairSync("rsa", {modulusLength: 2048})
const key = publicKey.export({type: "spki", format: "der"}).toString("base64")
const txt = "v=DKIM1; k=rsa; p=" + key
const record = join(dir, "public key.txt")
const body = "Synthetic letter\r\n"

// Build a simple/simple message independently of the verification library.
// The key is ephemeral. Only its public DNS record is written to disk.
function fixture({omitPost = false, tags = ""} = {}) {
  const fields = [
    "From: Reader <reader@news.example.test>",
    "List-Unsubscribe: <https://studio.example.test/unsubscribe?token=private_sample>",
    "List-Unsubscribe-Post: List-Unsubscribe=One-Click"
  ]
  const signed = omitPost ? fields.slice(0, 2) : fields
  const hash = createHash("sha256").update(body).digest("base64")
  const names = signed.map(line => line.split(":", 1)[0]).join(":")
  const prefix = "DKIM-Signature: v=1; a=rsa-sha256; c=simple/simple; d=news.example.test; s=key1; "
    + tags + "h=" + names + "; bh=" + hash + "; b="
  const input = [...signed, prefix].join("\r\n")
  const signature = sign("RSA-SHA256", Buffer.from(input), privateKey).toString("base64")
  return [prefix + signature, ...fields, "", body].join("\r\n")
}

function check(input, expected, dns = txt) {
  writeFileSync(record, dns)
  const child = spawnSync(process.execPath, [command, "news.example.test", "key1", "studio.example.test", record],
    {input, encoding: "utf8", timeout: 10000})
  assert.equal(child.status, expected ? 0 : 1)
  assert.doesNotMatch(child.stdout + child.stderr, /private_sample|reader@|letter|example\.test|\.mjs|BEGIN|v=DKIM1/)
  if (expected) assert.match(child.stdout, /full body hash/)
  else assert.equal(child.stdout, "")
}

test("valid independent RSA signature covers both unsubscribe fields and all body bytes", () => {
  check(fixture(), true)
})

test("folded relaxed signature with a second, unrelated selector uses only the selected key", async () => {
  const message = fixture().split("\r\n").slice(1).join("\r\n")
  const { signatures, errors } = await dkimSign(message, {
    canonicalization: "relaxed/relaxed", algorithm: "rsa-sha256",
    headerList: ["from", "list-unsubscribe", "list-unsubscribe-post"],
    signatureData: ["other", "key1"].map(selector => ({signingDomain: "news.example.test", selector,
      privateKey: privateKey.export({type: "pkcs8", format: "pem"})}))
  })
  assert.equal(errors.length, 0)
  check(signatures + message, true)
  check(signatures.replace("s=key1", "s=missing") + message, false)
})

test("changing the token or body invalidates the sample even with a claimed authentication result", () => {
  const message = fixture()
  check(message.replace("private_sample", "other"), false)
  check("Authentication-Results: example.test; dkim=pass\r\n" + message.replace("letter", "message"), false)
  check(message.replace("One-Click", "Decline"), false)
})

test("an unsigned one-click field, ambiguous signature or body length tag requires review", () => {
  check(fixture({omitPost: true}), false)
  const message = fixture()
  check(message.split("\r\n")[0] + "\r\n" + message, false)
  check(fixture({tags: "l=" + Buffer.byteLength(body) + "; "}), false)
})

test("reject unmatched, testing, absent and malformed public records", () => {
  const other = generateKeyPairSync("rsa", {modulusLength: 2048}).publicKey
  const message = fixture()
  check(message, false, "v=DKIM1; p=" + other.export({type: "spki", format: "der"}).toString("base64"))
  check(message, false, txt.replace("k=rsa;", "k=rsa; t=y;"))
  check(message, false, "v=DKIM1; p=")
  check(message, false, txt + "\n" + txt)
})
