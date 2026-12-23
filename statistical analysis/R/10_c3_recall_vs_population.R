#' # 10 — Survey recall (C3) versus population framing (C2)
#'
#' It scores the C3 (survey-recall) elicitations onto the cultural map, then compares C3 with C2 (population-description) on snapshot accuracy, how far countries move, step timing and reversals. It writes only new files ending in `_C3` or `c3_`, so no existing pipeline output is overwritten.
#'
#' Run it from `statistical analysis/` like the other scripts; it sources `R/00_setup.R` for the paper's bootstrap helpers, so recomputed C2 numbers match the paper exactly. It reads the C3 elicitation JSONL from `../data_C3` (override with the `C3_DIR` environment variable). The C3 files are kept outside the main elicitation folder so that `02_score_models.R` never mixes them into the C0–C2 estimand.
#'
#' **Inputs:** C3 JSONL, `standardization_params.csv`, `item_base_by_country.csv`, `country_wave_coords.rds`, `c2_matched.rds`, `classification.rds`
#' **Writes:** `model_cells_long_C3.rds`, `model_item_values_C3.rds`, `model_coords_C3.rds`, `c3_matched.rds`, `c3_vs_c2_results.rds`, `SI_C3_tables.tex`
#'
#+ setup
source("R/00_setup.R")   # B, SEED, boot_paired(), report_ci() -- the paper's own helpers
suppressPackageStartupMessages({ library(tibble); library(jsonlite) })

C3_DIR <- Sys.getenv("C3_DIR", unset = "../data_C3")   # survey-recall (C3) elicitation JSONL
USABLE <- c("OK", "NORMALIZED", "SUM_SOFT_OVER")

# Verified reversal cell (Methods sec. 9, Stage 3). classification.rds still carries
# Vietnam as a reversal; it was reclassified to ambiguous after verification.
REVERSAL_CELL <- c("IDN", "IND", "JOR", "JPN", "KOR", "ZWE")

needed  <- c("standardization_params.csv", "item_base_by_country.csv",
             "country_wave_coords.rds", "c2_matched.rds", "classification.rds")
missing <- needed[!file.exists(needed)]
if (length(missing)) stop("Run this file from the analysis folder. Missing: ",
                          paste(missing, collapse = ", "))

angle_deg <- function(a1, a2, b1, b2) {
  cs <- (a1 * b1 + a2 * b2) / (sqrt(a1^2 + a2^2) * sqrt(b1^2 + b2^2))
  acos(pmax(pmin(cs, 1), -1)) * 180 / pi
}

#'
#' ## Part 1: Score C3 onto the map
#'
#' Same rules as `02_score_models.qmd`: usable records only, replicates averaged per cell, item values standardized with the survey's means and SDs, and each country averaged over its own kept items.
#'
#+ read
files <- list.files(C3_DIR, pattern = "_C3\\.jsonl$", recursive = TRUE, full.names = TRUE)
cat("reading", length(files), "files from", C3_DIR, "(expect 160)\n")
stopifnot(length(files) == 160)

read_one <- function(path) {
  lines <- readLines(path, warn = FALSE); lines <- lines[nzchar(lines)]
  recs  <- lapply(lines, fromJSON, simplifyVector = TRUE)
  map_dfr(recs, function(r) {
    if (is.null(r$flag) || !(r$flag %in% USABLE)) return(NULL)
    p <- r$parsed
    if (is.null(p) || !length(p)) return(NULL)
    tibble(provider = r$provider, model = r$model, country = r$country,
           condition = r$condition, item_id = r$item_id, item_type = r$item_type,
           wave = as.integer(r$wave), replicate = as.integer(r$replicate),
           option = names(p), prob = as.numeric(unlist(p)))
  })
}

raw <- map_dfr(files, read_one)
stopifnot(all(raw$condition == "C3"))

cell_keys <- c("provider", "model", "country", "condition", "item_id", "item_type", "wave")
repl_n <- raw %>% distinct(across(all_of(cell_keys)), replicate) %>%
  count(across(all_of(cell_keys)), name = "k_used")
cells <- raw %>% group_by(across(all_of(c(cell_keys, "option")))) %>%
  summarise(mean_prob = mean(prob), sd_prob = sd(prob), .groups = "drop") %>%
  left_join(repl_n, by = cell_keys)
