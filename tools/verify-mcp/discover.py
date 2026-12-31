"""Read tool definitions from the disposable grant fixture over loopback."""
import asyncio
import json
import logging
import re
import sys

import httpx
from mcp import ClientSession
from mcp.client.streamable_http import streamable_http_client


async def discover():
    origin, token = json.load(sys.stdin)
    if not re.fullmatch(r"http://127\.0\.0\.1:[1-9][0-9]{0,4}", origin):
        raise ValueError("Expected the local test host")
    resource = origin + "/mcp"

    async def local(request):
        if str(request.url) != resource:
            raise ValueError("Unexpected destination")
        request.headers["Authorization"] = "Bearer " + token

    async with httpx.AsyncClient(trust_env=False, follow_redirects=False, event_hooks={"request": [local]}) as http:
        async with streamable_http_client(resource, http_client=http) as (read, write, _):
            async with ClientSession(read, write) as client:
                server = await client.initialize()
                if server.protocolVersion != "2025-11-25":
                    raise ValueError("Unexpected protocol")
                result = await client.list_tools()
                return result.model_dump_json(by_alias=True, exclude_unset=True)


if __name__ == "__main__":
    logging.disable(logging.CRITICAL)
    try:
        print(asyncio.run(asyncio.wait_for(discover(), 20)))
    except Exception:
        sys.exit(1)
