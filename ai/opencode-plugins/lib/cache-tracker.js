// Shared by the idle-compact and compaction-router plugins.
//
// Works out how long a model's prompt cache really lasts, and whether a session's cache
// is still warm, without configuration:
//
//   1. A `cache.ttl` set on the model or provider is used as-is.
//   2. Otherwise the lifetime is learned from your own sessions: when a request follows the
//      previous one after a gap, its cache-read tokens show whether the cache survived that
//      gap. Hits raise the lower bound, misses set an upper bound. Results persist.
//   3. Until there's data, a model that caches (it has cache prices, or has been seen
//      reading from cache) is assumed to keep it `assumedTtl` (5 minutes, the common
//      provider default). A model that never caches gets `uncachedTtl`, since there is
//      no cache to beat.
//   4. Warming set on a model or provider (`settings.cache.warming`) extends the lifetime
//      to the warming duration. Top-level `warming` can't be read by plugins, but its effect
//      (hits after long gaps) is learned like any other.

const UNITS = { ms: 1, s: 1000, m: 60000, h: 3600000, d: 86400000 }
export const parseDuration = (v) => {
  if (typeof v === "number") return v
  const m = /^\s*([\d.]+)\s*(ms|s|m|h|d)\s*$/.exec(String(v ?? ""))
  return m ? Number(m[1]) * UNITS[m[2]] : undefined
}
export const fmt = (ms) => (ms >= 60000 ? `${(ms / 60000).toFixed(1)}m` : `${(ms / 1000).toFixed(1)}s`)

// Gaps shorter than this say nothing about the cache lifetime.
const MIN_GAP = 60000
// Prompts smaller than this make the hit/miss ratio unreliable.
const MIN_PROMPT = 8000
const HIT_RATIO = 0.8
const MISS_RATIO = 0.3
const WARMING_DEFAULT = 30 * 60000

const promptOf = (t) => (t?.input ?? 0) + (t?.cache?.read ?? 0) + (t?.cache?.write ?? 0)
const hasCachePrice = (m) => (m?.cost ?? []).some((c) => c.cache?.read > 0)
const clamp = (x, lo, hi) => Math.min(Math.max(x, lo), hi)

// Event types the tracker needs. A plugin that subscribes itself can pass them to handle().
export const TRACKER_EVENTS = ["session.step.started", "session.step.ended", "session.compaction.ended", "session.deleted"]

