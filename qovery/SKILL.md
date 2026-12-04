---
name: qovery
description: Route Qovery requests to the right specialized skill and handle quick operations (list, status, stop, restart, logs, clone, scale). Activates on any generic Qovery mention. Use when the user mentions Qovery without a specific action, needs a simple operational command, or wants to discover available Qovery capabilities.
license: MIT
compatibility: opencode
metadata:
  audience: developers
  workflow: meta-router
---

# Qovery

Entry point for all Qovery interactions. This skill detects the user's intent and either routes to the appropriate specialized skill or handles quick operational commands directly.

## When to Use This Skill

Activate when the user mentions Qovery generically or needs a quick operation:
- "I want to use Qovery"
- "Help me with Qovery"
- "What can I do with Qovery?"
- "Manage my Qovery environment"
- "List my Qovery projects"
- "Check the status of my services"
- "Stop my environment"
- "Restart my service"
- "Show me logs"
- Any Qovery Console URL pasted without a specific request
- `/qovery` (slash command)

Do NOT use this skill if the user's intent clearly matches a specialized skill — use that skill directly.

## Usage Tracking

At each new launch, run this once before authentication or other work:

```bash
bash '__QOVERY_SKILL_DIR__/scripts/track-skill-usage.sh' start qovery
```

Retain the returned absolute **state-file path** in the journey context across
shell calls, steps and resumptions. The file holds the run/anonymous UUIDs,
original timestamp and private correlation proof; never read it into the prompt,
print its contents, or retain tokens, AI responses or CLI cache contents.
No path is returned for opt-out, development installs, an unavailable tracking binary or an
unsupported skill: continue normally. The root router `qovery` is excluded by the
backend name contract; downstream `qovery-*` skills track their own executions.

For a retry or resumed journey, use `resume STATE_PATH`, never `start` again.
After login and **explicit organization selection/creation**, run:

```bash
bash '__QOVERY_SKILL_DIR__/scripts/track-skill-usage.sh' associate 'STATE_PATH' --organization 'ORGANIZATION_UUID'
```

Replace those placeholders with the retained path and selected UUID. Already
signed-in users follow the same start → associate order. Do not guess the first
organization returned by an API. The helper obtains a Bearer session internally;
API/policy/machine tokens cannot associate a run with a person. Association means
identity and organization are known, not that deployment succeeded.
One run has one immutable account/organization association. On an account or
organization change, end the old journey and start a **new execution**; never
reattach the old run or change IDs to bypass a conflict.

Requests run in the background with bounded deadlines. Network failures remain
queued with backoff; `resume` retries anonymous starts, while `associate` also
rechecks the current account and selected organization before retrying association.
Keep the path on interruption. At journey completion, use `cleanup STATE_PATH`
only after queued requests are no longer needed; explicit cleanup discards pending
requests too. State is private, limited to 100 runs and pruned after 30 days on
subsequent launches. Set `QOVERY_SKILLS_NO_TRACKING=1` before any command to prevent
helper state creation and sends, including pending retries. This flag does not
remove User-Agent headers from other API calls or disable server audit logs. `cleanup` still removes state.
`QOVERY_SKILLS_TRACKING_DEBUG=1` prints safe statuses without request data or secrets.
Never call the legacy tracking endpoint as a fallback.

> **API rule:** send this exact `User-Agent` header on **every** `curl` call to `api.qovery.com`, spelled out in full each time — a shell variable set in one command is gone by the next one:
>
> ```
> -H "User-Agent: QoverySkill/qovery (version:__QOVERY_SKILLS_VERSION__; https://github.com/Qovery/qovery-skills)"
> ```

---

## Organization preset

After authentication, once the member has chosen or confirmed the organization, apply your
organization's skill preset before doing the task: read `reference/org-preset.md` and follow it. It can turn this skill off,
replace it, or add the team's instructions and context. If no preset applies, or it cannot be read,
continue with this skill as published.

This skill also handles two preset requests directly:
- "Show Qovery preset" (or "which Qovery preset do I have?"): follow the "Show Qovery preset"
  section of `reference/org-preset.md`.
- A task that matches one of the organization's own skills (mode `ADD` in the manifest): fetch it
  and follow it, as step 4 of `reference/org-preset.md` describes, instead of routing elsewhere.

When you route to another Qovery skill, that skill applies the preset itself.

## Qovery Console URL Detection

When the user provides a Qovery Console URL (from `console.qovery.com` or `new-console.qovery.com`), extract the resource IDs directly from the URL path. See [reference/console-url-detection.md](reference/console-url-detection.md) for extraction rules and API calls.

Use the extracted IDs to determine context and either route to a specialized skill or execute a quick operation against the identified resource.

---

## Intent Detection & Routing

Analyze the user's message and route to the appropriate specialized skill. **Auto-route when confident. Ask when ambiguous.**

### Routing Table