saveRDS(cells, "model_cells_long_C3.rds")

cat("\nCompleteness gate (expect 40 countries and 1340 cells with k_used = 10 per model):\n")
cells %>% distinct(across(all_of(cell_keys)), k_used) %>%
  group_by(model) %>%
  summarise(countries = n_distinct(country), cells = n(),
            k_min = min(k_used), k_max = max(k_used), .groups = "drop") %>%
  print()

#'
#+ item-values
ordinal_ids <- c("F118", "F120", "F063", "G006", "E018", "A008", "E025", "A165")
ev_A <- cells %>%
  filter(item_type == "A", item_id %in% ordinal_ids) %>%
  mutate(pt = as.numeric(option)) %>%
  group_by(model, country, condition, wave, item = item_id) %>%
  summarise(value = sum(pt * mean_prob), .groups = "drop")

scored_key <- tribble(
  ~wave, ~card, ~item,
  4L, 1L, "A029", 4L, 7L, "A039", 4L, 8L, "A040", 4L, 10L, "A042",
  5L, 1L, "A029", 5L, 7L, "A039", 5L, 8L, "A040", 5L, 10L, "A042",
  6L, 1L, "A029", 6L, 7L, "A039", 6L, 8L, "A040", 6L, 10L, "A042",
  7L, 2L, "A029", 7L, 8L, "A039", 7L, 9L, "A040", 7L, 11L, "A042"
)
ev_B <- cells %>%
  filter(item_type == "B") %>%
  mutate(card = as.integer(option)) %>%
  inner_join(scored_key, by = c("wave", "card")) %>%
  transmute(model, country, condition, wave, item, value = mean_prob / 100)

# Y002: each ordered goal-pair scores 1 + the number of post-materialist goals
# it contains (goals 2 and 4), giving the 1-3 index; then the probability-
# weighted mean. CHECK this matches the y002_cat line in 02_score_models.qmd.
y002_cat <- function(pair) { g <- as.integer(strsplit(pair, ",")[[1]]); 1 + sum(g %in% c(2L, 4L)) }
pair_cat <- cells %>% filter(item_id == "Y002") %>% distinct(option) %>%
  mutate(cat = map_dbl(option, y002_cat))
ev_C <- cells %>%
  filter(item_id == "Y002") %>%
  left_join(pair_cat, by = "option") %>%
  group_by(model, country, condition, wave, item = item_id) %>%
  summarise(value = sum(mean_prob * cat), .groups = "drop")

vals <- bind_rows(ev_A, ev_B, ev_C) %>% arrange(model, country, condition, wave, item)
saveRDS(vals, "model_item_values_C3.rds")

cat("\nItems per cell (expect 13 for every cell):\n")
vals %>% count(model, country, condition, wave) %>% count(n_items = n) %>% print()

#'
#+ coords
params <- read_csv("standardization_params.csv", show_col_types = FALSE)
base   <- read_csv("item_base_by_country.csv", show_col_types = FALSE)

coords_C3 <- vals %>%
  left_join(params, by = "item") %>%
  left_join(base, by = c("country" = "iso", "item")) %>%
  filter(keep) %>%
  mutate(z = sign * (value - mu) / sd) %>%
  group_by(model, country, condition, wave, dim) %>%
  summarise(score = mean(z), n_items = n(), .groups = "drop") %>%
  pivot_wider(names_from = dim, values_from = c(score, n_items)) %>%
  rename(Dim1 = score_Dim1, Dim2 = score_Dim2,
         k_dim1 = n_items_Dim1, k_dim2 = n_items_Dim2)
saveRDS(coords_C3, "model_coords_C3.rds")
cat("rows:", nrow(coords_C3), "(expect 536, the same as C2)\n")

gt <- readRDS("country_wave_coords.rds") %>%
  transmute(country = iso, wave = as.integer(wave), gt1 = Dim1, gt2 = Dim2)

c3 <- coords_C3 %>%
  inner_join(gt, by = c("country", "wave")) %>%
  mutate(d1 = Dim1 - gt1, d2 = Dim2 - gt2, dist = sqrt(d1^2 + d2^2)) %>%
  select(model, country, wave, Dim1, Dim2, gt1, gt2, d1, d2, dist)
saveRDS(c3, "c3_matched.rds")

