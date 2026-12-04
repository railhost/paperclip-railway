# Paperclip on Railway

Run [Paperclip](https://github.com/paperclipai/paperclip) on Railway: one dashboard to run a team of AI agents, with an org chart, goals, budgets and approvals. Hire Claude Code, Codex, Gemini CLI or OpenCode agents, give them goals, and track their work and costs. It is an open-source alternative to CrewAI-style agent frameworks, with Postgres included.

[![Deploy on Railway](https://railway.com/button.svg)](https://railway.com/deploy/paperclip-or-run-teams-of-ai-agents-clau?utm_medium=integration&utm_source=template&utm_campaign=paperclip)

## What you get

- The official Paperclip image, pinned to a tested release.
- Postgres on a private network with its own volume.
- An admin account created on the first boot from `ADMIN_EMAIL` and a generated password. Upstream lets the first person who signs up claim a new instance; this template closes that claim before the server starts.
- Generated secrets for sessions and signed tool approvals.
- Daily checks for new Paperclip releases. Each one is smoke-tested before it reaches you.

## After deploying

1. Open the Paperclip service's public URL.
2. Sign in with `ADMIN_EMAIL` and `ADMIN_PASSWORD` from the service's **Variables** tab. The password was generated for you.
3. Create a company and set its goal.
4. Open **Apps → Connections** and connect a Claude or Codex subscription in the browser, or paste a provider API key.
5. Hire your first agent and give it a task.

To add people, invite them from the company's **Access** page. They sign up through the invite link. Anyone can create an account on the sign-in page, as upstream allows, but an account without an invite sees no companies and can't create one. Set `PAPERCLIP_AUTH_DISABLE_SIGN_UP=true` to turn sign-up off.

## Variables

| Variable | Default | Purpose |
|---|---|---|
| `ADMIN_EMAIL` | you fill it in | Email of the first admin, created on the first boot |
| `ADMIN_PASSWORD` | generated | Password of the first admin. Keep it: Paperclip has no page to change it |
| `BETTER_AUTH_SECRET` | generated | Signs login sessions. Changing it signs everyone out |
| `PAPERCLIP_TOOL_ACTION_SIGNING_SECRET` | generated | Signs tool actions waiting for approval. Change it only when none are pending |
| `DATABASE_URL` | Postgres service | Connection string |
| `PAPERCLIP_PUBLIC_URL` | `https://${{RAILWAY_PUBLIC_DOMAIN}}` | The URL you open Paperclip at |

`ADMIN_EMAIL` and `ADMIN_PASSWORD` are read only while the instance has no admin. After that, changing them does nothing. If `ADMIN_EMAIL` is empty on the first boot, the template turns sign-up off until you set it and redeploy, so nobody can claim the instance in the meantime.

Paperclip refuses requests for hostnames it does not know. If you add your own domain, set `PAPERCLIP_PUBLIC_URL` to it. To allow more hostnames, list them in `PAPERCLIP_ALLOWED_HOSTNAMES`, separated by commas.

The template runs Paperclip in `authenticated` mode with `private` exposure, the upstream Docker default. Login is required for everything. This mode keeps local Claude and Codex sign-in and local MCP servers working; upstream's `public` exposure turns those off.

## Storage

- Postgres keeps companies, agents, tasks and history on its volume.
- Paperclip's volume is mounted at `/paperclip`. It holds agent workspaces, uploaded files, connected subscription logins and the key that encrypts saved secrets. Keep it: without that key, saved secrets can't be read.

Agents run inside the Paperclip container, so give the service enough memory for the work. Plan for 2 GB to start, more when several agents run at once.

## Updates

The template follows Paperclip's stable releases. A GitHub Action checks for a new one every day, builds it and runs the smoke test (`scripts/smoke-test.sh`). Only releases that pass are merged. Failures open an issue instead.

When a release lands, Railway shows an **update available** notice in your project. Updates are opt-in: apply them when it suits you. Your volumes are kept, and Paperclip applies its database migrations on start.

## How the admin is created

`railway-entrypoint.sh` runs before Paperclip's own entrypoint. It calls `seed-admin.ts`, which applies Paperclip's database migrations and, when no admin exists, creates the user from `ADMIN_EMAIL` and `ADMIN_PASSWORD` with Paperclip's own auth library and makes it the instance admin. Then Paperclip starts as usual. Its browser "claim this instance" step finds an admin and refuses.

## Local testing

`scripts/smoke-test.sh` builds the image and starts it with Postgres from `docker-compose.yml`. It checks that the API needs a login and refuses unknown hostnames, that the generated admin can sign in, that a stranger who signs up can't claim the instance or see or create companies, that the admin can create a company, and that the login and data survive a restart.

## License

The files in this repository are MIT licensed. Paperclip is [MIT](https://github.com/paperclipai/paperclip/blob/master/LICENSE), made by the Paperclip team. This template uses its official image unchanged.
