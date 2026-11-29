# compaction-router

Chooses which model writes each compaction summary using rules instead of a
hardcoded model name. It keeps working as models, providers and plans change.

## Why

When a session is compacted, a model reads the whole conversation and writes a
summary of it. There are three obvious choices for that model: the session's
own model, a fixed "good" model, or a cheaper one. Each has a catch:

- **Prompt caching usually favors the session's own model.** The conversation
  is already in its cache, so the summary request reads it at the cache-read
  price. Any other model pays full price for every input token. A cheaper model
  only saves money when its *uncached* input price is below the session model's
  *cached* price. Sonnet is cheaper per token than Opus, but it costs about 4×
  as much to summarize an Opus session.
- **Summary errors compound.** The agent can't tell which parts of a summary
  came from real tool output and which the summarizer made up. In one study,
  83% of failed runs traced back to acting on an unsupported summary entry
  ([arXiv 2610.20927](https://arxiv.org/abs/2610.20927)). A cheap model that
  invents things is a false economy.
- **Small models can summarize well**, keeping over 95% of a large model's
  accuracy ([ACON, arXiv 2510.00615](https://arxiv.org/abs/2510.00615)). But
  in that study they had been tuned for the job, so it doesn't prove a stock
  small model will do as well.
- **Hardcoding a model** (`agents.compaction.model`) applies one model to every
  session, and it breaks when that model is retired or your plan changes.

## The rules

At each compaction, including idle-compact's and OpenCode's built-in
near-limit one:

1. **Keep the session model** if it has no per-token prices (plan or
   subscription billing), uses native provider compaction, or has no
   cache-read price.
2. **Otherwise, consider other models from the same provider** (so the same
   plan and credentials). A candidate must:
   - support tools and every input type the session model accepts;
   - have room for the conversation;
   - be released no more than `maxAgeMonths` before the session model;
   - not be deprecated or disabled;
   - have an **uncached input price below the session model's cache-read
     price**, at the price tier for the current conversation size (some
     models charge more above a context threshold). If the session's cache
     has **already expired**, the session model has no cache advantage, so the
     bar becomes its full input price instead. That lets a cheaper sibling
     handle cold compactions, such as the one OpenCode runs at your first
     prompt after a long break. Cache lifetimes are detected and learned by
     the shared `lib/cache-tracker.js`; see the idle-compact README;
   - pass the faithfulness gate and the capability floor (below);
   - come from the same lab, unless `crossLab` allows otherwise. OpenRouter
     hosts every lab under one provider.
3. **Pick the most capable candidate**, not the cheapest. Older releases in a
   model family (OpenCode's `family` field) are dropped when a newer one
   qualifies, since older models are sometimes priced higher. Candidates are ranked
   by Intelligence Index when every candidate has one; otherwise by output
   price, since a lab's prices track its own capability tiers. Ties go to the
   most recent release.
4. **If no candidate qualifies, keep the session model.**

## Where "capability" comes from

Data is fetched once a day, cached, and matched to models by normalized name
(`claude-haiku-5.5`, `anthropic/claude-haiku-5-5-20260101` and
`Claude Haiku 5.5 (high)` are treated as the same model). Requests carry no
information about you or your sessions.

- **[Vectara hallucination leaderboard](https://github.com/vectara/hallucination-leaderboard)**
  (no key): how often each model adds unsupported claims when summarizing a
  document. That's the failure mode above, so it's used as a **gate**: a
  candidate can't hallucinate more than `hallucinationTolerance` points more
  than the session model. It isn't used for ranking, because it measures short
  documents, and small models that write terse summaries score better than
  frontier models.
- **[Artificial Analysis](https://artificialanalysis.ai)** Intelligence Index
  (optional free key, 100 requests/day; this plugin uses 1–3 a day): a general
  capability score. It's used for **ranking** and for the floor
  (`minIntelligenceRatio`). Without a key, ranking falls back to output price.
  Data provided by Artificial Analysis.

To enable Artificial Analysis, get a free key and save it:

```sh
mkdir -p ~/.config/opencode/secrets
printf '%s' 'YOUR_KEY' > ~/.config/opencode/secrets/artificial-analysis-key
chmod 600 ~/.config/opencode/secrets/artificial-analysis-key
```

## Configuration

smudgenix enables it on the OS (for the `opencode` service) and in homes (for
the servers their `opencode` starts), and reads the key from the file above.
Set options over its defaults with
`smudgenix.ai.plugins.compaction-router.options`:

```nix
smudgenix.ai.plugins.compaction-router.options.dryRun = true;
```

| Option | Default | Meaning |
| --- | --- | --- |
| `artificialAnalysisKey` | `""` (smudgenix: `"{file:~/.config/opencode/secrets/artificial-analysis-key}"`) | Artificial Analysis API key. Use `{file:…}` or `{env:…}`; empty disables it. |
| `hallucinationTolerance` | `2` | Percentage points of hallucination rate a candidate may add over the session model. |
| `maxHallucinationRate` | `null` | Optional absolute cap, in percent. |
| `minIntelligenceRatio` | `0.5` | Candidate's Intelligence Index must be at least this fraction of the session model's. |
| `crossLab` | `"scored"` | Allow other labs' models: `"scored"` (only when both models have scores on both leaderboards), `"never"`, or `"always"`. |
| `maxAgeMonths` | `18` | How much older than the session model a candidate may be. |
| `assumedTtl` | `"5m"` | Cache lifetime assumed until one is learned. |
| `refreshHours` | `24` | How often to refetch leaderboard data. |
| `dryRun` | `false` | Log the choice but never switch models. A good first step on a per-token plan. |
| `debug` | `false` | Log each decision (`[compaction-router] …`) to the service's output. Read it with `journalctl --user -g compaction-router`. |

To turn it off, set `smudgenix.ai.plugins.compaction-router.enable = false`.

## Caveats

- It relies on OpenCode's `experimental.model.resolve` hook, which may change.
  If the hook stops working, compaction falls back to the session model.
- Conversation size is tracked from live events. Right after a server restart,
  it assumes the conversation is 85% of the window. That pushes choices toward
  keeping the session model.
- Name matching is heuristic. A model that doesn't match a leaderboard entry
  is treated as "unknown": it passes the gates and is ranked by price.
- The leaderboards measure proxies, not agent-transcript compaction itself.
  The rules are deliberately conservative: when in doubt, keep the session
  model.