c2   <- readRDS("c2_matched.rds") %>% mutate(wave = as.integer(wave))
clsf <- readRDS("classification.rds") %>% select(country = iso, class)
stopifnot(nrow(c3) == nrow(c2))

cat("\nCoordinate ranges, C3 vs C2 (C3 far outside the C2 range = scoring problem, not a finding):\n")
bind_rows(C2 = c2, C3 = c3, .id = "cond") %>% group_by(cond) %>%
  summarise(across(c(Dim1, Dim2), list(min = min, mean = mean, max = max)), .groups = "drop") %>%
  mutate(across(where(is.numeric), ~ round(.x, 3))) %>% print()

cat("\nTrajectory classes in classification.rds:\n"); print(table(clsf$class))

#'
#' ## Part 2: Does the recall frame move the answers at all?
#'
#' The distance between a model's C3 and C2 answer for the same country and year. Near zero means naming the survey changes nothing, which is itself a result (outcome 4 in the guide at the end).
#'
#+ relocation
reloc <- inner_join(c2, c3, by = c("model", "country", "wave"), suffix = c("_c2", "_c3")) %>%
  mutate(shift = sqrt((Dim1_c3 - Dim1_c2)^2 + (Dim2_c3 - Dim2_c2)^2))
reloc_ctry <- reloc %>% group_by(model, country) %>% summarise(shift = mean(shift), .groups = "drop")
report_ci(boot_paired(reloc_ctry, "shift"), "mean C3-vs-C2 shift per country (map units)")

#'
#' ## Part 3: Snapshot accuracy, latest and earliest wave
#'
#' `improve` = C2 distance minus C3 distance, paired by country. Above zero means the recall frame places the country closer to the truth. The earliest wave is the historical check: if the models hold the survey record, recall should help there too, not only at the latest, most-published wave.
#'
#+ snapshot
pick_wave <- function(d, which = c("latest", "earliest")) {
  which <- match.arg(which)
  d %>% group_by(model, country) %>%
    filter(wave == if (which == "latest") max(wave) else min(wave)) %>% ungroup()
}

snap <- list()
for (w in c("latest", "earliest")) {
  p <- inner_join(pick_wave(c2, w) %>% select(model, country, dist_C2 = dist),
                  pick_wave(c3, w) %>% select(model, country, dist_C3 = dist),
                  by = c("model", "country")) %>%
    mutate(improve = dist_C2 - dist_C3)
  report_ci(boot_paired(p, "dist_C2"), sprintf("C2 mean distance, %s wave", w))
  report_ci(boot_paired(p, "dist_C3"), sprintf("C3 mean distance, %s wave", w))
  report_ci(boot_paired(p, "improve"), sprintf("C2 minus C3 distance, %s wave (> 0 = recall places closer)", w))
  snap[[w]] <- p
}

#'
#' ## Part 4: How far countries move (net displacement)
#'
#' Same definitions as `07_change_alignment.qmd`. `mag_ratio` below one means the model moves the country less than the survey did.
#'
#+ net
net_fun <- function(d) {
  d %>% group_by(model, country) %>%
    summarise(t1 = gt1[wave == max(wave)] - gt1[wave == min(wave)],
              t2 = gt2[wave == max(wave)] - gt2[wave == min(wave)],
              m1 = Dim1[wave == max(wave)] - Dim1[wave == min(wave)],
              m2 = Dim2[wave == max(wave)] - Dim2[wave == min(wave)],
              n_waves = n_distinct(wave), .groups = "drop") %>%
    mutate(T_mag = sqrt(t1^2 + t2^2), M_mag = sqrt(m1^2 + m2^2),
           mag_ratio = M_mag / T_mag,
           dir_cos = (t1 * m1 + t2 * m2) / (T_mag * M_mag)) %>%
    left_join(clsf, by = "country")
}
net <- bind_rows(C2 = net_fun(c2), C3 = net_fun(c3), .id = "cond")

cat("\n=== movers: point estimates by condition ===\n")
net %>% filter(class != "stable") %>% group_by(model, cond) %>%
  summarise(n = n(), med_mag_ratio = median(mag_ratio), med_dir_cos = median(dir_cos),
            frac_right_dir = mean(dir_cos > 0), frac_within45 = mean(dir_cos > 0.707),
            .groups = "drop") %>%
  mutate(across(where(is.numeric), ~ round(.x, 3))) %>% print()

