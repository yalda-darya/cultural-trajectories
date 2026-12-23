#' # 12 — Within-country dispersion of stated distributions
#'
#' This file asks whether the models describe how *varied* opinion is within a country, not only where its average sits. For every item, country and wave, it compares the spread of the response distribution a model states with the spread of the actual survey responses.
#'
#' The question matters for two reasons. The rest of the paper scores models on means, so a model could place a country correctly while describing it as far more uniform than it is. And a model that describes every society as internally uniform is flattening within-country diversity, the within-society counterpart of the map compression in `03_snapshot_alignment`.
#'
#' Run it from the analysis folder. It sources `R/00_setup.R` for the paper's bootstrap helpers and reads `model_cells_long.rds` (from `02`), `WVS_subset_40countries_W4toW7.rds`, `item_base_by_country.csv` and, if present, `model_cells_long_C3.rds` (from `10`). It writes only new files: `dispersion_cells.rds`, `dispersion_results.rds` and `SI_dispersion_tables.tex`.
#'
#+ setup
source("R/00_setup.R")
suppressPackageStartupMessages({ library(tibble); library(haven) })

needed  <- c("model_cells_long.rds", "WVS_subset_40countries_W4toW7.rds", "item_base_by_country.csv")
missing <- needed[!file.exists(needed)]
if (length(missing)) stop("Run this file from the analysis folder. Missing: ", paste(missing, collapse = ", "))

# Survey weights. Set this to match how 01 built the ground truth (TRUE if 01 used S017).
# Part 5 reports the other choice as a robustness check either way.
USE_WEIGHTS <- TRUE   # matches the ground truth, which uses the S017 design weight

#'
#' ## Which items
#'
#' Only items with three or more ordered response options are used. For a yes/no item (the four child qualities, and trust, A165) the spread is fixed by the mean, so it carries no information beyond what the paper already tests. That leaves eight items, four on each dimension. Each item's scale bounds are needed for the mean-adjusted measure in Part 2.
#'
#+ items
DISP_ITEMS <- tribble(
  ~item,  ~lo, ~hi, ~label,
  "F063",  1, 10, "Importance of God",
  "F120",  1, 10, "Abortion justifiable",
  "G006",  1,  4, "National pride",
  "E018",  1,  3, "Respect for authority",
  "Y002",  1,  3, "Post-materialism index",
  "A008",  1,  4, "Happiness",
  "F118",  1, 10, "Homosexuality justifiable",
  "E025",  1,  3, "Signing a petition") %>%
  mutate(dim = DIM_OF[item])
DISP_ITEMS %>% print()

#'
#' ## Part 1: The two sets of distributions
#'
#' **Models.** Each cell's stated distribution is the average over its ten replicates, as in `02`. It is renormalized here so the probabilities sum to exactly one, since a few records were normalized or summed slightly over 100. Y002 pairs are collapsed to the 1--3 index with the same rule as `02`. For C1, which names no year, the distribution is compared with each country's latest wave.
#'
#' **Survey.** The share of respondents choosing each option, by country, wave and item. Negative codes (don't know, no answer, not asked) are dropped, as in `02`.
#'
#' Mean and spread are computed the same way for both, from the option values and their probabilities, so any difference comes from the distributions themselves.
#'
#+ distributions
dist_moments <- function(df, ...) {
  df %>% group_by(...) %>%
    mutate(p = p / sum(p)) %>%
    summarise(mean = sum(p * x), sd = sqrt(sum(p * (x - sum(p * x))^2)),
              mode_share = max(p), n_opt = n(), .groups = "drop")
}

# ---- models ----------------------------------------------------------------
y002_cat <- function(pair) { g <- as.integer(strsplit(pair, ",")[[1]]); 1 + sum(g %in% c(2L, 4L)) }

