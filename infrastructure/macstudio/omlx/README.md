# macstudio oMLX configuration (GitOps-tracked)

Tracked config for the oMLX LLM server running on the Mac Studio
(`studio.homelab.internal`, 10.10.0.210). The machine lives outside the
Kubernetes cluster, so these files are **not** reconciled by flux — they are
the source of truth for manual (re)deployment and drift reference.

## Files

| File | Deploys to | Purpose |
|---|---|---|
| `settings.json` | `~/.omlx/settings.json` | Sanitized live export of global server settings (credentials replaced with placeholders) |
| `model_settings.json` | `~/.omlx/model_settings.json` | Per-model aliases, TTLs, pinning, and sampling/context overrides |
| `persona-tools.patch` | `~/models/liax-kryos-1.1-35b-a3b/` | Tool guidance for the persona model's local Qwen4 renderer |

Intentionally **not** tracked: `stats.json`, `usage.sqlite3`, `logs/`,
`cache/` (telemetry/runtime state, regenerable), and `~/models/*` (weights).
Keep a separate copy of local MLX conversions: downloading the source model
alone does not restore the converted weights.

## Shared-memory policy

The server shares unified memory with ComfyUI. Pin a 50 GiB custom memory
guard on the 64 GiB host. Keep the prefill guard and chunked prefill enabled.
Use `scheduler.concurrent_priority: balanced` for decode fairness; the
concurrency setting limits each engine's batch, not all models together.

- Limit each engine to two concurrent requests. Serialize image generation
  (`batch_size=1`) and avoid overlapping it with long LLM prefills.
- Keep the SSD prefix cache enabled and the RAM hot cache disabled. GDN
  sidecars retain FP32 precision; keep native Qwen ANE prefill disabled. Enable
  native MTP for the two Qwen4-based chat models only. Do not attach an
  external VLM or DFlash drafter.
- Keep every model on demand. Agent and persona unload after twenty idle
  minutes; embedding, reranking, voice, and image unload after five.
- Default output budgets are 4K globally, 8K for persona, and 4K for agent.
  Client-supplied output limits override these defaults.
- Use a 128K context ceiling for agent and 64K for persona. Prefer a 32K
  client window for ordinary requests. The two chat models can evict each
  other under the shared memory guard; allow for cold loads when switching.
- ComfyUI keeps its five-minute idle unload and disabled previews.
  DynamicVRAM is not active on MPS.

In oMLX 0.8.5, `integrations.splash_ane_prefill: true` is the default prefill
option for the external Splash engine, not a server-wide ANE toggle.
`splash_path: null` allows launcher auto-discovery; it does not disable Splash.
oMLX selects an external engine for an explicit per-model `external_engine`
setting or a discovered GGUF model. Neither applies to the models served
here, so the exported Splash prefill default is inactive. The separate
`qwen35_ane_prefill_enabled` flag is `false` in every tracked model entry.

Both chat models use reviewed local Qwen4 tokenizer and chat-rendering code
(`trust_remote_code: true`). Keep the agent's PLE n-gram table resident;
offload the persona table to SSD to reduce memory pressure.

## Model plan

`model_alias` is the API-visible name and the chat backend's `openai.model`
override. The directory under `~/models/` remains the studio id accepted by
direct calls.

| Alias | Role | Studio id | Quant | TTL | Pinned |
|---|---|---|---|---|---|
| `embedding` | RAG recall, offline semantic clustering fallback | `qwen3-embedding-0.6b` | 0.6B / MLX | 5m | no |
| `persona` | Roleplay and character dialogue | `liax-kryos-1.1-35b-a3b` | 35B-A3B / MLX oQ4e | 20m | no |
| `agent` | AI-OPS automation, audits, MCP batches, open chat, and omni tasks | `qwen4-35b-a3b` | 35B-A3B / MLX oQ4e | 20m | no |
| `reranker` | Rerank and regression checks | `qwen3-reranker-0.6b` | 0.6B / MLX | 5m | no |
| `voice` | TTS and voice cloning | `voxcpm2` | 2B / MLX 4bit | 5m | no |
| `image` | Image generation | `qwen-image-2.1` | 7B / int8 safetensors | 5m | no |

