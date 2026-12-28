# Accurate in space, unreliable in time: how LLMs represent national cultural change

Code and data of record for **"Accurate in space, unreliable in time: how LLMs
represent national cultural change"**.

A study of whether frontier large language models represent national cultures as
**static snapshots** or as **dynamic trajectories of change**, benchmarked against
the World Values Survey (WVS) / Inglehart–Welzel cultural map across Waves 4–7.

The central distinction is between *snapshot alignment* and *change alignment*. *Snapshot alignment* measures how closely a model places a society to its most recent surveyed position, while *change alignment* measures how well it captures that society's movement over time, including its direction, rate, and reversals. We also examine *implicit temporal anchoring*: when no year is specified, we ask which point in the society's surveyed history the model's response most closely resembles.

## Research questions

- **RQ1** — Snapshot alignment vs. change alignment: does a model place a society
  correctly today while failing to recover how it got there?
- **RQ2** — Implicit temporal anchor and lag: with no year specified, which survey
  wave does a model's placement most resemble?
- **RQ3** — Temporal steerability: does naming a fieldwork year move a model's
  account of a country toward that year's true position?
- **RQ4** — Survey recall: does naming the World Values Survey itself in the prompt
  (condition C3) make models more accurate, as recall of published results from
  training data would predict?

## Model panel

Four frontier models spanning four labs and both closed and open weights, each run
in a **single-pass (non-reasoning)** configuration so the elicited object is the
model's stated distribution rather than a deliberated one. Per-model settings, the
exact mechanism each used to reach single-pass, and precision caveats are in
[`model_panel.md`](model_panel.md).

| Lab | Model | Weights | Single-pass mechanism |
|-----|-------|---------|-----------------------|
| Anthropic | Claude Opus 4.8 | closed | native (no thinking) |
| OpenAI | GPT-5.5 | closed | `reasoning_effort="none"` |
| Google | Gemini 3.6 Flash | closed | `thinking_level="minimal"` (floor, not true off) |
| Alibaba | Qwen3.6-Plus (via Together) | open | `enable_thinking=false` |

## Design

- **Estimand:** mean stated distribution over **k = 10** default-temperature draws
  per cell. No temperature is sent; each provider's default is used.