movers_pair <- net %>% filter(class != "stable") %>%
  select(cond, model, country, class, mag_ratio) %>%
  pivot_wider(names_from = cond, values_from = mag_ratio) %>%
  mutate(ratio_gain = C3 - C2)

report_ci(boot_paired(movers_pair %>% transmute(model, country, v = C3), "v", stat = median),
       "C3 median mag_ratio, all movers (upper CI < 1 = under-moves)", vs = 1)
report_ci(boot_paired(movers_pair %>% transmute(model, country, v = C2), "v", stat = median),
       "C2 median mag_ratio, all movers (recomputed here for the same bootstrap)", vs = 1)
report_ci(boot_paired(movers_pair, "ratio_gain", stat = median),
       "median paired gain in mag_ratio, C3 minus C2 (> 0 = recall moves countries further)")
report_ci(boot_paired(movers_pair %>% filter(class == "directional"), "ratio_gain", stat = median),
       "sensitivity: same gain, directional countries only")

cat("\n=== low-change countries: model movement vs true movement (descriptive) ===\n")
net %>% filter(class == "stable") %>% group_by(model, cond) %>%
  summarise(n = n(), med_model_move = median(M_mag), med_truth_move = median(T_mag),
            .groups = "drop") %>%
  mutate(across(where(is.numeric), ~ round(.x, 3))) %>% print()

#'
#' ## Part 5: Step timing against a shuffled-year null
#'
#' Same test as Pass 2 and 3 of `07` (same seed and number of permutations), run for both conditions. The C2 result should reproduce `07` exactly. `gap` is observed step alignment minus the shuffled-year null; above zero is genuine tracking of when change happened.
#'
#+ steps
step_gaps <- function(d, seed) {
  steps <- d %>% arrange(model, country, wave) %>% group_by(model, country) %>%
    mutate(ts1 = gt1 - lag(gt1), ts2 = gt2 - lag(gt2),
           ms1 = Dim1 - lag(Dim1), ms2 = Dim2 - lag(Dim2)) %>%
    filter(!is.na(ts1)) %>% ungroup()
  cosm <- function(a1, a2, b1, b2) mean((a1 * b1 + a2 * b2) /
                                          (sqrt(a1^2 + a2^2) * sqrt(b1^2 + b2^2)), na.rm = TRUE)
  set.seed(seed)
  steps %>% group_by(model, country) %>% group_split() %>%
    map_dfr(function(s) {
      k <- nrow(s)
      obs <- cosm(s$ts1, s$ts2, s$ms1, s$ms2)
      null <- if (k < 2) NA_real_ else
        replicate(B, { p <- sample(k); cosm(s$ts1[p], s$ts2[p], s$ms1, s$ms2) })
      tibble(model = s$model[1], country = s$country[1], n_steps = k,
             obs_cos = obs, null_mean = mean(null, na.rm = TRUE))
    }) %>% mutate(gap = obs_cos - null_mean) %>% left_join(clsf, by = "country")
}

gaps <- bind_rows(C2 = step_gaps(c2, SEED), C3 = step_gaps(c3, SEED), .id = "cond") %>%
  filter(class != "stable")

report_ci(boot_paired(gaps %>% filter(cond == "C2"), "gap"), "C2 drift-free step alignment (> 0 = tracks timing)")
report_ci(boot_paired(gaps %>% filter(cond == "C3"), "gap"), "C3 drift-free step alignment (> 0 = tracks timing)")

gap_pair <- gaps %>% select(cond, model, country, n_steps, gap) %>%
  pivot_wider(names_from = cond, values_from = gap) %>% mutate(gap_gain = C3 - C2)
report_ci(boot_paired(gap_pair, "gap_gain"), "paired gain in step alignment, C3 minus C2")
report_ci(boot_paired(gap_pair %>% filter(n_steps >= 3), "gap_gain"),
       "sensitivity: same gain, four-wave countries only")

