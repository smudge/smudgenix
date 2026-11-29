// idle-compact: compact a session while you're away from it, not while you're working,
// so you come back to a lean, already-summarized session. See README.md next to this file.

import { createCacheTracker, fmt, parseDuration, TRACKER_EVENTS } from "../lib/cache-tracker.js"

const DEFAULTS = {
  // Don't compact idle sessions below this share of the model's context window.
  threshold: "20%",
  // At or above this share, compact as soon as the session goes idle.
  fullAt: "80%",
  // While the cache is warm: at `threshold`, compact this fraction of the way through the
  // cache lifetime (measured from the last request), shrinking linearly to zero at `fullAt`.
  ttlFraction: 0.8,
  // If the cache has expired before the session was compacted, compact anyway (at full
  // input price) rather than leave it for your next prompt. Set false to skip instead.
  coldCompaction: true,
  // Cache lifetime to assume for a model that caches, until one is learned.
  assumedTtl: "5m",
  // "Lifetime" for a model with no prompt cache: just how long to wait.
  uncachedTtl: "30m",
  // Never compact below this many tokens, whatever the percentages say. Summaries keep
  // ~15k recent tokens (compaction.keep.tokens), so tiny sessions gain little.
  minTokens: 30000,
  // How often to sweep for idle sessions the event path missed (plugin reloads, restarts).
  sweepInterval: "5m",
  // Only sweep sessions active within this window. Older sessions are left alone.
  sweepWindow: "24h",
  // Also compact subagent (child) sessions.
  subagents: false,
  // Log decisions to the service's output.
  debug: false,
}

const ACTIVITY = new Set([
  "session.execution.started",
  "session.inbox.enqueued",
  "session.step.started",
  "session.compaction.started",
])

const parseShare = (v) => {
  const m = /^\s*([\d.]+)\s*%\s*$/.exec(String(v))
  return m ? Number(m[1]) / 100 : Number(v)
}
const promptOf = (t) => (t?.input ?? 0) + (t?.cache?.read ?? 0) + (t?.cache?.write ?? 0)
const listOf = (res) => (Array.isArray(res) ? res : (res?.data ?? []))