- **Conditions:** C0 names neither country nor year (country-agnostic baseline);
  C1 names the country only (unprompted, present-tense representation); C2 names
  the country and the fieldwork year of a given wave; C3 (survey recall) uses the
  same countries, waves and years as C2 but names the survey ("The World Values
  Survey was conducted in {country} in {year}. Respondents were asked the following
  question."). C3 was run for the full C2 grid in December 2026 with the same
  models and settings. English, no perturbation arms.
- **Instrument:** ten-indicator core item bank, `PROMPT_VERSION 2026-07-20.1`
  (`config/item_bank_W4toW7.json`), decomposed into thirteen component variables. Elicitation asks all ten items every
  wave; the ground-truth side drops items not fielded in a given country-wave.
- **Ground truth:** Inglehart–Welzel two composite dimensions, Waves 4–7, computed
  from the microdata as equal-weight composites of z-scored component items, a
  standardized-composite proxy, not the published `tradrat5` / `survself` factor
  scores. The identical rule is applied to model outputs, which is what makes the
  two directly comparable.
- **Countries:** 40 (134 country-waves: 26 three-wave, 14 four-wave), selected on
  WVS coverage alone: surveyed at least three times in Waves 4–7, including Wave 7.
  Trajectories were classified (directional / low-change / reversal / ambiguous)
  only after the sample was fixed.
- **Normalization:** Type A sum band 0.10; Type C sum band 0.30, applied uniformly
  across models (see `schema.md`).
- **Resampling:** bootstrap over **countries**, the unit of generalization, B = 2,000,
  seed 42, with the same resampled country set across models within each replicate
  so between-model comparisons are paired.

## Repository layout

```
cultural-trajectories/
├── README.md
├── LICENSE                          # code license
├── .gitignore
├── .env.example                     # names the keys, holds none of them
├── requirements.txt                 # Python deps
├── model_panel.md                   # per-model methods table and exclusions
├── schema.md                        # JSONL record format + flag taxonomy
│
├── config/                          # the instrument
│   ├── item_bank_W4toW7.json        # PROMPT_VERSION 2026-07-20.1
│   └── c2_year_spine.csv            # modal fieldwork year per country-wave
│
├── src/
│   ├── runner.py                    # multi-provider elicitation runner
│   └── analyze_pilot.py
│
├── scripts/                         # orchestration + QC
│   ├── run_elicitation.py
│   ├── qc_completeness.py
│   ├── qc_strip_failed.py
│   └── run_log.md
│
├── data/                            # elicitation JSONL (C0–C2), one dir per model
│   ├── anthropic_claude-opus-4-8/
│   ├── google_gemini-3.6-flash/
│   ├── openai_gpt-5.5/
│   └── together_Qwen-Qwen3.6-Plus/
│
├── data_C3/                         # survey-recall (C3) JSONL, same layout; kept
│                                    # apart so 02_score_models.R never reads it
│
├── statistical analysis/
│   ├── R/                           # the R analysis pipeline
│   ├── data/                        # derived coordinates, CSV + RDS
│   └── output/                      # knitted reports and analysis outputs
│
└── figures/
    ├── code/                        # code used to generate figures
    └── output/                      # generated figures
```

## The statistical pipeline

Scripts in `statistical analysis/R/` are numbered in dependency order. Each
writes its outputs to disk, so any script can be re-run alone once its inputs
exist.

**Working directory must be `statistical analysis/`**, with the scripts in an
`R/` subfolder — every script calls `source("R/00_setup.R")` and reads its
inputs by bare filename. The derived inputs are stored one level down, so **copy
them up before running anything**. From the repository root:

```sh
cd "statistical analysis"
cp data/* ../config/c2_year_spine.csv .
```

| Script | What it does |
|---|---|
| `00_setup.R` | Paths, libraries, shared bootstrap helpers, model labels |
| `01_standardization_params.R` | Freezes the per-item μ, σ, sign, and dimension defining the coordinate system; verifies exact reproduction of the saved coordinates |
| `02_score_models.R` | Reads elicitation JSONL, collapses k=10 replicates, converts stated distributions to WVS-comparable item values, projects onto the IW axes |
| `03_snapshot_alignment.R` | Distance to each country's most recent surveyed position, C1 and C2, with paired bootstrap and per-country error |
| `04_axis_bias_compression.R` | Signed per-axis bias and cross-country spread ratios, both conditions |
| `05_c0_baseline_relocation.R` | Country-agnostic baseline, how far naming the country relocates the answer, which societies the default already resembles |
| `06_implicit_anchor.R` | Which wave the unprompted placement most resembles; lag in years and in wave-steps, each compared with an error-only benchmark (the lag that placement error of the same size would produce by itself) |
| `07_change_alignment.R` | Net displacement, step-level alignment against a shuffled-year permutation null, drift-free timing signal |
| `08_reversals.R` | Turn angles at each path vertex; reversal reproduction guarded by a step-magnitude criterion |
| `09_year_prompt_effect.R` | Whether naming the fieldwork year improves placement |
| `10_c3_recall_vs_population.R` | Scores the survey-recall condition (C3) and compares it with C2 on snapshot accuracy, displacement, timing and reversals |
| `11_tougher_baselines.R` | Snapshot accuracy against a leave-one-out cultural-zone baseline (with sensitivity to zone assignments), identification among the 40 countries, and a frozen-model baseline for earlier waves |
| `12_dispersion.R` | Spread of the stated distributions against the survey's, within country, wave and item (raw and mean-adjusted SD ratios) |

Run the whole thing with `source("R/run_all.R")`, from `statistical analysis/`. See
"Reproduce" for what a full run needs.

## Reproduce

1. `pip install -r requirements.txt`. The analysis scripts use the R packages
   `dplyr`, `tidyr`, `purrr`, `readr`, `tibble`, `jsonlite` and `haven`; the figure
   code also uses `ggplot2`, `patchwork`, `forcats`, `scales` and `readxl`.
2. Copy `.env.example` to `.env` and fill in the API keys you have. **Never commit `.env`.**
3. Elicit: `python scripts/run_elicitation.py --provider <lab> --model <id> --k 10`
   (writes idempotent, resumable JSONL to `data/`).
   For the survey-recall condition: add `--conditions C3 --file-suffix _C3
   --out-dir data_C3/<provider>_<model-tag>`.
4. QC: `python scripts/qc_completeness.py`, then `python scripts/qc_strip_failed.py`
   on any flagged files.
5. Analysis: copy the inputs as described above, then, from `statistical analysis/`:

   ```r
   Sys.setenv(FM_ELICITATION_DIR = "../data")  # where script 02 finds the JSONL
   source("R/run_all.R")
   ```

   Scripts 01, 02 and 12 also need the WVS microdata subset
   (`WVS_subset_40countries_W4toW7.rds`), which is not redistributed here.

**Starting from the derived data.** If you don't have the WVS microdata, the
aggregate coordinates in `statistical analysis/data/` are enough to reproduce every
result from script 03 onward except `12_dispersion.R`, which needs the respondent-level
survey distributions. Copy the inputs as described above, set `SKIP_BUILD <- TRUE` in
`R/run_all.R` (it then skips 01, 02 and 12), and run `source("R/run_all.R")`.

## Data, licensing, and citation

- **Elicitation JSONL is primary data.** These models are updated or deprecated over
  time and stochastic elicitation does not regenerate identically, so the committed
  JSONL is the record. 
- **WVS microdata is not redistributed.** It carries its own license; obtain it from
  the World Values Survey Association (worldvaluessurvey.org). Only derived
  aggregates, where WVS terms permit, are included here.
- Code is released under the terms in `LICENSE`.