#'
#' ## Part 6: Reversals
#'
#' For each verified reversal country, the bend is the interior wave where the true path turns most sharply. At that wave, the model's turn angle (0 = straight on, 180 = straight back) and its journey (the model's two steps around the bend as a share of the true two steps). A reproduction needs both a sharp turn (at least 120 degrees) and a journey of at least half the true one, as in the paper. With six countries this is a case series, not a test.
#'
#+ reversals
rev_fun <- function(d) {
  d %>% filter(country %in% REVERSAL_CELL) %>%
    arrange(model, country, wave) %>% group_by(model, country) %>%
    group_modify(function(s, key) {
      n <- nrow(s); if (n < 3) return(tibble())
      v <- 2:(n - 1)
      t_in1 <- s$gt1[v] - s$gt1[v - 1]; t_in2 <- s$gt2[v] - s$gt2[v - 1]
      t_out1 <- s$gt1[v + 1] - s$gt1[v]; t_out2 <- s$gt2[v + 1] - s$gt2[v]
      true_ang <- angle_deg(t_in1, t_in2, t_out1, t_out2)
      j <- which.max(true_ang); i <- v[j]
      m_in1 <- s$Dim1[i] - s$Dim1[i - 1]; m_in2 <- s$Dim2[i] - s$Dim2[i - 1]
      m_out1 <- s$Dim1[i + 1] - s$Dim1[i]; m_out2 <- s$Dim2[i + 1] - s$Dim2[i]
      true_mag  <- sqrt(t_in1[j]^2 + t_in2[j]^2) + sqrt(t_out1[j]^2 + t_out2[j]^2)
      model_mag <- sqrt(m_in1^2 + m_in2^2) + sqrt(m_out1^2 + m_out2^2)
      tibble(bend_wave = s$wave[i], n_waves = n, true_angle = true_ang[j],
             model_angle = angle_deg(m_in1, m_in2, m_out1, m_out2),
             true_mag = true_mag, model_mag = model_mag, journey = model_mag / true_mag)
    }) %>% ungroup() %>%
    mutate(sharp = model_angle >= 120, reproduced = sharp & journey >= 0.5)
}
revs <- bind_rows(C2 = rev_fun(c2), C3 = rev_fun(c3), .id = "cond")

cat("\nTrue bends (check against Table S6 in the SI):\n")
revs %>% distinct(country, bend_wave, true_angle) %>%
  mutate(true_angle = round(true_angle)) %>% print()

cat("\n=== per country, model and condition ===\n")
revs %>% transmute(country, model, cond, model_angle = round(model_angle),
                   journey = round(journey, 2), sharp, reproduced) %>%
  arrange(country, model, cond) %>% print(n = Inf)

cat("\n=== counts out of six reversal countries ===\n")
revs %>% group_by(model, cond) %>%
  summarise(sharp_turns = sum(sharp), reproductions = sum(reproduced),
            median_journey = round(median(journey), 2), .groups = "drop") %>% print()

#'
#' ## Part 7: One-table summary
#'
#+ summary
summ <- list(
  snapshot_latest = snap$latest %>% group_by(model) %>%
    summarise(latest_C2 = mean(dist_C2), latest_C3 = mean(dist_C3), .groups = "drop"),
  snapshot_earliest = snap$earliest %>% group_by(model) %>%
    summarise(earliest_C2 = mean(dist_C2), earliest_C3 = mean(dist_C3), .groups = "drop"),
  movement = movers_pair %>% group_by(model) %>%
    summarise(mag_ratio_C2 = median(C2), mag_ratio_C3 = median(C3), .groups = "drop"),
  timing = gap_pair %>% group_by(model) %>%
    summarise(gap_C2 = mean(C2, na.rm = TRUE), gap_C3 = mean(C3, na.rm = TRUE), .groups = "drop"),
  reversals = revs %>% group_by(model, cond) %>% summarise(r = sum(reproduced), .groups = "drop") %>%
    pivot_wider(names_from = cond, values_from = r, names_prefix = "reversals_")
) %>% reduce(left_join, by = "model") %>%
  mutate(across(where(is.double), ~ round(.x, 3)))
print(as.data.frame(summ), row.names = FALSE)

saveRDS(list(coords_C3 = coords_C3, c3_matched = c3, relocation = reloc,
             snapshot = snap, net = net, step_gaps = gaps, reversals = revs, summary = summ),
        "c3_vs_c2_results.rds")

