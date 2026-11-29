// compaction-router: pick the model that writes each compaction summary by rule,
// not by name. See README.md next to this file.

import { createCacheTracker, fmt } from "../lib/cache-tracker.js"

const DEFAULTS = {
  // A candidate must be released no more than this many months before the session model.
  maxAgeMonths: 18,
  // Faithfulness gate (Vectara hallucination leaderboard): a candidate may hallucinate at
  // most this many percentage points more than the session model. Unknown rates pass.
  hallucinationTolerance: 2,
  // Optional absolute cap on a candidate's hallucination rate, in percent.
  maxHallucinationRate: null,
  // Capability floor (Artificial Analysis): a candidate's Intelligence Index must be at
  // least this fraction of the session model's, when both are known.
  minIntelligenceRatio: 0.5,
  // Whether to consider models from a different lab (e.g. a Meta model for a Claude session
  // on OpenRouter). "scored": only when both models have leaderboard scores to compare,
  // since prices aren't comparable across labs. "never" or "always" also accepted.
  crossLab: "scored",
  // Artificial Analysis free API key. Optional; without it, capability falls back to price.
  artificialAnalysisKey: "",
  // Refresh leaderboard data this often.
  refreshHours: 24,
  // Prompt-cache lifetime to assume until one is learned (see lib/cache-tracker.js).
  assumedTtl: "5m",
  // Log decisions but never switch models.
  dryRun: false,
  debug: false,
}

const VECTARA_URL = "https://raw.githubusercontent.com/vectara/hallucination-leaderboard/main/README.md"
const AA_URL = "https://artificialanalysis.ai/api/v2/language/models/free"
const MONTH = 30 * 24 * 3600 * 1000

// Reduce a model name or ID to a key that lines up across providers and leaderboards:
// "openrouter/anthropic/claude-haiku-5.5", "claude-haiku-5-5-20260101" and
// "Claude Haiku 5.5 (high)" all become "claude-haiku-5-5".
const normalize = (s) =>
  String(s ?? "")
    .toLowerCase()
    .split("/")
    .pop()
    .replace(/:.*$/, "")
    .replace(/\(.*?\)/g, "")
    .replace(/[._\s]+/g, "-")
    .replace(/-(\d{8}|\d{4}-\d{2}-\d{2})$/, "")
    .replace(/-(preview|latest|instruct|exp)$/g, "")
    .replace(/-+/g, "-")
    .replace(/^-|-$/g, "")

const keysOf = (m) => [...new Set([m.modelID, m.id, m.name].filter(Boolean).map(normalize))]
const lookup = (table, m) => {
  for (const k of keysOf(m)) if (table[k] !== undefined) return table[k]
  return undefined
}

// The price entry that applies at a given conversation size (costs can be tiered by context).
const priceAt = (model, tokens) => {
  const tiers = model.cost ?? []
  let pick = tiers.find((c) => !c.tier)
  for (const c of tiers)
    if (c.tier?.type === "context" && tokens >= c.tier.size && (!pick?.tier || c.tier.size > pick.tier.size)) pick = c
  return pick
}
const hasPrices = (model) => (model.cost ?? []).some((c) => c.input > 0 || c.output > 0)
const inputLimit = (m) => m.limit?.input ?? m.limit?.context ?? 0
// The lab that made a model. Aggregators (OpenRouter etc.) prefix IDs with it: "anthropic/claude-…".
const labOf = (m) => {
  const id = String(m.modelID ?? m.id ?? "")
  return id.includes("/") ? id.split("/")[0].toLowerCase() : String(m.canonical ?? m.providerID).toLowerCase()
}

