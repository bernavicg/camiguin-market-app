# README

## Appwrite MCP server (Claude Code)

The Appwrite MCP server is configured in [.mcp.json](.mcp.json) and authenticates with OAuth, so
there is no API key to set. That file is Claude Code's; VS Code does not read it.

On VS Code, add the server to `.vscode/mcp.json` (workspace) or your user config, using a
`servers` key instead of `mcpServers` and a `type` of `http`:

```json
{ "servers": { "appwrite": { "type": "http", "url": "mcp.appwrite.io/" } } }
```

Sign in once per machine:

```bash
claude mcp login appwrite --no-browser
```

Open the printed authorization URL, sign in to Appwrite and approve the scopes. The browser then
redirects to a `localhost` callback URL that fails to load — copy that whole URL from the address bar,
paste it back at the `Or paste the redirect URL here:` prompt and press Enter.

Confirm the login took:

```bash
claude mcp list
```

`appwrite` should show `✔ Connected`; `! Needs authentication` means the callback URL was not
pasted correctly, so rerun the login.

If it shows `✘ Failed to connect`, check that `claude mcp get appwrite` reports the expected URL
(`mcp.appwrite.io/`) and that no `Authorization` header is configured for the server: a rejected
header is reported as a failure and does not fall back to OAuth, so remove it to use the login flow.

Tokens are stored and refreshed automatically after that — `claude mcp logout appwrite` clears them.
