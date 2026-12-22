"""Optional official MCP Python client for the bin/test-mcp-host Python checks."""

import asyncio
import json
import logging
import re
import socket
import ssl
from urllib.parse import parse_qs, urlsplit

import httpx
from mcp import ClientSession
from mcp.client.auth import OAuthClientProvider
from mcp.client.streamable_http import streamable_http_client
from mcp.shared.auth import OAuthClientMetadata


class MemoryStore:
    tokens = None
    client = None

    async def get_tokens(self):
        return self.tokens

    async def set_tokens(self, tokens):
        self.tokens = tokens

    async def get_client_info(self):
        return self.client

    async def set_client_info(self, client_info):
        self.client = client_info


def packaged_tls(origin, callback, certificates):
    # Add the preview CA to a new verifying context. The runtime may already
    # trust platform roots. The SDK still owns the IPv4 callback listener.
    match = re.fullmatch(r"https://localhost:([1-9][0-9]{3,4})", origin)
    if not match or not 1024 <= int(match[1]) <= 65535 or callback is not None or len(certificates) != 1:
        raise ValueError("Expected a local HTTPS issuer and a direct callback")
    pem = certificates[0]
    if not isinstance(pem, str) or not re.fullmatch(
        r"-----BEGIN CERTIFICATE-----\r?\n[A-Za-z0-9+/=\r\n]+\r?\n-----END CERTIFICATE-----(?:\r?\n)?", pem
    ):
        raise ValueError("Expected one temporary certificate")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    context.load_verify_locations(cadata=pem)
    return context


async def exercise(pipe):
    origin, callback, selected, other, operation, *certificates = json.loads(pipe.readline())
    verify = True
    if certificates:
        verify = packaged_tls(origin, callback, certificates)
    elif not re.fullmatch(r"http://127\.0\.0\.1:[0-9]+", origin):
        raise ValueError("Expected a loopback host")
    if callback:
        assert operation is None
        await connect(pipe, origin, callback, selected, other)
        return

    assert operation in ("submit", "schedule")
    # Keep the listener in the SDK process. A browser completes the redirect
    # on a second ephemeral loopback port without a callback bridge.
    returned = asyncio.get_running_loop().create_future()

    async def accept(reader, writer):
        try:
            headers = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 5)
            method, target, version = headers.split(b"\r\n", 1)[0].decode("ascii").split()
            uri = urlsplit(target)
            values = parse_qs(uri.query, strict_parsing=True)
            if (method != "GET" or version != "HTTP/1.1" or uri.path != "/return" or uri.netloc or uri.scheme
                    or set(values) != {"iss", "code", "state"} or values["iss"] != [origin]
                    or len(values["code"]) != 1 or len(values["state"]) != 1 or returned.done()):
                return
            writer.write(b"HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\n"
                         b"Connection: close\r\n\r\nReturned")
            server.close()
            returned.set_result((values["code"][0], values["state"][0]))
            await writer.drain()
        except (ValueError, TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError):
            return
        finally:
            writer.close()

    async with await asyncio.start_server(accept, "127.0.0.1", 0, limit=8192) as server:
        port = server.sockets[0].getsockname()[1]
        await connect(pipe, origin, f"http://127.0.0.1:{port}/return", selected, other, returned,
                      operation=operation, verify=verify)


async def connect(pipe, origin, callback, selected, other, returned=None, *, operation=None, verify=True):
    resource = origin + "/mcp"

    async def local_only(request):
        if not str(request.url).startswith(origin + "/"):
            raise ValueError("Unexpected destination")

    expected_state = None

    async def redirect(url):
        nonlocal expected_state
        query = parse_qs(urlsplit(url).query, strict_parsing=True)
        assert query["redirect_uri"] == [callback] and query["code_challenge_method"] == ["S256"]
        expected_state, = query["state"]
        print(json.dumps(url), file=pipe, flush=True)

    async def receive():
        if returned is not None:
            code, state = await asyncio.wait_for(returned, 35)
        else:
            code, state = json.loads(pipe.readline())
        assert state and state == expected_state
        return code, state

    metadata = OAuthClientMetadata(
        client_name="Local Python SDK",
        redirect_uris=[callback],
        token_endpoint_auth_method="none",
        grant_types=["authorization_code"],
        scope="mcp:read mcp:write",
    )
    store = MemoryStore()
    auth = OAuthClientProvider(resource, metadata, store, redirect, receive)
    async with httpx.AsyncClient(
        auth=auth, verify=verify, trust_env=False, follow_redirects=False, event_hooks={"request": [local_only]}
    ) as client:
        async with streamable_http_client(resource, http_client=client) as (read, write, _):
            async with ClientSession(read, write) as session:
                server = await session.initialize()
                assert server.protocolVersion == "2025-11-25"
                assert store.client and store.tokens and not store.tokens.refresh_token
                tools = await session.list_tools()
                defaults = ["suggest_email_draft", "workspace_summary"]
                expected = defaults.copy()
                if operation == "schedule":
                    expected.append("schedule_broadcast")
                elif operation == "submit":
                    expected.extend(["preview_broadcast_approval", "request_broadcast_approval"])
                assert sorted(tool.name for tool in tools.tools) == sorted(expected)
                counts = await session.call_tool("workspace_summary", {"workspace_id": selected})
                assert not counts.isError
                assert json.loads(counts.content[0].text) == {"contacts": 0, "segments": 0, "broadcasts": 0}
                refused = await session.call_tool("workspace_summary", {"workspace_id": other})
                assert refused.isError
                draft = dict(
                    request_id="winter", topic="studio", subject="Winter workshop", body_markdown="Synthetic copy"
                )
                for workspace in (other, selected, selected):
                    result = await session.call_tool("suggest_email_draft", dict(draft, workspace_id=workspace))
                    assert result.isError == (workspace == other)

                if returned is not None:
                    await check_roles(pipe, session, selected, defaults, expected, counts)
    print("ok", file=pipe, flush=True)


async def check_roles(pipe, session, workspace, defaults, expected, counts):
    # The host changes a synthetic member while this SDK session stays open.
    print("ready", file=pipe, flush=True)
    for role in ("viewer", "editor"):
        command = pipe.readline()
        assert command == role + "\n"
        # Discovery keeps both legacy names even for a counts-only member.
        tools = await session.list_tools()
        assert sorted(tool.name for tool in tools.tools) == (defaults if role == "viewer" else sorted(expected))
        summary = await session.call_tool("workspace_summary", {"workspace_id": workspace})
        assert not summary.isError and json.loads(summary.content[0].text) == json.loads(counts.content[0].text)
        print(role, file=pipe, flush=True)


if __name__ == "__main__":
    logging.disable(logging.CRITICAL)
    with socket.socket(fileno=3) as bridge:
        # The inherited socket can start in nonblocking mode. Wait for the
        # caller to supply the test settings before starting the SDK.
        bridge.settimeout(45)
        with bridge.makefile("rw", encoding="utf-8") as channel:
            asyncio.run(exercise(channel))
