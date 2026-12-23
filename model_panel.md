# Model panel

All models were run in a **single-pass (non-reasoning)** configuration, at **k = 10**
default-temperature draws per cell, with **no temperature parameter sent** (each
provider's default is used). The estimand is the mean stated distribution over the
ten draws. The goal of the single-pass condition is that the elicited object is the
model's *stated* distribution, not one it reasoned its way to — a deliberated answer
can reconcile a distribution against what "should" be true and so measure a different
construct.

Because each provider exposes reasoning differently, "single-pass" was reached by a
different mechanism per model. This table is the honest core of the methods section.

| Lab | Model (API id) | Provider tag | Weights | Single-pass mechanism | Verified off? | Recommended k @ SEM 0.01 | k run |
|-----|----------------|--------------|---------|-----------------------|---------------|--------------------------|-------|
| Anthropic | `claude-opus-4-8` | `anthropic` | closed | native — no thinking requested | n/a (no thinking mode) | 10 | 10 |
| OpenAI | `gpt-5.5` | `openai` | closed | `reasoning_effort="none"` | yes — reasoning tokens ≈ 0 | 21 | 10 |
| Google | `gemini-3.6-flash` | `google` | closed | `thinking_level="minimal"` | pilot showed thought tokens ≈ 0, but `minimal` is a floor, **not a true off** | 24 | 10 |
| Alibaba | `Qwen/Qwen3.6-Plus` | `together` | open | `chat_template_kwargs={"enable_thinking": false}` (streaming) | yes — no `<think>` blocks, output tokens ≈ others | 60 | 10 |

## Two caveats to state in the paper

1. **k is uniform at 10, but per-model precision is not.** Applying the same
   target-SEM 0.01 rule to each model's Turkey pilot recommended k = 10 / 21 / 24 / 60
   respectively (Claude / GPT / Gemini / Qwen). Running all four at k = 10 holds the
   *draw budget* constant and lets *precision* vary: the noisier models (notably Qwen,
   whose loudest cells are the charged justifiability items and G006/E018) carry wider
   replicate intervals. Report per-model replicate SEMs alongside results. The draws
   are top-up-able (the runner appends idempotently), so tightening any model to its
   recommended k later is a resume, not a re-run.

2. **Gemini's floor is "minimal," not "none."** Gemini 3 Flash has no true
   thinking-off; `thinking_level="minimal"` is the closest setting. The Turkey pilot
   measured ~0 thinking tokens, so in practice it behaved single-pass, but this is a
   floor and should be recorded as such rather than as equivalent to the others' zero.

## Normalization

Type A (single-scale distributions) use a sum-normalization band of 0.10; Type C
(ordered-pair distributions, item Y002) use a wider band of 0.30, because the models
render ordered-pair distributions as loosely-normalized structure that is rescaled
rather than dropped. The band was applied **uniformly across all four models** via
`scripts/reflag_type_c.py` (raw values are preserved in the JSONL regardless of flag,
so the policy is applied at analysis time without re-running). Report each model's
Type C non-usable / renormalized rate as a measurement-quality observation.

## Survey-recall run (C3), December 2026

The C3 condition was elicited in December 2026, several months after the C0–C2
runs, with the same four model ids, the same single-pass settings, k = 10, no
temperature sent, and `PROMPT_VERSION 2026-07-20.1`. Only the condition wrapper
differs from C2 (see `condition_wrappers.C3` in `config/item_bank_W4toW7.json`;
its `scope` note still reads "reliability subset only", which describes the original
plan, not the run: C3 was elicited for the full C2 grid). No model had web search or
any other tool enabled; the runner sends no tool definitions.

Because the model ids are served versions that can change, a drift check was run
first: Turkey's C2 cells were re-elicited at k = 5 and compared with the August
values. [State the drift statistic here.] Ratios: Claude 1.30, GPT 1.22, Gemini 1.74,
Qwen 1.15. All four were treated as the same served model; the per-model values are
reported in the paper's appendix.