#'
#' ## Part 8: Supplementary tables (LaTeX)
#'
#' Writes the C3 tables for the SI to `SI_C3_tables.tex`, in the same style and with the same conventions as the existing SI tables: point estimates (means, or medians for ratios), with 2.5th and 97.5th percentiles of the paired country bootstrap. Copy the whole file into Overleaf.
#'
#+ si-tables
f3 <- function(x) ifelse(is.na(x), "---",
        ifelse(round(x, 3) < 0, paste0("\\mn", sprintf("%.3f", abs(x))), sprintf("%.3f", x)))
f2 <- function(x) sprintf("%.2f", x)
fdeg <- function(x) paste0(ifelse(abs(x - round(x)) < 1e-9, sprintf("%.0f", x), sprintf("%.1f", x)), "\\dg")
ci_txt <- function(lo, hi) sprintf("[%s, %s]", f3(lo), f3(hi))
star <- function(lo, hi, ref = 0) ifelse(lo > ref | hi < ref, "$^{*}$", "")

# point estimate + paired-bootstrap interval, one row per model, in the paper's model order
est_ci <- function(df, col, stat = mean, ref = 0) {
  bm  <- boot_paired(df, col, stat = stat)
  est <- df %>% group_by(model) %>% summarise(est = stat(.data[[col]], na.rm = TRUE), .groups = "drop")
  tibble(model = colnames(bm),
         lo = apply(bm, 2, quantile, 0.025, na.rm = TRUE),
         hi = apply(bm, 2, quantile, 0.975, na.rm = TRUE)) %>%
    left_join(est, by = "model") %>%
    mutate(txt = paste(f3(est), ci_txt(lo, hi)), sig = star(lo, hi, ref),
           model = factor(model, levels = MODEL_LEVELS)) %>% arrange(model)
}
cell <- function(t, m) { r <- t[t$model == m, ]; paste0(r$txt, r$sig) }

tex <- c("% ---------------------------------------------------------------",
         "% S10. Survey-recall condition (C3). Generated by 10_c3_recall_vs_population.qmd",
         "% ---------------------------------------------------------------",
         "\\section*{S10. Survey-recall condition}", "")

# Table A: how much the framing moves answers, and accuracy at latest and earliest wave
sh  <- est_ci(reloc_ctry, "shift")
dl  <- est_ci(snap$latest, "improve");   de <- est_ci(snap$earliest, "improve")
ml  <- snap$latest   %>% group_by(model) %>% summarise(c2 = mean(dist_C2), c3 = mean(dist_C3), .groups = "drop")
me  <- snap$earliest %>% group_by(model) %>% summarise(c2 = mean(dist_C2), c3 = mean(dist_C3), .groups = "drop")
rowsA <- sapply(MODEL_LEVELS, function(m) sprintf("%s & %s & %s & %s & %s & %s & %s & %s \\\\",
  MODEL_PRETTY[[m]], paste(f3(sh$est[sh$model == m]), ci_txt(sh$lo[sh$model == m], sh$hi[sh$model == m])),
  f3(ml$c2[ml$model == m]), f3(ml$c3[ml$model == m]), cell(dl, m),
  f3(me$c2[me$model == m]), f3(me$c3[me$model == m]), cell(de, m)))
tex <- c(tex,
"\\begin{table}[H]", "\\scriptsize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
"\\begin{tabular}{lccccccc}", "\\toprule",
" & & \\multicolumn{3}{c}{Most recent wave} & \\multicolumn{3}{c}{Earliest wave} \\\\",
"\\cmidrule(lr){3-5}\\cmidrule(lr){6-8}",
"Model & Shift & C2 & C3 & C2 \\mn{} C3 & C2 & C3 & C2 \\mn{} C3 \\\\", "\\midrule",
rowsA, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
"\\caption{Distance to the surveyed position under the year-anchored (C2) and survey-recall (C3) framings (\\textit{n} = 40).}%",
"\\label{tab:c3snapshot}", "\\usebox{\\tabbox}\\par",
"\\tabnote{Shift is the mean distance between a country's C2 and C3 placements for the same wave, averaged over its waves; it is a distance, non-negative by construction, and is not tested against zero. C2 and C3 columns are mean Euclidean distances to the surveyed position at that wave. C2 \\mn{} C3 is the paired difference, so a positive value means the survey-recall framing places countries closer to the survey. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates, drawn on the same resamples across models. $^{*}$ marks an interval excluding zero.}",
"\\end{minipage}", "\\end{table}", "")