export default {
  id: "compaction-router",
  async setup(ctx) {
    const opts = { ...DEFAULTS, ...(ctx.options ?? {}) }
    const log = (...a) => opts.debug && console.info("[compaction-router]", ...a)

    // ---- leaderboard data, cached in plugin storage ------------------------------------
    let data = (await ctx.storage.get("leaderboards")) ?? { fetchedAt: 0, hallucination: {}, intelligence: {} }

    const fetchVectara = async () => {
      const res = await fetch(VECTARA_URL, { signal: AbortSignal.timeout(15000) })
      if (!res.ok) throw new Error(`vectara ${res.status}`)
      const table = {}
      for (const line of (await res.text()).split("\n")) {
        const m = /^\|([^|]+)\|\s*([\d.]+)\s*%\s*\|/.exec(line)
        if (m) table[normalize(m[1])] = Number(m[2])
      }
      return table
    }

    const fetchAA = async () => {
      if (!opts.artificialAnalysisKey) return {}
      const table = {}
      for (let page = 1; page <= 10; page++) {
        const res = await fetch(`${AA_URL}?page=${page}`, {
          headers: { "x-api-key": opts.artificialAnalysisKey },
          signal: AbortSignal.timeout(15000),
        })
        if (!res.ok) throw new Error(`artificial analysis ${res.status}`)
        const body = await res.json()
        for (const m of body.data ?? []) {
          const score = m.evaluations?.artificial_analysis_intelligence_index
          if (typeof score !== "number") continue
          // Several entries per model (one per reasoning effort): keep the best.
          for (const k of new Set([normalize(m.slug), normalize(m.name)]))
            if (k && !(table[k] >= score)) table[k] = score
        }
        if (!body.pagination?.has_more) break
      }
      return table
    }

    const refresh = async () => {
      const [h, i] = await Promise.allSettled([fetchVectara(), fetchAA()])
      if (h.status === "rejected") console.warn("[compaction-router] hallucination data:", h.reason?.message)
      if (i.status === "rejected") console.warn("[compaction-router] intelligence data:", i.reason?.message)
      data = {
        fetchedAt: Date.now(),
        keyTag,
        hallucination: h.status === "fulfilled" ? h.value : data.hallucination,
        intelligence: i.status === "fulfilled" ? i.value : data.intelligence,
      }
      await ctx.storage.set("leaderboards", data)
      log(
        `leaderboards refreshed: ${Object.keys(data.hallucination).length} hallucination,`,
        `${Object.keys(data.intelligence).length} intelligence entries`,
      )
    }
    // A short fingerprint of the key, so adding or changing it triggers a refresh.
    let keyTag = 0
    for (const ch of String(opts.artificialAnalysisKey)) keyTag = (keyTag * 31 + ch.charCodeAt(0)) | 0
    const maybeRefresh = () => {
      const stale = Date.now() - data.fetchedAt >= opts.refreshHours * 3600 * 1000
      if (!stale && data.keyTag === keyTag) return
      data.keyTag = keyTag
      data.fetchedAt = Date.now() // claim it so concurrent calls don't all fetch
      refresh().catch((e) => console.warn("[compaction-router] refresh failed:", e?.message))
    }
    maybeRefresh()
    const timer = setInterval(maybeRefresh, 3600 * 1000)

    // ---- conversation size and cache warmth, from the shared tracker ------------------
    const tracker = createCacheTracker(ctx, { assumedTtl: opts.assumedTtl, log: (m) => log(m) })

    // ---- the rules --------------------------------------------------------------------
    const choose = (current, models, size, warm) => {
      const keep = (why) => ({ model: undefined, why })
      if (current.settings?.compaction?.type === "native") return keep("native compaction")
      if (!hasPrices(current)) return keep("session model has no per-token prices (plan billing)")

      // While the cache is warm, the session model reads the conversation at its cache-read
      // price; once it has expired, it pays full input price like any other model.
      const bar = warm === false ? priceAt(current, size)?.input : priceAt(current, size)?.cache?.read
      const barLabel = warm === false ? "uncached input (cache expired)" : "cache-read"
      if (!(bar > 0)) return keep(`session model has no ${barLabel} price`)

      const curH = lookup(data.hallucination, current)
      const curI = lookup(data.intelligence, current)
      const needInputs = current.capabilities?.input ?? []
      const oldest = (current.time?.released ?? 0) - opts.maxAgeMonths * MONTH

      const candidates = models.filter((m) => {
        if (m.providerID !== current.providerID || m.id === current.id) return false
        if (labOf(m) !== labOf(current)) {
          if (opts.crossLab === "never") return false
          if (opts.crossLab !== "always") {
            const scored = (x) =>
              lookup(data.intelligence, x) !== undefined && lookup(data.hallucination, x) !== undefined
            if (!scored(m) || !scored(current)) return false
          }
        }
        if (m.type && m.type !== "chat") return false
        if (m.enabled === false || m.status === "deprecated") return false
        if (!m.capabilities?.tools) return false
        if (!needInputs.every((x) => m.capabilities?.input?.includes(x))) return false
        if (inputLimit(m) < size * 1.1 + 16000) return false
        if ((m.time?.released ?? 0) < oldest) return false
        if (!hasPrices(m)) return false
        // The cost rule: uncached input on the candidate must beat the session model's price.
        if (!(priceAt(m, size)?.input < bar)) return false
        const h = lookup(data.hallucination, m)
        if (h !== undefined && curH !== undefined && h > curH + opts.hallucinationTolerance) return false
        if (h !== undefined && opts.maxHallucinationRate != null && h > opts.maxHallucinationRate) return false
        const i = lookup(data.intelligence, m)
        if (i !== undefined && curI !== undefined && i < curI * opts.minIntelligenceRatio) return false
        return true
      })
      // A family's older releases are superseded by its newer ones, even when they're priced
      // higher, so keep only the candidates within a month of the newest in their family.
      const newest = {}
      for (const m of candidates) if (m.family) newest[m.family] = Math.max(newest[m.family] ?? 0, m.time?.released ?? 0)
      const current_ = candidates.filter((m) => !m.family || (m.time?.released ?? 0) >= newest[m.family] - MONTH)
      candidates.length = 0
      candidates.push(...current_)
      if (!candidates.length) return keep(`no candidate beats the session model's ${barLabel} price and passes the gates`)

      // Rank by Intelligence Index when every candidate has one; otherwise by output price
      // (a provider's own pricing tracks its capability tiers), then by recency.
      const allScored = candidates.every((m) => lookup(data.intelligence, m) !== undefined)
      const score = (m) => (allScored ? lookup(data.intelligence, m) : (priceAt(m, 0)?.output ?? 0))
      candidates.sort((a, b) => score(b) - score(a) || (b.time?.released ?? 0) - (a.time?.released ?? 0))
      const best = candidates[0]
      return {
        model: best,
        why:
          `${candidates.length} candidate(s), ranked by ${allScored ? "intelligence index" : "output price"}; ` +
          `input $${priceAt(best, size)?.input}/M vs session ${barLabel} $${bar}/M`,
      }
    }

    const hook = await ctx.session.hook("experimental.model.resolve", async (event) => {
      if (event.kind !== "compaction") return
      try {
        const res = await ctx.model.list()
        const models = Array.isArray(res) ? res : (res?.data ?? [])
        const current = models.find((m) => m.providerID === event.model.providerID && m.id === event.model.id)
        if (!current) return log(event.sessionID, "session model not found; keeping it")
        const size = tracker.session(event.sessionID).tokens || Math.round(inputLimit(current) * 0.85)
        // Unknown warmth (e.g. after a restart) is treated as warm, which favors the session model.
        const w = await tracker.warmth(event.sessionID, current)
        log(event.sessionID, `cache ${w.warm === false ? "expired" : w.warm ? "warm" : "unknown"}; TTL ${fmt(w.ttl)} (${w.source})`)
        const { model, why } = choose(current, models, size, w.warm)
        if (!model) return log(event.sessionID, `keeping ${current.providerID}/${current.id}: ${why}`)
        log(event.sessionID, `${opts.dryRun ? "[dry run] would use" : "using"} ${model.providerID}/${model.id}: ${why}`)
        if (!opts.dryRun) event.model = { providerID: model.providerID, id: model.id }
      } catch (e) {
        console.error("[compaction-router] keeping session model after error:", e)
      }
    })

    log(
      `loaded${opts.dryRun ? " (dry run)" : ""};`,
      `cached ${Object.keys(data.hallucination).length} hallucination,`,
      `${Object.keys(data.intelligence).length} intelligence entries`,
      data.fetchedAt ? `from ${new Date(data.fetchedAt).toISOString()}` : "(none yet)",
    )
    return async () => {
      tracker.dispose()
      clearInterval(timer)
      await hook.dispose()
    }
  },
}