// options.subscribe: false means the caller passes every TRACKER_EVENTS event to handle(),
// which keeps them in order with the caller's own event handling.
export function createCacheTracker(ctx, options = {}) {
  const assumedTtl = parseDuration(options.assumedTtl ?? "5m")
  const uncachedTtl = parseDuration(options.uncachedTtl ?? "30m")
  const log = options.log ?? (() => {})
  const PREFIX = "cache-ttl/"

  // Learned data, keyed "provider" and "provider/model":
  // { caches, maxHit, hits, misses: [smallest gaps…] }
  const learned = new Map()
  const loaded = (async () => {
    let after
    do {
      const page = await ctx.storage.scan({ prefix: PREFIX, after, limit: 200 })
      for (const { key, value } of page.entries) learned.set(key.slice(PREFIX.length), value)
      after = page.next
    } while (after)
  })().catch((e) => console.warn("[cache-tracker] load failed:", e?.message))

  const record = (key, update) => {
    const r = learned.get(key) ?? { caches: false, maxHit: 0, hits: 0, misses: [] }
    update(r)
    learned.set(key, r)
    ctx.storage.set(PREFIX + key, r).catch(() => {})
  }
  const observe = (model, fn) => {
    record(model.providerID, fn)
    record(`${model.providerID}/${model.id}`, fn)
  }

  // Per session: last request start, prompt size, tokens in context, and whether the
  // prefix was just reset (compaction) so the next request can't be judged.
  const sessions = new Map()
  const sessionState = (id) => {
    let s = sessions.get(id)
    if (!s) sessions.set(id, (s = {}))
    return s
  }

  const onStarted = (d) => {
    const s = sessionState(d.sessionID)
    s.pending = { started: d.started, model: d.model, agent: d.agent }
  }

  const onEnded = (d) => {
    const s = sessionState(d.sessionID)
    const cur = s.pending
    s.pending = undefined
    const t = d.tokens
    if (!t) return
    if (cur?.model && (t.cache?.read > 0 || t.cache?.write > 0)) observe(cur.model, (r) => (r.caches = true))

    const prev = s.last
    if (cur && prev && !s.reset && prev.model?.id === cur.model?.id &&
        prev.model?.providerID === cur.model?.providerID && prev.agent === cur.agent) {
      const gap = cur.started - prev.started
      if (gap >= MIN_GAP && prev.prompt >= MIN_PROMPT) {
        const ratio = (t.cache?.read ?? 0) / prev.prompt
        if (ratio >= HIT_RATIO) {
          observe(cur.model, (r) => {
            r.hits++
            r.maxHit = Math.max(r.maxHit, gap)
          })
          log(`cache hit after ${fmt(gap)} on ${cur.model.providerID}/${cur.model.id}`)
        } else if (ratio <= MISS_RATIO) {
          observe(cur.model, (r) => {
            r.misses = [...r.misses, gap].sort((a, b) => a - b).slice(0, 5)
          })
          log(`cache miss after ${fmt(gap)} on ${cur.model.providerID}/${cur.model.id}`)
        }
      }
    }

    s.reset = false
    s.tokens = promptOf(t) + (t.output ?? 0)
    s.stepID = d.assistantMessageID
    if (cur) s.last = { started: cur.started, model: cur.model, agent: cur.agent, prompt: promptOf(t) }
  }

  const onCompacted = (id) => {
    const s = sessionState(id)
    s.tokens = 0
    s.reset = true
  }

  const handle = (e) => {
    try {
      const id = e.data?.sessionID
      if (!id || !TRACKER_EVENTS.includes(e.type)) return
      if (e.type === "session.step.started") onStarted(e.data)
      else if (e.type === "session.step.ended") onEnded(e.data)
      else if (e.type === "session.compaction.ended") onCompacted(id)
      else sessions.delete(id)
    } catch (err) {
      console.error("[cache-tracker]", err)
    }
  }

  const controller = new AbortController()
  if (options.subscribe !== false)
    void (async () => {
      for await (const e of ctx.event.subscribe({ types: TRACKER_EVENTS, signal: controller.signal })) handle(e)
    })().catch((e) => !controller.signal.aborted && console.error("[cache-tracker] events:", e))

  const providerSettings = async (providerID) => {
    try {
      const p = await ctx.provider.get({ providerID })
      return (p?.data ?? p)?.settings
    } catch {
      return undefined
    }
  }

  // How long this model's cache lasts: { ttl, source, caches }.
  const estimate = async (model) => {
    await loaded
    const pset = await providerSettings(model.providerID)
    const warming = model.settings?.cache?.warming ?? pset?.cache?.warming
    const warmFor = warming === true ? WARMING_DEFAULT
      : warming && typeof warming === "object" ? (parseDuration(warming.duration) ?? WARMING_DEFAULT)
      : 0
    const withWarming = (r) => (warmFor > r.ttl ? { ...r, ttl: warmFor, source: `${r.source} + warming` } : r)

    const configured = parseDuration(model.settings?.cache?.ttl) ?? parseDuration(pset?.cache?.ttl)
    if (configured) return withWarming({ ttl: configured, source: "configured", caches: true })

    const own = learned.get(`${model.providerID}/${model.id}`)
    const r = own && (own.hits || own.misses.length) ? own : learned.get(model.providerID)
    const caches = Boolean(own?.caches || learned.get(model.providerID)?.caches || hasCachePrice(model))
    if (!caches) return { ttl: uncachedTtl, source: "no prompt cache seen", caches: false }

    const lower = r?.maxHit || 0
    const upper = r?.misses?.length >= 2 ? r.misses[1] : undefined // one miss could be a fluke
    let ttl = assumedTtl
    if (upper !== undefined) ttl = lower && lower < upper ? clamp(assumedTtl, lower, upper) : Math.min(assumedTtl, upper)
    else if (lower) ttl = Math.max(assumedTtl, lower)
    const source = r && (r.hits || r.misses.length)
      ? `learned from ${r.hits} hit(s), ${r.misses.length} miss(es)${r === own ? "" : " on this provider"}`
      : "assumed"
    return withWarming({ ttl, source, caches: true })
  }

  return {
    handle,
    // { tokens, lastStarted, stepID } for a session, from live events.
    session: (id) => {
      const s = sessions.get(id)
      return { tokens: s?.tokens ?? 0, lastStarted: s?.last?.started, stepID: s?.stepID }
    },
    estimate,
    // Whether the session's cache is still alive: { warm, expiresAt, ttl, source, caches }.
    async warmth(sessionID, model) {
      const e = await estimate(model)
      const started = sessions.get(sessionID)?.last?.started
      if (!started) return { ...e, warm: undefined }
      const expiresAt = started + e.ttl
      return { ...e, expiresAt, warm: Date.now() < expiresAt }
    },
    dispose: () => controller.abort(),
  }
}