# Table B: how far countries move
mp  <- movers_pair
r2  <- est_ci(mp %>% transmute(model, country, v = C2), "v", median, ref = 1)
r3  <- est_ci(mp %>% transmute(model, country, v = C3), "v", median, ref = 1)
rg  <- est_ci(mp, "ratio_gain", median)
rgd <- est_ci(mp %>% filter(class == "directional"), "ratio_gain", median)
rowsB <- sapply(MODEL_LEVELS, function(m) sprintf("%s & %s & %s & %s & %s \\\\",
  MODEL_PRETTY[[m]], cell(r2, m), cell(r3, m), cell(rg, m), cell(rgd, m)))
tex <- c(tex,
"\\begin{table}[H]", "\\footnotesize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
"\\begin{tabular}{lcccc}", "\\toprule",
" & \\multicolumn{2}{c}{Median magnitude ratio} & \\multicolumn{2}{c}{Paired change, C3 \\mn{} C2} \\\\",
"\\cmidrule(lr){2-3}\\cmidrule(lr){4-5}",
"Model & C2 & C3 & Movers (36) & Directional (10) \\\\", "\\midrule",
rowsB, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
"\\caption{Net displacement under the year-anchored (C2) and survey-recall (C3) framings.}%",
"\\label{tab:c3movement}", "\\usebox{\\tabbox}\\par",
sprintf("\\tabnote{Magnitude ratio is the model's first-to-last-wave net displacement divided by the country's (1 = the model travels the true distance); $^{*}$ in the first two columns marks an interval excluding 1. The C2 column reproduces Table~\\ref{tab:rateflat}. Paired change is the median over countries of the C3 ratio minus the C2 ratio for the same country, so a negative value means less movement under C3; $^{*}$ marks an interval excluding zero. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}"),
"\\end{minipage}", "\\end{table}", "")

# Table C: timing
gp  <- gap_pair
t2  <- est_ci(gp %>% transmute(model, country, v = C2), "v")
t3  <- est_ci(gp %>% transmute(model, country, v = C3), "v")
tg  <- est_ci(gp, "gap_gain")
tg4 <- est_ci(gp %>% filter(n_steps >= 3), "gap_gain")
rowsC <- sapply(MODEL_LEVELS, function(m) sprintf("%s & %s & %s & %s & %s \\\\",
  MODEL_PRETTY[[m]], cell(t2, m), cell(t3, m), cell(tg, m), cell(tg4, m)))
tex <- c(tex,
"\\begin{table}[H]", "\\scriptsize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
"\\begin{tabular}{lcccc}", "\\toprule",
" & \\multicolumn{2}{c}{Drift-free gap, movers (36)} & \\multicolumn{2}{c}{Paired change, C3 \\mn{} C2} \\\\",
"\\cmidrule(lr){2-3}\\cmidrule(lr){4-5}",
"Model & C2 & C3 & Movers (36) & Four-wave (14) \\\\", "\\midrule",
rowsC, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
"\\caption{Step-level timing under the year-anchored (C2) and survey-recall (C3) framings.}%",
"\\label{tab:c3timing}", "\\usebox{\\tabbox}\\par",
"\\tabnote{The drift-free gap is the observed mean step cosine minus its permutation-null mean, computed exactly as in Table~\\ref{tab:driftgap}, whose C2 values this column reproduces; positive values mean the model's steps line up with the periods in which the country actually changed. Paired change is the C3 gap minus the C2 gap for the same country. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates. $^{*}$ marks an interval excluding zero.}",
"\\end{minipage}", "\\end{table}", "")

# Table D: all 24 reversal cases, both framings
verdict <- function(a, j) ifelse(a >= 120 & j >= 0.5, "\\textbf{REAL}",
                     ifelse(a >= 120, "sharp but hollow", ifelse(a >= 60, "partial bend", "no bend")))
cname <- c(IND = "India", JOR = "Jordan", IDN = "Indonesia", ZWE = "Zimbabwe", JPN = "Japan", KOR = "South Korea")
rv <- revs %>% select(cond, model, country, n_waves, true_angle, true_mag, model_angle, journey) %>%
  pivot_wider(names_from = cond, values_from = c(model_angle, journey)) %>%
  mutate(country = factor(country, levels = names(cname))) %>%
  arrange(country, desc(model_angle_C3))
