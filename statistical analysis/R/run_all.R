#' # Run the full pipeline
#'
#' Scripts are in dependency order. Each writes its outputs to disk, so once a
#' stage has run you can source any later script alone.
#'
#' Stages 01 and 02 rebuild the coordinate system and rescore the model panel
#' from the raw elicitation files; they need the WVS subset and the elicitation
#' JSONL. If you only have the derived objects (`model_coords.rds`,
#' `country_wave_coords.rds`, `classification.rds`, `c2_year_spine.csv`), set
#' `SKIP_BUILD <- TRUE` and start at stage 03 (stage 12 is skipped too, because it
#' reads respondent-level survey distributions). Stage 10 also needs the C3
#' elicitation files in `../data_C3`, `standardization_params.csv` and
#' `item_base_by_country.csv`.

SKIP_BUILD <- FALSE

scripts <- c(
  if (!SKIP_BUILD) "R/01_standardization_params.R",
  if (!SKIP_BUILD) "R/02_score_models.R",
  "R/03_snapshot_alignment.R",     # snapshot alignment, C1 and C2
  "R/04_axis_bias_compression.R",  # directional bias, map compression
  "R/05_c0_baseline_relocation.R", # country-agnostic baseline, relocation
  "R/06_implicit_anchor.R",        # which wave the model resembles, and the lag
  "R/07_change_alignment.R",       # rate, direction, drift-free timing signal
  "R/08_reversals.R",              # reversal reproduction, magnitude-guarded
  "R/09_year_prompt_effect.R",     # temporal steerability
  "R/10_c3_recall_vs_population.R",# survey-recall condition (C3) vs C2; needs ../data_C3
  "R/11_tougher_baselines.R",      # cultural-zone, identification and frozen-model baselines
  if (!SKIP_BUILD) "R/12_dispersion.R"  # within-country spread; needs the WVS microdata subset
)

for (s in scripts) {
  cat("\n\n", strrep("=", 78), "\n>>> ", s, "\n", strrep("=", 78), "\n", sep = "")
  source(s, echo = FALSE)
}

cat("\n\npipeline complete\n")
sessionInfo()
