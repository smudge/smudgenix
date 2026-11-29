# idle-compact

Compacts an OpenCode session when you step away from it, so it doesn't happen
while you're in the middle of something. The fuller the context, the sooner it
compacts.

## Why

OpenCode's built-in auto-compaction runs when the context fills up to a fixed
point (by default, 85% of the model's window). That forces a tradeoff:

- **A low threshold** keeps context small, which means cheaper requests and
  sharper models. But it compacts in the middle of focused work and throws away
  detail you were actively using.
- **A high threshold** lets a working session run long. But a session you come
  back to later is still carrying all of its old history.

This plugin gets the benefits of both. The built-in threshold stays high, so
active work can use the whole window. When a session goes **idle** with a lot
of context, the plugin compacts it in the background so it's lean when you
return.

Timing is tied to the **prompt-cache lifetime (TTL)**. A summary written while
the cache is still warm reads the conversation at the cheap cache-read price.
One written after the cache expires pays full price for every token, and
saves nothing compared with simply resuming. So the plugin waits a while in
case you come back, which costs nothing while the cache lives, but compacts
before the cache expires.

If that window is missed, for example because the server restarted or the
plugin reloaded, it still compacts on a **cold** cache by default. That costs a
full re-read of the conversation, and it's wasted if you never return. But when
you do return, the session is already lean: no wait for a summary, no
first-turn re-read of the whole history, and a sharper model from then on.
Set `coldCompaction: false` to skip cold compactions instead.

## How it works

1. It watches `session.step.ended` events to track how much context each
   session's most recent request used (input + cached tokens + output).
2. When a session goes idle, it checks how full the context window is.
   Waits are measured from when the last request was **sent**, because that's
   when the cache timer started. On a 5-minute cache, a 3-minute reply has
   already used most of the window.
   - below `threshold` (20%) or `minTokens`: it does nothing;
   - at `threshold`: it compacts at `ttlFraction` (0.8) of the cache TTL;
   - between `threshold` and `fullAt`: the wait shrinks linearly;
   - at `fullAt` (80%) or above: it compacts as soon as the session goes idle.
3. Any new activity on the session cancels the pending compaction: a prompt, a
   new step, or another compaction.
4. When the wait ends, it requests a normal OpenCode compaction.
5. **A sweep** every `sweepInterval` (5 minutes, plus once 30 seconds after
   loading) checks idle top-level sessions active within `sweepWindow` (24
   hours). It catches sessions the live events missed: those idle before a
   restart or plugin reload, when in-memory state is lost. It reads context
   size from the session's stored messages, skips sessions already compacted
   or still running, and doesn't re-read a session that hasn't changed. One
   plugin instance does the sweeping, coordinated through plugin storage.

Each compaction request has an ID derived from the last reply, so the event
path, the sweep and duplicate plugin instances can never compact the same
context twice.

With a one-hour cache, for example:

| Context used | Wait before compacting |
| ---: | ---: |
| < 20% | never |
| 20% | 48 min |
| 35% | 36 min |
| 50% | 24 min |
| 65% | 12 min |
| ≥ 80% | none |

With a 5-minute cache the same curve runs from 4 minutes down to none.

### Where the TTL comes from

No configuration is needed. The shared `lib/cache-tracker.js` works it out, in
this order:

1. **Configured:** `settings.cache.ttl` on the model, then its provider (see
   [cache lifetime](https://opencode.ai/docs/models#cache-lifetime)).
2. **Learned:** when a request follows the previous one after a gap of a
   minute or more, its cache-read tokens show whether the cache survived that
   gap. Hits raise the lower bound and misses set an upper bound. Results are
   saved per model, with a per-provider fallback. A single miss is ignored,
   since a prompt change can look like expiry; it takes two.
3. **Assumed:** a model that caches (it has cache prices, or has been seen
   reading from cache) starts at `assumedTtl` (5 minutes, the common provider
   default). A model that never caches uses `uncachedTtl` (30 minutes), since
   there's no cache deadline to meet.
4. **Warming:** `settings.cache.warming` on a model or provider extends the
   lifetime to the warming duration. The top-level `warming` setting isn't
   visible to plugins, but its effect (hits after long gaps) is learned.

Run with `debug` on to see the TTL and its source for each decision, and each
hit or miss as it's learned.

Subagent sessions are skipped by default. The compaction itself is OpenCode's
normal one, so it uses `compaction.keep.tokens`, and the compaction-router
plugin if that's installed.

## Configuration

smudgenix enables it, with its defaults, on the OS (for the `opencode`
service) and in homes (for the servers their `opencode` starts). Set options
over those defaults with `smudgenix.ai.plugins.idle-compact.options`:

```nix
smudgenix.ai.plugins.idle-compact.options = {
  threshold = "30%";
  debug = true;
};
```

| Option | Default | Meaning |
| --- | --- | --- |
| `threshold` | `"20%"` | Share of the context window below which idle sessions are left alone. |
| `fullAt` | `"80%"` | Share at which an idle session is compacted immediately. |
| `ttlFraction` | `0.8` | At `threshold`, compact this far through the cache TTL, measured from the last request. |
| `coldCompaction` | `true` | Compact even after the cache has expired, at full input price. `false` skips instead. |
| `sweepInterval` | `"5m"` | How often to sweep for idle sessions the live events missed. |
| `sweepWindow` | `"24h"` | Only sweep sessions active within this window. This bounds what cold compaction can spend. |
| `assumedTtl` | `"5m"` | TTL for a caching model until one is learned. Accepts `ms`, `s`, `m`, `h`, `d`. |
| `uncachedTtl` | `"30m"` | Wait basis for models with no prompt cache. |
| `minTokens` | `30000` | Absolute floor. Small sessions are never compacted. Summaries already keep ~15k recent tokens, so compacting below about twice that gains little. |
| `subagents` | `false` | Also compact child (subagent) sessions. |
| `debug` | `false` | Log each decision (`[idle-compact] …`) to the service's output. Read it with `journalctl --user -g idle-compact`. |

To turn it off, set `smudgenix.ai.plugins.idle-compact.enable = false`.

Related built-in settings (under `compaction` in `opencode.jsonc`):

- `buffer`: when compaction is forced during active work (default `"15%"`
  kept free).
- `keep.tokens`: how much recent conversation is kept verbatim after a
  compaction.

## Caveats

- After a restart, the first sweep compacts every idle session from the last
  `sweepWindow` that's above the threshold, at cold-cache prices. Shorten
  `sweepWindow` to spend less.
- Past `fullAt`, compaction starts as soon as a turn ends, while you're still
  reading the reply. A message you send meanwhile waits for it to finish.
- Waits longer than your computer stays awake may not complete.
- Learning needs natural gaps. A model whose real cache lasts an hour is
  treated as 5 minutes until you come back to a session after more than 5
  minutes and the cache is still there. Sessions below the threshold teach it
  too, so this usually happens quickly.
- Learned data can't see why a cache missed. An MCP server change or a prompt
  edit mid-session looks like expiry. Errors push the estimate shorter, which
  means compacting slightly early rather than late.
- A compaction this plugin starts is real model usage. It's cheap while the
  cache is warm and costs a full re-read when it's cold, and it happens even if
  you never return to the session. That's the deliberate tradeoff.