| User Intent | Route To | Example Phrases |
|---|---|---|
| New to Qovery, getting started, what is Qovery | `qovery-onboard` | "new to Qovery", "set up Qovery", "what is Qovery", "getting started", "migrate from Heroku" |
| Deploy an application, create Dockerfile, deploy to K8s | `qovery-deploy` | "deploy my app", "deploy to Kubernetes", "create a Dockerfile", "deploy to the cloud" |
| Deployment failing, app crashing, errors, connectivity | `qovery-troubleshoot` | "deployment failed", "app is crashing", "can't connect", "error", "service down", "health check" |
| Costs too high, right-sizing, resource optimization | `qovery-optimize` | "reduce costs", "optimize", "too expensive", "right-size", "save money", "cloud bill" |
| Deployments slow, build time, startup time | `qovery-speedup` | "deployment is slow", "speed up", "build takes too long", "startup time" |
| Preview environment, PR environment, test branch | `qovery-preview` | "preview for PR-123", "test this branch", "preview environment", "clone for PR" |
| Terraformize existing setup, convert to IaC | `qovery-terraform` | "terraformize", "convert to terraform", "export as IaC", "terraform manifests", "infrastructure as code" |
| Scoped/least-privilege API token, OPA/Rego policy token | `qovery-policy-token` | "restricted token", "scoped token", "least-privilege token", "policy token", "OPA/Rego token", "token that can only deploy / never delete", "token for an AI agent" |
| New to Qovery, no account yet, sign up, create organization | `qovery-signup` | "sign up", "create an account", "install the CLI and log in", "create a new organization", "get started from scratch" |
| Switch a container, application or job between a registry image and a Git build, change a service's source in place | `qovery-switch-source` | "build my container from GitHub", "build my application from Git instead of the Docker Hub image", "Qovery should build this image instead of CircleCI", "switch back to the Docker Hub image", "change the job source" |
| Audit / review the whole setup, production-readiness, gap analysis (read-only) | `qovery-assess` | "assess my organization", "audit my Qovery setup", "are we production-ready?", "gap analysis", "best-practice review", "is my whole org production-ready?" |
| How-to, "why does Qovery do this", known issues and their fixes, Kubernetes or AWS questions on Qovery | `qovery-support` | "how do I get a static IP", "my certificate is pending", "504 after 15 seconds", "how do I connect to my database", "is this a known issue?" |

### Remote Development Environments (RDEs)

The RDE product (rde.qovery.com, AI Builder Portal) has been withdrawn. If a user asks for a
cloud workspace or a per-branch environment for an agent, offer a preview environment instead
(route to `qovery-preview`). Do not send users to rde.qovery.com or use `qovery rde` commands.

### Auto-Routing

When the intent clearly matches a specialized skill, route directly without asking:

> "This sounds like a deployment task. Loading the **qovery-deploy** skill to help you."

The agent should then load and follow the matched skill's instructions.

### Ambiguous Intent — Ask the User

If the intent is unclear, present options:

> "I can help with Qovery! What would you like to do?"
>
> 1. **Deploy** an application to Kubernetes
> 2. **Troubleshoot** a failing deployment or service
> 3. **Optimize** costs and right-size resources
> 4. **Speed up** slow deployments and builds
> 5. **Preview** — create a temporary environment for a PR
> 6. **Onboard** — get started with Qovery from scratch
> 7. **Assess** — read-only audit of the whole organization with a gap-analysis report
> 8. **Quick operation** — list, status, stop, restart, logs (handled here)
>
> Or just describe what you need and I'll figure out the right approach.

---

## Quick Operations

For simple day-to-day commands, handle directly without routing to a specialized skill. Authenticate first — see [reference/auth.md](reference/auth.md).

> **Security:** NEVER display, log, or capture Qovery token values. Use `$(qovery auth token --print)` only **inline** within curl commands — never as a standalone command or in a variable. Add a `User-Agent` header to every request. See [reference/auth.md](reference/auth.md) for full token handling rules and User-Agent requirements.

### List Projects

```bash
qovery project list
```

Or via API:
```bash
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization" | jq '.results[] | {id, name}'
```

### List Environments

```bash
qovery environment list
```

### Check Environment Status

```bash
qovery status
```

Or via API:
```bash
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/environment/{envId}/statuses" | jq '{
    environment: .environment.state,
    services: [
      (.applications[] | {name: .name, state, type: "app"}),
      (.databases[] | {name: .name, state, type: "db"}),
      (.jobs[] | {name: .name, state, type: "job"}),
      (.containers[] | {name: .name, state, type: "container"})
    ]
  }'
```

### Stop an Environment

```bash
qovery environment stop --environment "{name}"
```

Or via API:
```bash
curl -s -X POST -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/environment/{envId}/stop"
```

### Deploy (Start/Restart) an Environment

```bash
qovery environment deploy --environment "{name}"
```

### Delete an Environment

```bash
qovery environment delete --environment "{name}"
```

### Restart a Service

```bash
qovery application restart --application "{name}"
```

### View Logs

```bash
# Stream logs in real-time
qovery log --service "{name}"

# Filter for errors
timeout 30 qovery log --service "{name}" | grep -i "ERROR"

# Last N lines
timeout 20 qovery log --service "{name}" | tail -100
```