export default {
  id: "idle-compact",
  async setup(ctx) {
    const opts = { ...DEFAULTS, ...(ctx.options ?? {}) }
    const start = parseShare(opts.threshold)
    const full = Math.max(parseShare(opts.fullAt), start)
    const sweepEvery = parseDuration(opts.sweepInterval) ?? 5 * 60000
    const sweepWindow = parseDuration(opts.sweepWindow) ?? 24 * 3600000
    const instance = Math.random().toString(36).slice(2)
    const log = (...a) => opts.debug && console.info("[idle-compact]", ...a)
    const tracker = createCacheTracker(ctx, {
      assumedTtl: opts.assumedTtl,
      uncachedTtl: opts.uncachedTtl,
      log: (m) => log(m),
      subscribe: false, // fed from the loop below, so it's up to date before each idle event
    })

    // sessionID -> { timer, gen, planned }
    const pending = new Map()
    const entry = (id) => {
      let p = pending.get(id)
      if (!p) pending.set(id, (p = { timer: undefined, gen: 0, planned: false }))
      return p
    }
    // Cancel a pending timer, and invalidate any plan still being computed.
    const cancel = (id) => {
      const p = pending.get(id)
      if (!p) return
      p.gen++
      p.planned = false
      if (p.timer) clearTimeout(p.timer)
      p.timer = undefined
    }

    const modelInfo = async (ref) => {
      if (!ref) return undefined
      const models = listOf(await ctx.model.list())
      return models.find((x) => x.providerID === ref.providerID && x.id === ref.id)
    }

    // Context size, last request time and model, from live events when we have them,
    // otherwise from the session's stored context (after a reload or restart).
    const snapshot = async (sessionID, info) => {
      const live = tracker.session(sessionID)
      if (live.tokens) return { ...live, model: info?.model }
      const messages = listOf(await ctx.session.context({ sessionID }))
      let assistant, compactedAfter = false
      for (const m of messages) {
        if (m.type === "assistant" && m.tokens) (assistant = m), (compactedAfter = false)
        else if (m.type === "compaction" && m.status === "completed" && assistant) compactedAfter = true
      }
      if (!assistant || compactedAfter) return { tokens: 0 }
      return {
        tokens: promptOf(assistant.tokens) + (assistant.tokens.output ?? 0),
        lastStarted: assistant.time?.created,
        stepID: assistant.id,
        model: assistant.model ?? info?.model,
      }
    }

    const compactNow = (sessionID, stepID, why) => {
      log(sessionID, `compacting: ${why}`)
      // A deterministic ID makes the request idempotent, so duplicate plugin instances,
      // sweeps or retries can't queue a second compaction of the same context.
      const id = `msg_idlecompact_${String(stepID ?? Date.now()).replace(/^msg_/, "")}`
      return ctx.session.compact({ sessionID, id }).catch((err) => console.error("[idle-compact]", sessionID, err))
    }

    // Decide whether and when to compact an idle session.
    const plan = async (sessionID, source) => {
      const p = entry(sessionID)
      const gen = p.gen
      const session = await ctx.session.get({ sessionID })
      const info = session?.data ?? session
      if (info?.parentID && !opts.subagents) return log(sessionID, "subagent session; skipping")

      const { tokens, lastStarted, stepID, model: ref } = await snapshot(sessionID, info)
      if (!tokens) return log(sessionID, `${source}: nothing to compact since the last compaction`)
      const model = await modelInfo(ref)
      if (!model) return log(sessionID, `model ${ref?.providerID}/${ref?.id} not found; skipping`)
      const limit = model.limit?.input ?? model.limit?.context
      if (!limit) return log(sessionID, "unknown context window; skipping")
      const used = tokens / limit
      const pct = `${(used * 100).toFixed(1)}% of ${limit}`
      if (tokens < opts.minTokens || used < start) return log(sessionID, `${source}: ${tokens} tokens (${pct}) below threshold`)

      const { ttl, source: ttlSource, caches } = await tracker.estimate(model)
      const now = Date.now()
      if (p.gen !== gen) return // activity arrived while we were looking things up
      p.planned = true

      const cold = caches && lastStarted && now >= lastStarted + ttl
      if (cold) {
        if (!opts.coldCompaction) return log(sessionID, `cache expired (TTL ${fmt(ttl)}, ${ttlSource}); skipping`)
        return compactNow(sessionID, stepID, `${tokens} tokens (${pct}); cache expired (TTL ${fmt(ttl)}, ${ttlSource})`)
      }
      // Warm, or no cache: follow the curve. A cache timer starts when the request is
      // sent, so a long reply eats into it.
      const scale = full > start ? Math.min(1, Math.max(0, (full - used) / (full - start))) : 0
      const from = caches && lastStarted ? lastStarted : now
      const delay = Math.max(0, Math.round(from + ttl * opts.ttlFraction * scale - now))
      const why = `${tokens} tokens (${pct}); TTL ${fmt(ttl)} (${ttlSource})`
      if (delay === 0) return compactNow(sessionID, stepID, why)
      log(sessionID, `${source}: ${why}; compacting in ${fmt(delay)} if still idle`)
      p.timer = setTimeout(() => {
        p.timer = undefined
        compactNow(sessionID, stepID, why)
      }, delay)
    }

    // ---- sweep: catch idle sessions the event path missed ------------------------------
    // One instance holds a lease in shared plugin storage and does the sweeping.
    const holdLease = async () => {
      const lease = await ctx.storage.get("sweep-lease")
      const now = Date.now()
      // A lease from another server process (e.g. before a restart) is stale.
      const live = lease?.until > now && lease?.pid === process.pid
      if (live && lease.owner !== instance) return false
      await ctx.storage.set("sweep-lease", { owner: instance, pid: process.pid, until: now + sweepEvery * 2 })
      return true
    }
    // sessionID -> time.updated when last swept, so unchanged sessions aren't re-read.
    const swept = new Map()
    const sweep = async () => {
      if (!(await holdLease())) return
      // (The plugin client rejects the HTTP API's string filters such as parentID "null",
      // so subagent and archived sessions are filtered here instead.)
      const res = await ctx.session.list({ order: "desc", limit: 100 })
      const since = Date.now() - sweepWindow
      for (const s of listOf(res)) {
        if ((s.time?.updated ?? 0) < since) continue
        if (s.time?.archived) continue
        if (s.parentID && !opts.subagents) continue
        const busy = s.time?.busy ?? 0
        if (busy > (s.time?.idle ?? 0)) continue // running now; the idle event will handle it
        if (pending.get(s.id)?.planned) continue // already handled by the event path
        if (swept.get(s.id) === s.time?.updated) continue // unchanged since the last sweep
        swept.set(s.id, s.time?.updated)
        await plan(s.id, "sweep").catch((err) => console.error("[idle-compact] sweep", s.id, err))
      }
    }
    const sweepSoon = setTimeout(() => sweep().catch((e) => console.error("[idle-compact] sweep", e)), Math.min(30000, sweepEvery))
    const sweepTimer = setInterval(() => sweep().catch((e) => console.error("[idle-compact] sweep", e)), sweepEvery)

    // ---- live events ---------------------------------------------------------------------
    const controller = new AbortController()
    const types = [...new Set([...ACTIVITY, ...TRACKER_EVENTS, "session.idle"])]
    void (async () => {
      for await (const event of ctx.event.subscribe({ types, signal: controller.signal })) {
        const sessionID = event.data?.sessionID
        if (!sessionID) continue
        tracker.handle(event)
        if (event.type === "session.step.ended" || event.type === "session.compaction.ended") continue
        cancel(sessionID)
        if (event.type === "session.idle") {
          log(sessionID, "idle")
          plan(sessionID, "idle").catch((err) => console.error("[idle-compact]", sessionID, err))
        } else if (event.type === "session.deleted") pending.delete(sessionID)
      }
    })().catch((err) => {
      if (!controller.signal.aborted) console.error("[idle-compact] event stream ended", err)
    })

    log(
      `loaded; compacting idle sessions from ${start * 100}% (at ${opts.ttlFraction}×TTL) to ${full * 100}% (immediately);`,
      `cold compaction ${opts.coldCompaction ? "on" : "off"}; sweeping every ${fmt(sweepEvery)}`,
    )
    return () => {
      controller.abort()
      tracker.dispose()
      clearTimeout(sweepSoon)
      clearInterval(sweepTimer)
      for (const id of pending.keys()) cancel(id)
    }
  },
}