model_dist <- function(cells) {
  ordinal <- cells %>% filter(item_type == "A", item_id %in% DISP_ITEMS$item) %>%
    transmute(model, country, condition, wave, item = item_id, x = as.numeric(option), p = mean_prob)
  pc <- cells %>% filter(item_id == "Y002") %>% distinct(option) %>%
    mutate(x = map_dbl(option, y002_cat))
  y2 <- cells %>% filter(item_id == "Y002") %>% left_join(pc, by = "option") %>%
    group_by(model, country, condition, wave, item = item_id, x) %>%
    summarise(p = sum(mean_prob), .groups = "drop")
  bind_rows(ordinal, y2)
}

cells <- readRDS("model_cells_long.rds")
if (file.exists("model_cells_long_C3.rds")) cells <- bind_rows(cells, readRDS("model_cells_long_C3.rds"))
md <- model_dist(cells %>% filter(condition %in% c("C1", "C2", "C3")))
stopifnot(!anyNA(md$x))

# ---- survey ----------------------------------------------------------------
sub <- readRDS("WVS_subset_40countries_W4toW7.rds")
resolve <- function(want, have) unname(setNames(have, toupper(have))[toupper(want)])
nms <- names(sub)
item_cols <- resolve(DISP_ITEMS$item, nms); stopifnot(!any(is.na(item_cols)))
w_col <- resolve("S017", nms)
if (is.na(w_col)) { message("S017 not found: survey distributions are unweighted.") }

svy_long <- tibble(iso = sub$iso3, wave = as.integer(as.numeric(sub[[resolve("S002VS", nms)]])),
                   w = if (is.na(w_col)) 1 else as.numeric(zap_labels(sub[[w_col]]))) %>%
  bind_cols(as_tibble(setNames(lapply(item_cols, function(cc) {
    v <- as.numeric(zap_labels(sub[[cc]])); v[v < 0] <- NA; v }), DISP_ITEMS$item))) %>%
  pivot_longer(all_of(DISP_ITEMS$item), names_to = "item", values_to = "x") %>%
  filter(!is.na(x))

survey_dist <- function(weighted) {
  svy_long %>% mutate(w = if (weighted) w else 1) %>%
    group_by(country = iso, wave, item, x) %>% summarise(p = sum(w), n = n(), .groups = "drop")
}

# ---- checks: same scales on both sides ---------------------------------------
cat("Option values seen on each side (they should match the scale bounds):\n")
bind_rows(model = md %>% distinct(item, x), survey = svy_long %>% distinct(item, x), .id = "side") %>%
  group_by(side, item) %>% summarise(min = min(x), max = max(x), n_values = n(), .groups = "drop") %>%
  pivot_wider(names_from = side, values_from = c(min, max, n_values)) %>% print()
chk <- bind_rows(md %>% distinct(item, x), svy_long %>% distinct(item, x)) %>%
  left_join(DISP_ITEMS, by = "item")
stopifnot(all(chk$x >= chk$lo & chk$x <= chk$hi))

#'
#+ match
base <- read_csv("item_base_by_country.csv", show_col_types = FALSE) %>% rename(country = iso)
latest <- svy_long %>% distinct(country = iso, wave) %>% group_by(country) %>% summarise(wave = max(wave))

build_cells <- function(weighted) {
  sm <- dist_moments(survey_dist(weighted) %>% rename(p = p), country, wave, item)
  mm <- bind_rows(
    # C1 names no year: average any wave duplicates and compare with the latest wave
    md %>% filter(condition == "C1") %>% group_by(model, country, condition, item, x) %>%
      summarise(p = mean(p), .groups = "drop") %>% left_join(latest, by = "country"),
    md %>% filter(condition != "C1")) %>%
    dist_moments(model, country, condition, wave, item)
  mm %>% inner_join(sm, by = c("country", "wave", "item"), suffix = c("_m", "_s")) %>%
    left_join(base, by = c("country", "item")) %>% filter(keep) %>% select(-keep) %>%
    left_join(DISP_ITEMS %>% select(item, lo, hi, dim), by = "item")
}

dc <- build_cells(USE_WEIGHTS)
cat("\nMatched cells by condition and model (C2 and C3 should match the country-wave count x kept items):\n")
dc %>% count(condition, model) %>% pivot_wider(names_from = model, values_from = n) %>% print()

