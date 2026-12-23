"""Read a synthetic loopback SMTP message without writing its links or contents."""

from email import policy
from email.parser import BytesParser
import json
import os
from pathlib import Path
import subprocess
import sys
from urllib.parse import parse_qsl, urlsplit


def read_letter(raw):
    letter = BytesParser(policy=policy.strict).parsebytes(raw)
    if letter.get_content_type() != "multipart/alternative":
        raise ValueError
    if str(letter["Subject"]) != "第七期 · Alder · " + "春夏秋冬" * 12:
        raise ValueError
    if str(letter["To"]) != "secondary@example.test":
        raise ValueError
    if letter.get_all("List-Unsubscribe-Post") != ["List-Unsubscribe=One-Click"]:
        raise ValueError
    link, = letter.get_all("List-Unsubscribe")
    target = urlsplit(link[1:-1])
    query = parse_qsl(target.query, keep_blank_values=True, strict_parsing=True)
    if not (link.startswith("<") and link.endswith(">") and target.scheme == "https"
            and target.netloc == "studio.example.test" and target.path == "/unsubscribe"
            and len(query) == 1 and query[0][0] == "token" and query[0][1] and not target.fragment):
        raise ValueError

    body = {}
    for part, kind in zip(letter.iter_parts(), ("plain", "html"), strict=True):
        if part.get_content_type() != "text/" + kind or part.get_content_charset() != "utf-8":
            raise ValueError
        value = part.get_content(errors="strict").replace("\r\n", "\n")
        if "primary@example.test" in value or value.count(link[1:-1]) != 1:
            raise ValueError
        body["text" if kind == "plain" else kind] = {"data": value}
    return {"body": body, "headers": [{"name": "List-Unsubscribe", "value": str(link)}]}


def main():
    if os.environ.get("RAILS_ENV") != "test":
        raise ValueError
    parsed = read_letter(sys.stdin.buffer.read())
    script = Path(__file__).resolve().parents[1] / "studio-letter-layout.mjs"
    result = subprocess.run(["node", script, "--smtp"], input=json.dumps(parsed).encode(),
                            capture_output=True, timeout=45, check=True)
    if result.stdout.count(b"PASS ") != 3 or result.stderr:
        raise ValueError
    print("PASS received studio letter")


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Offline letter check failed")
