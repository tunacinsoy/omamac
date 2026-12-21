# Remote access

Reach this Mac's terminal from your phone or another computer, and pick up the agents running in herdr where you left them.

[← Back to the README](../README.md)

## What omamac does, and what's left to you

Pick Tailscale under **Remote access** (or run `omamac install tailscale`). omamac installs the Tailscale app through Homebrew. The rest is yours to do once, because only you can sign in or turn on a sharing setting:

- [ ] **Sign in to Tailscale on the Mac.** Open Tailscale, allow its VPN configuration when macOS asks, and sign in. omamac never sees your Tailscale account.
- [ ] **Turn on Remote Login.** System Settings → General → Sharing → Remote Login. This is macOS's built-in SSH server; it's off until you turn it on. Under its ⓘ you can limit which users may log in.
- [ ] **Keep the Mac awake.** A sleeping Mac can't be reached. Keep it on the charger and answer yes to omamac's "Stay awake on charger" question (`omamac configure stay-awake on` if you skipped it), or turn on System Settings → Battery → Options → "Prevent automatic sleeping on power adapter when the display is off". Closing a MacBook's lid still puts it to sleep.
- [ ] **Set up your phone.** Install Tailscale on the phone and sign in with the same account. Then install an SSH client: Termius and Blink Shell both work.

## Connecting

1. In the SSH client, add a host: the Mac's Tailscale name (shown in the Tailscale app, for example `my-mac`), your Mac user name, and your Mac password or an SSH key.
2. Connect. You land in zsh on the Mac.
3. Run `herdr`. It attaches to the session already running in Ghostty, with every agent, pane and tab as you left it.

Detaching from herdr or closing the SSH client leaves herdr and the agents running on the Mac.

## Notes

- The connection only works between devices signed in to your Tailscale account; nothing is opened to the internet.
- To stop remote access, turn Remote Login off, or quit Tailscale. `omamac uninstall tailscale` removes the app.