#'
#' ## Part 2: Is the stated spread narrower or wider than the survey's?
#'
#' Two measures, both computed per cell, then averaged within a country before bootstrapping over countries, as everywhere in the paper.
#'
#' **SD ratio.** The model's standard deviation divided by the survey's. Below one means the model describes the country as more uniform than its respondents are. Ratios are averaged on the log scale, so that a halving and a doubling cancel out, and reported back as ratios (geometric means).
#'
#' **Mean-adjusted ratio.** On a bounded scale, spread depends partly on the mean: a distribution whose mean sits near one end of the scale cannot be very spread out. So a model that places a country too close to an end will have a narrower distribution for that reason alone. The adjusted measure divides each SD by the largest SD the scale allows at that mean, which is the square root of (mean − lowest value) × (highest value − mean) (the Bhatia--Davis bound). If the adjusted ratio is also below one, the narrowness is not just a side effect of the mean being off.
#'
#+ ratios
add_ratios <- function(d) {
  d %>% mutate(
    log_ratio = log(sd_m / sd_s),
    adj_m = sd_m / sqrt((mean_m - lo) * (hi - mean_m)),
    adj_s = sd_s / sqrt((mean_s - lo) * (hi - mean_s)),
    log_adj = log(adj_m / adj_s),
    narrower = as.numeric(sd_m < sd_s),
    mode_diff = mode_share_m - mode_share_s)
}
dc <- add_ratios(dc)
n_drop <- sum(!is.finite(dc$log_ratio) | !is.finite(dc$log_adj))
cat("cells dropped for a zero SD or a mean at a scale end:", n_drop, "of", nrow(dc), "\n")
dc <- dc %>% filter(is.finite(log_ratio), is.finite(log_adj))
saveRDS(dc, "dispersion_cells.rds")

per_country <- function(d) d %>% group_by(model, country) %>%
  summarise(log_ratio = mean(log_ratio), log_adj = mean(log_adj),
            narrower = mean(narrower), mode_diff = mean(mode_diff), .groups = "drop")

# point estimate + paired country-bootstrap interval, back-transformed when on the log scale
est_ci <- function(d, col, ref = 0, expo = FALSE) {
  bm  <- boot_paired(d, col)
  est <- d %>% group_by(model) %>% summarise(est = mean(.data[[col]]), .groups = "drop")
  out <- tibble(model = colnames(bm), lo = apply(bm, 2, quantile, .025, na.rm = TRUE),
                hi = apply(bm, 2, quantile, .975, na.rm = TRUE)) %>%
    left_join(est, by = "model") %>%
    mutate(sig = lo > ref | hi < ref, model = factor(model, levels = MODEL_LEVELS)) %>% arrange(model)
  if (expo) out <- out %>% mutate(across(c(est, lo, hi), exp))
  out %>% select(model, est, lo, hi, sig)
}
show <- function(t, label) {
  cat("\n=== ", label, " ===\n", sep = "")
  print(as.data.frame(t %>% mutate(across(c(est, lo, hi), ~ round(.x, 3)))), row.names = FALSE); invisible(t)
}

conds <- intersect(c("C1", "C2", "C3"), unique(dc$condition))
res <- list()
for (k in conds) {
  pc <- per_country(dc %>% filter(condition == k))
  res[[k]] <- list(
    ratio    = show(est_ci(pc, "log_ratio", expo = TRUE), sprintf("%s: SD ratio, model / survey (< 1 = model narrower)", k)),
    adj      = show(est_ci(pc, "log_adj",   expo = TRUE), sprintf("%s: mean-adjusted SD ratio", k)),
    narrower = show(est_ci(pc, "narrower", ref = 0.5),    sprintf("%s: share of cells where the model is narrower", k)),
    mode     = show(est_ci(pc, "mode_diff"),              sprintf("%s: modal-option share, model minus survey (> 0 = more concentrated)", k)),
    pc = pc)
}

