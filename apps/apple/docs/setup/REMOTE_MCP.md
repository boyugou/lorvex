# Use Lorvex from another device

**[Open the illustrated setup guide on lorvex.app](https://lorvex.app/mcp/)** · [Phone](https://lorvex.app/mcp/#phone) · [OpenAI Tunnel](https://lorvex.app/mcp/#openai-secure-mcp-tunnel) · [SSH](https://lorvex.app/mcp/#ssh-over-a-private-network)

First [connect locally](ASSISTANT_MCP_SETUP.md#verification) and verify a read.
On your Mac, open **Lorvex → Settings → Assistant → Remote Access**.

| Where the assistant runs | Start here |
| --- | --- |
| On this Mac, controlled from a phone | [Phone](#phone) |
| In a supported OpenAI product | [OpenAI Secure MCP Tunnel](#openai-secure-mcp-tunnel) |
| On another computer you control | [SSH over a private network](#ssh-over-a-private-network) |

**Every connection has full access**, including reading notes and memory,
exporting private data and deleting records. Only connect a client you trust.
Keep tool approvals enabled in the client for sensitive operations. A cloud
assistant may send content to its provider. Never share a personal workspace
with other members of an organization by accident.

The host Mac needs to be online and awake. Keep the owning user signed in.
For iCloud, keep Lorvex running with sync enabled. The optional background
launch switch changes the commands you copy. It never turns on iCloud, creates
a login item, installs a service or prevents sleep. Regenerate the configuration
if you move the app or change the switch. An existing client session will not
relaunch Lorvex if you quit it mid-session.

## Phone

[Follow the illustrated phone instructions on lorvex.app](https://lorvex.app/mcp/#phone)

Leave your assistant connected to Lorvex on the Mac. Enable
[ChatGPT remote connections](https://learn.chatgpt.com/docs/remote-connections)
on the host, pair your phone as directed and select this Mac. In Claude Code
you can instead start [Remote Control](https://code.claude.com/docs/en/remote-control)
in the connected session. Availability depends on your client and account.
Run [the check](#check-the-connection) from that session on your phone.
Disconnect using that assistant's device or session controls.

## OpenAI Secure MCP Tunnel

For a private connection, the [official tunnel client](https://github.com/openai/tunnel-client)
runs on your Mac and connects outbound. No public domain or inbound port is needed.
Review [OpenAI's prerequisites and access model](https://developers.openai.com/api/docs/guides/secure-mcp-tunnels)
before connecting. Only proceed if everyone with access to this tunnel is
authorized to control the whole workspace.

1. Open [Platform tunnel settings](https://platform.openai.com/settings/organization/tunnels)
   in a private organization you control. Creating a tunnel requires Tunnels
   Read and Manage. Associate the intended ChatGPT workspace if you use ChatGPT.
2. Install the official CLI on this Mac with `brew install openai/tools/tunnel-client`.
   Use a restricted runtime key with Tunnels Read and Use. Supply it through
   your secret manager as `CONTROL_PLANE_API_KEY` in the terminal session.
   Never paste a key into Lorvex, a chat, shell history or the profile.
3. Choose **OpenAI Tunnel**, enter only the **Tunnel ID** and choose **Copy Commands**.
   The button enables for the ID format accepted by the CLI. Review the commands
   and run them on the Mac. They initialize the `lorvex` stdio profile with this
   installation's helper path, run the doctor's checks and start the client
   only after success. Keep that terminal open.
4. In your supported OpenAI client's custom MCP settings, select **Tunnel**
   and this tunnel. Run [the check](#check-the-connection) through the new
   connection. Confirm the selected server, especially if a local copy also exists.

For later sessions, supply the key again and run:

```sh
tunnel-client doctor --profile lorvex --explain &&
tunnel-client run --profile lorvex
```

If the profile already exists, inspect it before using it. The setup will not
overwrite it. To try a second profile, use a new profile name in **all three**
commands. If the tunnel is missing, check the organization, workspace association
and Use permission. For a port conflict, change the profile's health address to
an unused loopback port. To disconnect, stop the client with Control-C, remove
the connector, revoke its runtime key and remove an unused dedicated tunnel.

## SSH over a private network

Use the Mac's [Remote Login](https://support.apple.com/guide/mac-help/allow-a-remote-computer-to-access-your-mac-mchlp1066/mac)
over a private network such as Tailscale. The [macOS variants](https://tailscale.com/docs/concepts/macos-variants)
differ in SSH server support. The steps here use ordinary OpenSSH.

1. Limit Remote Login to the Lorvex owner and restrict network access to the
   intended client. Enabling Remote Login can also expose SSH on other interfaces.
   Do not forward a public port. Use a dedicated key and verify the Mac's host
   fingerprint through an independent channel before trusting it.
2. Define a host alias such as `lorvex-mac` in the client computer's SSH
   configuration. Set HostName to the Mac's private address, User to the Mac
   account, IdentityFile to the dedicated key and IdentitiesOnly to yes.
3. For an unattended agent, [restrict the authorized key](https://man.openbsd.org/sshd.8#AUTHORIZED_KEYS_FILE_FORMAT)
   to a forced command. For a standard installation the options before the public
   key can be:

   ```text
   restrict,command="exec /Applications/Lorvex.app/Contents/Helpers/LorvexMCPHost.app/Contents/MacOS/LorvexMCPHost"
   ```

   A forced command overrides the client's requested command, including background
   launch. Keep the app running or include the trusted background launch in your
   forced command. Granting a general-purpose shell to an assistant would also
   give it access outside Lorvex.
4. Choose **SSH · Tailscale** on the Mac, enter the alias and use **Copy Commands**
   beside **Test Connection**. Run the read-only check on the client computer.
   Expect an initialization response and a sync status response. Keep diagnostics
   private. If it fails, check host trust, the key, installed app path and the
   signed-in desktop session. Shell startup messages on stdout break MCP.
5. Use **Copy Config** to merge the Lorvex entry into a compatible client's
   JSON configuration on the other computer. For a TOML client, copy the same
   command and argument array into its MCP server table. Keep existing entries
   and approval settings. Reload, then verify from the assistant itself.

To disconnect, remove the client's entry and the dedicated authorized key.
Close existing sessions and disable Remote Login if you no longer need it.

## Check the connection

Ask the remote assistant:

> Use only the Lorvex connection. Call get_preference with key setup_completed,
> then get_sync_status. Report whether this Mac is syncing. Do not change anything.

A successful preference read works even when its value is false or null.
A recent assistant in Settings confirms activity, not identity. If a Mac
write is missing on your phone, check the Mac's iCloud settings and the
[workspace status](ASSISTANT_MCP_SETUP.md#sync-status) before trying again.
