# Deadbolt is the secrets source; rendered at login through the deadbolt CLI

Status: accepted (2026-12-05). Supersedes ADR 0001.

The owner moved every secret from 1Password to Deadbolt, a local password manager with the CLI `deadbolt` (installed by Deadbolt.app as ~/.local/bin/deadbolt, not from nix). The design of ADR 0001 stays: a login agent renders env templates into owner-only files outside the Nix store, every zsh loads the shell secrets file, and a failed render keeps the last good file. Only the source changes. Env templates hold `deadbolt://<vault id>/<item id>/<field>` references by opaque IDs, as ADR 0002 requires for this public repository: the vault id as `deadbolt vault ls` prints it and the 32-hex item id (from `deadbolt mcp`'s deadbolt_list_items, which gives full ids and no values); field names are the lowercased 1Password field names. secrets-render resolves each template with one `deadbolt run --env-file` call, without a terminal and with stdin from /dev/null, so deadbolt never prompts. 1Password, the 2password service account and its daily request cap no longer matter to this repository; the 2password package stays installed only because the owner still uses the 2password CLI for 1Password lookups.

## Consequences

- Deadbolt resolves only while its store is unlocked. A render while it is locked (for example at login after a restart) fails at once, is not retried and keeps the last good file; the log summary says to run `deadbolt unlock`, then `secrets-refresh`. Shells never call deadbolt: they read the rendered file, so a locked or missing Deadbolt never blocks or prompts a shell.
- Templates reveal no vault or item names and hold no values. To find the item behind a reference, run `deadbolt -v <vault id> show <item id>` (fields masked). A recreated item gets a new id, so its references must be updated; `secrets-render` fails on an unknown id and keeps the last good file.
- Deadbolt has no SSH agent: SSH keeps the 1Password SSH agent where the owner configured it (not in this repository).