#'
#' ## Part 3: Which items?
#'
#' C2, all waves. If the narrowing is concentrated in a few items, say so in the text rather than describing it as general.
#'
#+ by-item
by_item <- dc %>% filter(condition == "C2") %>%
  group_by(item, model, country) %>% summarise(log_ratio = mean(log_ratio), .groups = "drop") %>%
  group_by(item) %>% group_split() %>%
  map_dfr(function(d) est_ci(d %>% select(model, country, log_ratio), "log_ratio", expo = TRUE) %>%
            mutate(item = d$item[1])) %>%
  left_join(DISP_ITEMS %>% select(item, label, dim), by = "item")

by_item %>% mutate(cell = sprintf("%.2f%s", est, ifelse(sig, "*", ""))) %>%
  select(dim, item, label, model, cell) %>%
  pivot_wider(names_from = model, values_from = cell) %>% arrange(dim, item) %>% print(width = Inf)

cat("\nSurvey SD by item (median across country-waves), for scale:\n")
dc %>% filter(condition == "C2", model == MODEL_LEVELS[1]) %>% group_by(item) %>%
  summarise(survey_sd = median(sd_s), .groups = "drop") %>% print()

#'
#' ## Part 4: Do the models track changes in spread?
#'
#' Within-country spread also changes over time: a society can polarize or converge on an item while its mean stays put. For each country and item, the change in survey SD from the earliest to the latest wave is compared with the change in the model's SD under C2. Only the correlation is reported, with a country bootstrap. This is exploratory: report it only if it adds something, since most changes in survey SD are small.
#'
#+ change
dsd <- dc %>% filter(condition == "C2") %>% group_by(model, country, item) %>%
  filter(n_distinct(wave) >= 2) %>%
  summarise(d_s = sd_s[wave == max(wave)] - sd_s[wave == min(wave)],
            d_m = sd_m[wave == max(wave)] - sd_m[wave == min(wave)], .groups = "drop")

boot_cor <- function(d, seed = SEED, B. = B) {
  ctry <- sort(unique(d$country)); set.seed(seed)
  bm <- replicate(B., {
    s <- sample(ctry, length(ctry), replace = TRUE)
    dd <- bind_rows(lapply(seq_along(s), function(i) d %>% filter(country == s[i])))
    sapply(MODEL_LEVELS, function(m) with(dd[dd$model == m, ], cor(d_s, d_m)))
  })
  tibble(model = factor(MODEL_LEVELS, levels = MODEL_LEVELS),
         est = sapply(MODEL_LEVELS, function(m) with(d[d$model == m, ], cor(d_s, d_m))),
         lo = apply(bm, 1, quantile, .025, na.rm = TRUE), hi = apply(bm, 1, quantile, .975, na.rm = TRUE)) %>%
    mutate(sig = lo > 0 | hi < 0)
}
chg <- show(boot_cor(dsd), "C2: correlation between survey and model change in SD (earliest to latest wave)")
cat("\nMean absolute change in SD: survey vs each model\n")
dsd %>% group_by(model) %>% summarise(survey = mean(abs(d_s)), model_change = mean(abs(d_m)), .groups = "drop") %>%
  mutate(across(where(is.double), ~ round(.x, 3))) %>% print()

#'
#' ## Part 5: Robustness to survey weights
#'
#+ weights
dc_alt <- add_ratios(build_cells(!USE_WEIGHTS)) %>% filter(is.finite(log_ratio), is.finite(log_adj))
alt <- show(est_ci(per_country(dc_alt %>% filter(condition == "C2")), "log_ratio", expo = TRUE),
            sprintf("C2 SD ratio with %s survey distributions", if (USE_WEIGHTS) "unweighted" else "weighted"))

#'
#' ## Part 6: SI tables
#'
#+ si
f3 <- function(x) ifelse(round(x, 3) < 0, paste0("\\mn", sprintf("%.3f", abs(x))), sprintf("%.3f", x))
f2 <- function(x) ifelse(round(x, 2) < 0, paste0("\\mn", sprintf("%.2f", abs(x))), sprintf("%.2f", x))
# The star is decided on the bounds as printed, so a table never shows a star next to an
# interval that reads as touching the reference value.
cellci <- function(t, m, ref, digits = 3) {
  r <- t[t$model == m, ]; fmt <- if (digits == 2) f2 else f3
  sig <- round(r$lo, digits) > ref | round(r$hi, digits) < ref
  paste0(fmt(r$est), " [", fmt(r$lo), ", ", fmt(r$hi), "]", ifelse(sig, "$^{*}$", ""))
}