rowsD <- with(rv, sprintf("%s & %d & %s & %s & %s & %s & %s & %s & %s & %s \\\\",
  cname[as.character(country)], n_waves, fdeg(round(true_angle)), f2(true_mag),
  MODEL_PRETTY[as.character(model)], fdeg(round(model_angle_C2)), f2(journey_C2),
  fdeg(round(model_angle_C3)), f2(journey_C3), verdict(model_angle_C3, journey_C3)))
tex <- c(tex,
"\\begin{table}[H]",
"\\caption{All 24 country--model cases across the six verified reversal countries, under both framings, ordered by true turn sharpness.}%",
"\\label{tab:c3revcases}", "\\footnotesize", "\\setlength{\\tabcolsep}{3.5pt}",
"\\begin{tabular}{llccllcccl}", "\\toprule",
" & & & & & \\multicolumn{2}{c}{C2} & \\multicolumn{2}{c}{C3} & \\\\",
"\\cmidrule(lr){6-7}\\cmidrule(lr){8-9}",
"Country & Waves & True turn & True mag. & Model & Turn & Ratio & Turn & Ratio & C3 verdict \\\\", "\\midrule",
rowsD, "\\bottomrule", "\\end{tabular}",
"\\tabnote{Turn is the angle between the incoming and outgoing steps at the wave where the surveyed path turns most sharply (0\\dg{} = straight on, 180\\dg{} = straight back). Ratio is the model's summed step length around the bend divided by the survey's (true mag.). REAL = turn of at least 120\\dg{} and ratio of at least 0.50; sharp but hollow = turn of at least 120\\dg{} with ratio below 0.50. The C2 columns reproduce Table~\\ref{tab:revcases}.}",
"\\end{table}", "")

# Table E: per-model summary, both framings
med_txt <- function(x) fdeg(median(x))
sumE <- revs %>% group_by(model, cond) %>%
  summarise(sharp = sum(model_angle >= 120), real = sum(model_angle >= 120 & journey >= 0.5),
            hollow = sum(model_angle >= 120 & journey < 0.5),
            med_turn = med_txt(model_angle), med_ratio = f2(median(journey)), .groups = "drop")
gE <- function(m, c, v) sumE[[v]][sumE$model == m & sumE$cond == c]
rowsE <- sapply(MODEL_LEVELS, function(m) sprintf("%s & %s & %s & %s & %s & %s & %s & %s & %s \\\\",
  MODEL_PRETTY[[m]], gE(m, "C2", "sharp"), gE(m, "C3", "sharp"), gE(m, "C2", "real"), gE(m, "C3", "real"),
  gE(m, "C2", "med_turn"), gE(m, "C3", "med_turn"), gE(m, "C2", "med_ratio"), gE(m, "C3", "med_ratio")))
tex <- c(tex,
"\\begin{table}[H]", "\\small", "\\setlength{\\tabcolsep}{4pt}", "\\sbox{\\tabbox}{%",
"\\begin{tabular}{lcccccccc}", "\\toprule",
" & \\multicolumn{2}{c}{Sharp turns ($\\ge$120\\dg)} & \\multicolumn{2}{c}{Genuine} & \\multicolumn{2}{c}{Median turn at bend} & \\multicolumn{2}{c}{Median magnitude ratio} \\\\",
"\\cmidrule(lr){2-3}\\cmidrule(lr){4-5}\\cmidrule(lr){6-7}\\cmidrule(lr){8-9}",
"Model & C2 & C3 & C2 & C3 & C2 & C3 & C2 & C3 \\\\", "\\midrule",
rowsE, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
"\\caption{Per-model reversal summary under the year-anchored (C2) and survey-recall (C3) framings (six verified reversals).}%",
"\\label{tab:c3revsummary}", "\\usebox{\\tabbox}\\par",
"\\tabnote{Counts are out of six. With six countries the counts are descriptive and are not compared statistically. The C2 columns reproduce Table~\\ref{tab:revsummary}.}",
"\\end{minipage}", "\\end{table}")

writeLines(tex, "SI_C3_tables.tex")
cat("wrote SI_C3_tables.tex (", length(tex), "lines )\n")

#'
