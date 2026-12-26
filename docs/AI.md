# Connecting an AI

[English](AI.md) · [Русский](AI.ru.md)

Nexus has no built-in AI with an API key that does things inside the app. Instead **your own** AI (for example Claude) connects to Nexus through the [MCP](https://modelcontextprotocol.io) protocol: on your request it searches the base, reads notes, proposes new ones and edits existing ones.

The desktop server supports stdio for local clients and authenticated Streamable HTTP for remote clients. HTTP binds only to `127.0.0.1`, requires a bearer token, validates browser origins, and limits request bodies. For remote use, expose it only through Tailscale Serve, which provides HTTPS inside your tailnet. Do not use Tailscale Funnel or forward the port from your router.

The remote AI connects to the **desktop database**. This does not synchronize that database with Nexus running on a phone; app-to-app sync remains separate work.

## Access modes

| Mode | What the AI can do |
| --- | --- |
| `read` (default) | search and read |
| `propose` | the same, and changes are not made but wait in "Settings → AI → Waiting"; you accept or reject |
| `write` | changes are made at once, each is logged with the previous state and can be undone with one button |

Also:
- `--classes "Study,Projects"` limits access to these classes and everything inside;
- protected classes are always closed: the AI sees only a title and never writes there;
- a note an AI changed shows "changed by AI" on its card.

## Running

You need Dart (it comes with Flutter) and the system SQLite library (on Windows put `sqlite3.dll` next to it or in PATH).

1. In the app open "Settings → Connect an AI" and copy the command with the path to your database.
2. Manual check from the project folder:

       dart run bin/nexus_mcp.dart --db "<path to nexus.db>" --mode propose

3. Claude Desktop: add to its config file (`claude_desktop_config.json`)

       {
         "mcpServers": {
           "nexus": {
             "command": "dart",
             "args": ["run", "<full path to the project>/bin/nexus_mcp.dart",
                      "--db", "<path to nexus.db>", "--mode", "propose", "--client", "Claude"]
           }
         }
       }

   To build a standalone CLI bundle with its native libraries, run `dart build cli --target bin/nexus_mcp.dart --output nexus_mcp_bundle`. Use `nexus_mcp_bundle/bundle/bin/nexus_mcp.exe` as `command` on Windows, or the corresponding executable on your platform.

## Phone or other remote client over Tailscale

The client must support MCP Streamable HTTP and custom authorization headers. On the desktop that owns the database, create a random token and run the server in a PowerShell terminal; keep this process running:

       $bytes = New-Object byte[] 32
       $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
       $rng.GetBytes($bytes)
       $env:NEXUS_MCP_TOKEN = [Convert]::ToBase64String($bytes)
       $rng.Dispose()
       dart run bin/nexus_mcp.dart --db "<path to nexus.db>" --transport http --mode propose --client phone-ai

In another terminal on that desktop, publish the loopback service to your tailnet. Tailscale Serve terminates HTTPS and keeps the service private to tailnet members:

       tailscale serve --bg http://127.0.0.1:8765
       tailscale serve status

Configure the remote MCP client with the HTTPS URL shown by Tailscale, ending in `/mcp`, and this header:

       Authorization: Bearer <the token generated in the server terminal>

Use Tailscale ACLs to restrict which devices can reach the desktop. Keep the token private and use `read` or `propose` mode; `write` applies changes immediately. The server has no SSE event stream and returns HTTP 405 to GET requests, which Streamable HTTP clients support.

## Tools

`search_notes`, `get_note`, `list_classes`, `list_kinds`, `upcoming` (read only) and `create_note`, `update_note`, `complete_note`, `create_class`, `link_notes` (changes). The AI learns note types and their fields from `list_kinds`, so it can create tasks with a due date, expenses with an amount and so on.

Example requests to the AI: "find everything about the intercom in Nexus", "add a task to call mom tomorrow at 9 in the Home class", "what is overdue?", "link the coursework note to the project".

## Tool contract

The MCP initialize response advertises Nexus tool contract version `1.0.0` at `capabilities.experimental.nexus.toolContractVersion`. The v1 compatibility test protects existing tool names, input properties and required arguments. Additive tools and optional properties may be introduced within v1; removing or changing an existing input requires a new major contract version.

## After changes

The app re-reads the database when you come back to it. Reminders are re-planned on start and on changes made in the app.

## Limits

- The log undoes creating, editing, marking done and linking. Creating a class cannot be undone.
- There is no text version history beyond the state before the AI's last change.
- The tool contract may change while the project is pre-alpha.