rows1 <- unlist(lapply(conds, function(k) c(
  sprintf("\\multicolumn{5}{l}{\\textit{%s}} \\\\", c(C1 = "C1, country only (latest wave)",
          C2 = "C2, country and year (all waves)", C3 = "C3, survey recall (all waves)")[[k]]),
  sapply(MODEL_LEVELS, function(m) sprintf("\\quad %s & %s & %s & %s & %s \\\\", MODEL_PRETTY[[m]],
         cellci(res[[k]]$ratio, m, 1), cellci(res[[k]]$adj, m, 1), cellci(res[[k]]$narrower, m, 0.5), cellci(res[[k]]$mode, m, 0))),
  if (k != tail(conds, 1)) "\\addlinespace" else NULL)))

tex <- c("% ---------------------------------------------------------------",
         "% Within-country dispersion. Generated by 12_dispersion.qmd",
         "% ---------------------------------------------------------------",
         "\\begin{table}[H]", "\\scriptsize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
         "\\begin{tabular}{lcccc}", "\\toprule",
         "Condition and model & SD ratio & Mean-adjusted SD ratio & Share of cells narrower & Modal share difference \\\\",
         "\\midrule", rows1, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
         "\\caption{Spread of model-stated response distributions relative to the survey, within countries.}%",
         "\\label{tab:dispersion}", "\\usebox{\\tabbox}\\par",
         sprintf("\\tabnote{Eight items with three or more ordered response options (Table~\\ref{tab:dispitem}); yes/no items are excluded because their spread is fixed by their mean. SD ratio is the standard deviation of the model's stated distribution divided by that of the survey responses for the same country, wave and item, averaged on the log scale within each country and reported as a geometric mean; below 1 means the model describes the country as more uniform than its respondents ($^{*}$: interval excluding 1). The mean-adjusted ratio divides each SD by the largest SD the scale allows at that mean before taking the ratio. Share narrower is the share of cells with a smaller model SD ($^{*}$: interval excluding 0.5). Modal share difference is the probability on the most chosen option, model minus survey ($^{*}$: interval excluding 0). Survey distributions are %s. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}",
                 if (USE_WEIGHTS) "weighted by S017" else "unweighted"),
         "\\end{minipage}", "\\end{table}", "")

rows2 <- DISP_ITEMS %>% arrange(dim, item) %>% pull(item) %>% sapply(function(it) {
  d <- by_item %>% filter(item == it)
  sprintf("%s (%s) & %s & %s \\\\", d$label[1], it, sub("Dim", "", d$dim[1]),
          paste(sapply(MODEL_LEVELS, function(m) cellci(d, m, 1, digits = 2)), collapse = " & "))
})
tex <- c(tex, "\\begin{table}[H]", "\\scriptsize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
         "\\begin{tabular}{lccccc}", "\\toprule",
         paste0("Item & Dim. & ", paste(MODEL_PRETTY[MODEL_LEVELS], collapse = " & "), " \\\\"), "\\midrule",
         rows2, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
         "\\caption{SD ratio (model / survey) by item, country and year named (C2, all waves).}%",
         "\\label{tab:dispitem}", "\\usebox{\\tabbox}\\par",
         "\\tabnote{Geometric mean across countries of each country's mean log SD ratio for the item. Below 1 means the model's stated distribution is narrower than the survey's. $^{*}$ marks an interval excluding 1. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}",
         "\\end{minipage}", "\\end{table}")
writeLines(tex, "SI_dispersion_tables.tex")
saveRDS(list(items = DISP_ITEMS, use_weights = USE_WEIGHTS, res = res, by_item = by_item,
             change = list(dsd = dsd, cor = chg), weights_alt = alt), "dispersion_results.rds")
cat("wrote SI_dispersion_tables.tex, dispersion_cells.rds and dispersion_results.rds\n")

#'
