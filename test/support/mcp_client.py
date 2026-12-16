"""Optional official MCP Python client for bin/test-mcp-host --python."""

import asyncio
import json
import logging
import re
import socket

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


async def exercise(pipe):
    origin, callback, selected, other = json.loads(pipe.readline())
    if not re.fullmatch(r"http://127\.0\.0\.1:[0-9]+", origin):
        raise ValueError("Expected a loopback host")
    resource = origin + "/mcp"

    async def local_only(request):
        if not str(request.url).startswith(origin + "/"):
            raise ValueError("Unexpected destination")

    async def redirect(url):
        print(json.dumps(url), file=pipe, flush=True)

    async def receive():
        code, state = json.loads(pipe.readline())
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
        auth=auth, trust_env=False, follow_redirects=False, event_hooks={"request": [local_only]}
    ) as client:
        async with streamable_http_client(resource, http_client=client) as (read, write, _):
            async with ClientSession(read, write) as session:
                server = await session.initialize()
                assert server.protocolVersion == "2025-11-25"
                assert store.client and store.tokens and not store.tokens.refresh_token
                tools = await session.list_tools()
                assert sorted(tool.name for tool in tools.tools) == ["suggest_email_draft", "workspace_summary"]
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
    print("ok", file=pipe, flush=True)


if __name__ == "__main__":
    logging.disable(logging.CRITICAL)
    with socket.socket(fileno=3) as bridge:
        # The inherited socket can start in nonblocking mode. Wait for the
        # in-process consent form before reading the callback.
        bridge.settimeout(45)
        with bridge.makefile("rw", encoding="utf-8") as channel:
            asyncio.run(exercise(channel))
