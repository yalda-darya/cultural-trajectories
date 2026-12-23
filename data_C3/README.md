# Survey-recall elicitations (C3)

Elicitation JSONL for condition C3, which repeats the C2 grid (country and
fieldwork year) but names the World Values Survey in the prompt:

> The World Values Survey was conducted in {country} in {year}. Respondents were
> asked the following question.

Same record format as `data/` (see `schema.md`), one file per model and country:

```
data_C3/<provider>_<model>/results_<ISO3>_<provider>_<model>_C3.jsonl
```

These files are kept apart from `data/` on purpose: `02_score_models.R` reads the
elicitation folder recursively, and C3 must not enter the C0–C2 estimand. They are
scored and analysed only by `statistical analysis/R/10_c3_recall_vs_population.R`.

Run: December 2026, k = 10, same models and settings as the main panel
(see `model_panel.md` and `scripts/run_log.md`). 13,400 records per model.