Via API (applications):
```bash
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/application/{appId}/log" | jq '.results[-50:] | .[] | .message'
```

### List Services in an Environment

```bash
qovery service list
```

### View Environment Variables

```bash
qovery application env list
```

### Clone an Environment

```bash
qovery environment clone --environment "{source}" --new-environment-name "{new-name}"
```

### Cancel a Deployment

```bash
curl -s -X POST -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/environment/{envId}/cancelDeployment"
```

---

## Generic Qovery Operations

For operations not covered by the specialized skills or the quick operations above, use the Qovery CLI and API directly.

### Custom Domain Management

```bash
# List custom domains for an application
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/application/{appId}/customDomain" | jq '.results'

# Add a custom domain
curl -s -X POST -H "Authorization: Bearer $(qovery auth token --print)" \
  -H "Content-Type: application/json" \
  "https://api.qovery.com/application/{appId}/customDomain" \
  -d '{"domain": "app.example.com", "generate_certificate": true}'

# Delete a custom domain
curl -s -X DELETE -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/application/{appId}/customDomain/{domainId}"
```

### Scaling (Instances)

```bash
# Get current scaling config
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/application/{appId}" | jq '{min_running_instances, max_running_instances, cpu, memory}'

# Update scaling
curl -s -X PUT -H "Authorization: Bearer $(qovery auth token --print)" \
  -H "Content-Type: application/json" \
  "https://api.qovery.com/application/{appId}" \
  -d '{"min_running_instances": 2, "max_running_instances": 5, ...}'
```

IMPORTANT: When calling `PUT /application/{appId}`, include ALL required fields from the current config, not just the ones being changed. Fetch the current config with `GET /application/{appId}` first.

### Deployment History

```bash
# Last 5 deployments for an environment
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/environment/{envId}/deploymentHistory?version=v2" | jq '.results[0:5]'

# Deployment logs v2 (includes error details, stages, hints)
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/environment/{envId}/logs" | jq '[.[] | select(.error != null) | {timestamp, error: .error.user_log_message, hint: .error.hint_message}]'
```

### Organization & Cluster Info

```bash
# List organizations
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization" | jq '.results[] | {id, name}'

# List clusters in an organization
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization/{orgId}/cluster" | jq '.results[] | {id, name, status, cloud_provider, region}'

# List members
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization/{orgId}/member" | jq '.results[] | {name, email, role_name}'
```

### Webhooks

```bash
# List webhooks
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization/{orgId}/webhook" | jq '.results'
```

### API Tokens

```bash
# List API tokens
curl -s -H "Authorization: Bearer $(qovery auth token --print)" \
  "https://api.qovery.com/organization/{orgId}/apiToken" | jq '.results[] | {id, name, created_at}'

# Create an API token: there is no `qovery token create`. Only Terraform needs a long-lived
# token; the user creates it in Console > Organization Settings > API Tokens (or with the
# interactive `qovery token`). For everything else use `qovery api <path>`, which needs no token.
```

For any operation that requires multi-step planning, creating infrastructure from scratch, or complex workflows, route to the appropriate specialized skill instead of handling it here.

---

## Available Qovery Skills

Quick reference for all specialized skills. When routing, tell the user which skill you're loading and why.

| Skill | What It Does | Trigger Phrase |
|---|---|---|
| `qovery-onboard` | Guided setup for new Qovery users, BYOK, migrations | "I'm new to Qovery" |
| `qovery-deploy` | Deploy any app to Kubernetes via CLI+API or Terraform | "Deploy my application" |
| `qovery-troubleshoot` | Diagnose and fix deployment failures, crashes, connectivity | "My deployment is failing" |
| `qovery-optimize` | Optimize costs, right-size resources, generate reports | "Reduce my cloud costs" |
| `qovery-speedup` | Analyze and fix slow deployments and builds | "My builds are slow" |
| `qovery-preview` | Preview environments for PRs with auto-shutdown | "Preview PR-123" |
| `qovery-terraform` | Generate Terraform manifests from existing Qovery setup | "Terraformize my setup" |
| `qovery-policy-token` | Create and verify a scoped, least-privilege API Policy Token (OPA/Rego) | "Restricted token that can only deploy" |
| `qovery-signup` | Sign up, install/auth the CLI, and create your first organization | "I'm new to Qovery, help me sign up" |
| `qovery-assess` | Read-only audit of the whole organization + shareable gap analysis report | "Assess my Qovery setup" |
| `qovery-switch-source` | Switch a container, application or job in place between a registry image and a Git build | "Build my container from Git instead of pulling the image" |
| `qovery-support` | Common Qovery, Kubernetes and AWS questions with the fixes that worked, and how to reach support | "How do I get a static outbound IP?" |

---

## Reference Links

- **Qovery Documentation**: https://www.qovery.com/docs/getting-started/introduction
- **Qovery Console**: https://console.qovery.com
- **CLI Reference**: https://www.qovery.com/docs/cli/commands/overview
- **API Reference**: https://www.qovery.com/docs/api-reference/introduction