Restore `persona` from the local MLX oQ4e conversion of
[ReXyleria/Liax-Kryos-1.1-35B-A3B](https://huggingface.co/ReXyleria/Liax-Kryos-1.1-35B-A3B/tree/b39442b2f927364f053b9728112a12bcbb3ac3bb).
Use group size 64, preserve the native MTP head, and keep the tokenizer,
processor and weight index alongside all seven shards. Do not install the
BF16 source under the serving ID. Review bundled Python before loading a
replacement. The model defaults to low reasoning effort and the upstream
chat sampling settings (temperature 0.8, top-p 0.95, top-k 20, repetition
penalty 1.05). Clients can override these defaults. `agent` remains the
server default.

`persona` is served through the agentgateway persona lane. The client-side
`uncensored` and `omni` lanes use the shared `agent` upstream alias; they have
no separate oMLX model entries. `qwen-image-2.1` is not discovered by oMLX
0.8.5.

## Persona tool calls

`tool_call_guidance` is a local `persona` template option, not an oMLX
server setting. When generation has one or more function definitions, the
renderer turns reasoning off and reminds the model to use native calls and
typed arguments on the latest user turn. A completed tool result can still
lead to a normal answer. Requests without tools (including `tool_choice: "none"`)
keep the normal reasoning setting. This is guidance, not constrained
decoding: clients must still validate the function name and arguments.

Stage the patch against a private copy of the **unmodified** converted model
code. Run from this directory on the Mac Studio:

```bash
persona="$HOME/models/liax-kryos-1.1-35b-a3b"
patch_file="$PWD/persona-tools.patch"
stage=$(mktemp -d) || exit 1
(
  set -eu
  cp "$persona"/{encoding,tokenization,processing}_qwen4.py "$stage/"
  cd "$stage"
  git apply --check "$patch_file"
  git apply "$patch_file"
  python3 -m py_compile *_qwen4.py
)
```

Stop on a failed check. Do not reapply the patch to an already patched
conversion. On replacement, review the new model code and stage the patch
again. Install all three staged files with mode `0600` alongside the weights
before enabling the option. Leave the `agent` model and oMLX app untouched.

## Initial restore

`settings.json` ships with `INJECT_AT_DEPLOY` placeholders, not usable
credentials. The oMLX desktop app auto-starts on login, so **inject secrets into
a private temp file first and install last**; never install the placeholder
file where the server can read it. All secrets live in 1Password (item `omlx`);
never commit them.

```bash
# on macstudio
install -m 600 model_settings.json ~/.omlx/model_settings.json

# 1. generate or fetch values
API_KEY="$(op item get omlx --fields api_key)"            # server API key (consumers: cluster ES studio-api-auth)
SECRET_KEY="$(op item get omlx --fields secret_key)"      # admin-session signing key (64 hex chars)
SUB_KEY="$(op item get omlx --fields sub_key)"            # admin sub-key shown in the dashboard

# a failed lookup must abort here, not install empty credentials over working ones
: "${API_KEY:?op lookup failed or empty}" "${SECRET_KEY:?op lookup failed or empty}" "${SUB_KEY:?op lookup failed or empty}"

# 2. inject into a private temp file (not ~/.omlx), without touching the repo
#    copy; secrets travel via stdin pipe (printf is a shell builtin) so they
#    never appear in process arguments visible to `ps`
tmp="$(mktemp -t omlx-settings)" && chmod 600 "$tmp"

# 3. install only on a clean python exit — a failed injection removes $tmp
#    and leaves the live settings.json untouched
if printf '%s\n' "$API_KEY" "$SECRET_KEY" "$SUB_KEY" | python3 -c '
import json, sys
api_key, secret_key, sub_key = [l.rstrip("\n") for l in sys.stdin]
d = json.load(open("settings.json"))
d["auth"]["api_key"], d["auth"]["secret_key"] = api_key, secret_key
for sk in d["auth"].get("sub_keys", []):
  sk["key"] = sub_key
json.dump(d, sys.stdout, indent=2)
' > "$tmp"; then
  install -m 600 "$tmp" ~/.omlx/settings.json && rm -f "$tmp"
else
  rm -f "$tmp"
  echo "injection failed — ~/.omlx/settings.json left untouched" >&2
fi
```

If the 1Password item is lost, rotate instead of recover: `uuidgen` for
`api_key`, `openssl rand -hex 32` for `secret_key`, then update the cluster
ExternalSecret item (`studio-api-auth`) and every consumer key.

## Apply after merge

Only deploy the merged revision. The desktop application must own the complete
server lifecycle. Use its menu-bar Start/Restart Server action, or the bundled
`~/.omlx/bin/omlx restart` command, which delegates to the desktop application's
private control socket. Do not start `python -m omlx.server`: that minimal entry
point does not wire the scheduler and SSD prefix cache from settings.
Do not install or enable a separate Brew service, LaunchAgent, or LaunchDaemon.
The normal `application.app.omlx.*` launchd entry for a desktop application is
expected and is not a separate server service.

Deployment order:

1. Read the live settings remotely and retain a private, mode-0600 backup of
   both JSON files on the host. For a persona renderer update, also back up
   all three original Python files outside the model directory. Never copy
   live credentials into the repository or command arguments.
2. Merge the tracked non-secret settings with the live `auth.api_key`,
   `auth.secret_key`, and complete `auth.sub_keys` list. Abort if credentials
   are missing or contain `INJECT_AT_DEPLOY`; do not replace them with tracked
   placeholders. Preserve the tracked authentication enforcement flags.
3. Parse both candidates before installing either. Write mode-0600 temporary
   files beside the live files. Keep the backups until verification completes.
4. Drain active requests, then atomically replace each changed model file and
   settings file. A restart interrupts all inference lanes. If the port-8000
   listener belongs to an unmanaged shell, terminate only that
   verified server process gracefully before starting the desktop-owned
   server. Do not kill every Python process.
5. Close duplicate desktop application instances, then use its Start/Restart
   Server action or the bundled `omlx restart` command. Do not fall back to a
   manual module process when the application cannot start; inspect the startup
   error instead.

Verify ownership as well as health:

- Exactly one port-8000 listener and one intended desktop application instance.
  Inspect the listener's executable and parent chain. Query the private
  `~/Library/Application Support/oMLX/control.sock` with
  `{"command":"status"}` followed by a newline: its running PID must match the
  listener. A visible menu-bar application or a healthy API alone is not proof
  of desktop ownership.
- The server uses the bundled full CLI `serve` path, not a Brew executable or
  the minimal `omlx.server` module. No standalone oMLX launchd service or Brew
  formula/cask owns the listener.
- The application can stop and start that listener, producing a new server PID
  without a second server appearing.
- Authenticated `/health` and `/v1/models` succeed; short inference, embedding,
  and reranking requests work. Test image generation separately in an idle
  window.
- For `persona`, check a single function with array and object arguments,
  selection between two functions, a final answer after a tool result, and
  plain chat with tools disabled. Check the actual streamed `tool_calls`
  and decoded argument types, not just the HTTP status.
- Confirm effective scheduler/cache initialization, not just the JSON file.
  Repeat a sufficiently long stable prefix across cache/snapshot boundaries
  and observe actual cache reuse. Check memory pressure, swap growth, and
  prefill rejection while exercising the intended concurrency.

Rollback: stop the desktop-owned server, restore the saved settings and any
changed model files together, and restart through the desktop application.
Stop deployment if authentication, tool calls, or image generation regress,
or if memory pressure/swap growth worsens. Keep the memory and authentication
guards enabled during rollback.

## Sync discipline

After changing settings on the server (Admin UI or
`PUT /admin/api/...`), copy the file back here and **re-strip** `auth.api_key`,
`auth.secret_key`, and `auth.sub_keys[].key` before committing.
