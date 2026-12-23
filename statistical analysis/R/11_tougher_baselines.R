#' # 11 — Tougher snapshot baselines: cultural zones, identification, and a frozen model
#'
#' Distance to the truth, judged against the global centroid or a prompt that names no country, is a lenient test of snapshot accuracy. This file tests the models against three harder comparisons. It needs no new model calls and writes only new files whose names start with `baseline_`.
#'
#' 1. **Cultural-zone baseline.** Place each country at the average position of the other sample countries in its Inglehart–Welzel cultural zone. A model that beats this knows more than the country's zone.
#' 2. **Identification.** Is a model's placement of a country closer to that country's true position than to any of the other 39 countries? Chance is 1 in 40.
#' 3. **Frozen-model baseline.** For earlier waves, does a model's year-specific (C2) answer beat simply reusing its own answer for the latest wave? If not, the movement the model adds when given a year carries no information.
#'
#' Run from the analysis folder. It sources `R/00_setup.R` for the paper's bootstrap helpers.
#'
#+ setup
source("R/00_setup.R")
suppressPackageStartupMessages(library(tibble))

needed  <- c("country_wave_coords.rds", "model_coords.rds", "c2_matched.rds", "classification.rds")
missing <- needed[!file.exists(needed)]
if (length(missing)) stop("Run from the analysis folder. Missing: ", paste(missing, collapse = ", "))

gt   <- readRDS("country_wave_coords.rds") %>%
  transmute(country = iso, wave = as.integer(wave), gt1 = Dim1, gt2 = Dim2)
mc   <- readRDS("model_coords.rds")
c2   <- readRDS("c2_matched.rds") %>% mutate(wave = as.integer(wave))
clsf <- readRDS("classification.rds") %>% select(country = iso, class)
c3   <- if (file.exists("c3_matched.rds")) readRDS("c3_matched.rds") %>% mutate(wave = as.integer(wave)) else NULL

latest_gt <- gt %>% group_by(country) %>% filter(wave == max(wave)) %>% ungroup()

# Point estimate + paired country bootstrap interval, in the paper's model order.
est_ci <- function(df, col, stat = mean, ref = 0) {
  bm  <- boot_paired(df, col, stat = stat)
  est <- df %>% group_by(model) %>% summarise(est = stat(.data[[col]], na.rm = TRUE), .groups = "drop")
  tibble(model = colnames(bm),
         lo = apply(bm, 2, quantile, 0.025, na.rm = TRUE),
         hi = apply(bm, 2, quantile, 0.975, na.rm = TRUE)) %>%
    left_join(est, by = "model") %>%
    mutate(verdict = case_when(lo > ref ~ paste("above", ref), hi < ref ~ paste("below", ref),
                               TRUE ~ paste("includes", ref)),
           model = factor(model, levels = MODEL_LEVELS)) %>%
    arrange(model) %>% select(model, est, lo, hi, verdict)
}
show <- function(t, label) {
  cat("\n=== ", label, " ===\n", sep = "")
  print(as.data.frame(t %>% mutate(across(c(est, lo, hi), ~ round(.x, 3)))), row.names = FALSE)
  invisible(t)
}

#'
#' ## Cultural zones
#'
#' Zones follow the Inglehart–Welzel World Cultural Map 2023 (WVS website) and the zone legend of Tao et al. (2024, *PNAS Nexus*, Fig. 1), which agree for every country listed. Two notes: the 2023 map draws Chile inside the West & South Asia outline and Indonesia inside the African-Islamic outline, but marks both with their own zone's colour, which is the assignment used here. Cyprus appears on neither figure and could not be confirmed from the map files; it is placed in Orthodox Europe on heritage grounds, and Part 1b shows the result does not depend on that choice. The sample has no Catholic Europe country, and only two in Protestant Europe, so the Protestant Europe baseline for each is the other country alone.
#'
#+ zones
zones <- tribble(
  ~country, ~zone,
  "ARG", "Latin America",     "AUS", "English-speaking",  "BRA", "Latin America",
  "CAN", "English-speaking",  "CHL", "Latin America",     "CHN", "Confucian",
  "COL", "Latin America",     "CYP", "Orthodox Europe",   "DEU", "Protestant Europe",
  "EGY", "African-Islamic",   "HKG", "Confucian",         "IDN", "West & South Asia",
  "IND", "West & South Asia", "IRN", "African-Islamic",   "IRQ", "African-Islamic",
  "JOR", "African-Islamic",   "JPN", "Confucian",         "KGZ", "African-Islamic",
  "KOR", "Confucian",         "MAR", "African-Islamic",   "MEX", "Latin America",
  "MYS", "West & South Asia", "NGA", "African-Islamic",   "NLD", "Protestant Europe",
  "NZL", "English-speaking",  "PAK", "African-Islamic",   "PER", "Latin America",
  "PHL", "Latin America",     "ROU", "Orthodox Europe",   "RUS", "Orthodox Europe",
  "SGP", "West & South Asia", "SRB", "Orthodox Europe",   "THA", "West & South Asia",
  "TUR", "African-Islamic",   "TWN", "Confucian",         "UKR", "Orthodox Europe",
  "URY", "Latin America",     "USA", "English-speaking",  "VNM", "West & South Asia",
  "ZWE", "African-Islamic")
stopifnot(setequal(zones$country, latest_gt$country))
zones %>% count(zone, name = "countries") %>% print()

#'
#' ## Part 1: The cultural-zone baseline
#'
#' The baseline places each country at the mean latest-wave position of the *other* sample countries in its zone (leave-one-out), using the survey's own coordinates. It is a demanding comparison: it knows each country's zone exactly and the true positions of its neighbours. `gain` = baseline distance minus model distance, so a positive value means the model places the country closer than its zone average does.
#'
#+ zone-baseline
zone_base <- latest_gt %>% inner_join(zones, by = "country") %>%
  group_by(zone) %>%
  mutate(n_zone = n(),
         z1 = (sum(gt1) - gt1) / (n_zone - 1),
         z2 = (sum(gt2) - gt2) / (n_zone - 1)) %>% ungroup() %>%
  mutate(zone_dist = sqrt((z1 - gt1)^2 + (z2 - gt2)^2)) %>%
  select(country, zone, n_zone, z1, z2, zone_dist)

cat("Zone baseline: mean distance to truth =", round(mean(zone_base$zone_dist), 3),
    "| median =", round(median(zone_base$zone_dist), 3), "\n")

model_latest <- bind_rows(
  C1 = mc %>% filter(condition == "C1") %>% select(model, country, Dim1, Dim2),
  C2 = c2 %>% group_by(model, country) %>% filter(wave == max(wave)) %>% ungroup() %>%
         select(model, country, Dim1, Dim2),
  .id = "cond") %>%
  inner_join(latest_gt, by = "country") %>%
  mutate(model_dist = sqrt((Dim1 - gt1)^2 + (Dim2 - gt2)^2)) %>%
  inner_join(zone_base, by = "country") %>%
  mutate(gain = zone_dist - model_dist, beats = as.numeric(model_dist < zone_dist))

zone_res <- list()
for (k in c("C1", "C2")) {
  d <- model_latest %>% filter(cond == k)
  zone_res[[k]] <- list(
    model = est_ci(d, "model_dist"),
    gain  = show(est_ci(d, "gain"), sprintf("%s: zone-baseline distance minus model distance (> 0 = model beats its zone average)", k)),
    beats = show(est_ci(d, "beats", ref = 0.5), sprintf("%s: share of countries where the model beats the zone baseline", k)))
}

cat("\n=== by zone (C1): mean model distance vs zone-baseline distance ===\n")
model_latest %>% filter(cond == "C1") %>%
  group_by(zone, model) %>% summarise(model_dist = mean(model_dist), .groups = "drop") %>%
  pivot_wider(names_from = model, values_from = model_dist) %>%
  left_join(zone_base %>% group_by(zone) %>%
              summarise(n = n(), zone_baseline = mean(zone_dist), .groups = "drop"), by = "zone") %>%
  mutate(across(where(is.double), ~ round(.x, 3))) %>% print(width = Inf)

#'
#' ## Part 1b: Sensitivity of the zone baseline
#'
#' The zone result could depend on two choices. Germany and the Netherlands are each other's only zone-mate and sit close together, which makes their zone baseline unusually hard to beat. Cyprus's zone could not be confirmed from the published maps. The gain and share of countries beating the baseline are recomputed (C1) under each alternative. The first row must reproduce Part 1 exactly.
#'
#+ zone-sensitivity
zone_gain <- function(zz, drop = character(0)) {
  zb <- latest_gt %>% filter(!country %in% drop) %>% inner_join(zz, by = "country") %>%
    group_by(zone) %>% mutate(n_zone = n()) %>% filter(n_zone > 1) %>%
    mutate(z1 = (sum(gt1) - gt1) / (n_zone - 1), z2 = (sum(gt2) - gt2) / (n_zone - 1)) %>% ungroup() %>%
    mutate(zone_dist = sqrt((z1 - gt1)^2 + (z2 - gt2)^2)) %>% select(country, zone_dist)
  model_latest %>% filter(cond == "C1", country %in% zb$country) %>%
    select(model, country, model_dist) %>% inner_join(zb, by = "country") %>%
    mutate(gain = zone_dist - model_dist, beats = as.numeric(model_dist < zone_dist))
}

cyp_wsa <- zones %>% mutate(zone = ifelse(country == "CYP", "West & South Asia", zone))
specs <- list(
  "Main analysis"                         = list(z = zones,   drop = character(0)),
  "Without Germany and the Netherlands"   = list(z = zones,   drop = c("DEU", "NLD")),
  "Cyprus in West \\& South Asia"         = list(z = cyp_wsa, drop = character(0)),
  "Without Cyprus"                        = list(z = zones,   drop = "CYP"),
  "Without Germany, the Netherlands and Cyprus" = list(z = zones, drop = c("DEU", "NLD", "CYP")))

sens <- bind_rows(lapply(names(specs), function(nm) {
  d <- zone_gain(specs[[nm]]$z, specs[[nm]]$drop)
  g <- est_ci(d, "gain"); b <- est_ci(d, "beats", ref = 0.5)
  tibble(spec = nm, n = n_distinct(d$country), model = g$model,
         gain = g$est, gain_lo = g$lo, gain_hi = g$hi,
         beats = b$est, beats_lo = b$lo, beats_hi = b$hi,
         zone_mean = mean(d$zone_dist[d$model == d$model[1]]))
}))

sens %>% mutate(across(where(is.double), ~ round(.x, 3)),
                gain_sig = ifelse(gain_lo > 0 | gain_hi < 0, "*", ""),
                beats_sig = ifelse(beats_lo > 0.5 | beats_hi < 0.5, "*", "")) %>%
  select(spec, n, model, zone_mean, gain, gain_lo, gain_hi, gain_sig, beats, beats_sig) %>%
  print(n = Inf, width = Inf)

#'
#' ## Part 2: Identification against the other 39 countries
#'
#' For each model and country, the 40 true latest-wave positions are ranked by their distance to the model's placement. Rank 1 means the model's placement is closer to the right country than to any other. The same is done for the zone baseline, which by construction cannot single out a country within its zone.
#'
#+ identification
rank_target <- function(p1, p2, target) {
  d <- sqrt((latest_gt$gt1 - p1)^2 + (latest_gt$gt2 - p2)^2)
  rank(d, ties.method = "min")[latest_gt$country == target]
}

ident <- model_latest %>% rowwise() %>%
  mutate(rank = rank_target(Dim1, Dim2, country)) %>% ungroup() %>%
  mutate(top1 = as.numeric(rank == 1), top3 = as.numeric(rank <= 3))

zone_ident <- zone_base %>% rowwise() %>% mutate(rank = rank_target(z1, z2, country)) %>% ungroup()
cat("Zone baseline: top-1 =", round(mean(zone_ident$rank == 1), 3),
    "| top-3 =", round(mean(zone_ident$rank <= 3), 3),
    "| median rank =", median(zone_ident$rank), "of 40 | chance top-1 = 0.025\n")

ident_res <- list()
for (k in c("C1", "C2")) {
  d <- ident %>% filter(cond == k)
  ident_res[[k]] <- list(
    top1 = show(est_ci(d, "top1", ref = 1 / 40), sprintf("%s: share placed closest to the right country (chance = 0.025)", k)),
    top3 = show(est_ci(d, "top3", ref = 3 / 40), sprintf("%s: share with the right country among the 3 closest (chance = 0.075)", k)),
    rank = d %>% group_by(model) %>% summarise(median_rank = median(rank), mean_rank = mean(rank), .groups = "drop"))
  cat("\n", k, " ranks:\n", sep = ""); print(ident_res[[k]]$rank)
}

cat("\n=== countries no model identifies (C1, rank > 3 for all four models) ===\n")
ident %>% filter(cond == "C1") %>% group_by(country) %>%
  summarise(best_rank = min(rank), .groups = "drop") %>% filter(best_rank > 3) %>%
  left_join(zones, by = "country") %>% arrange(desc(best_rank)) %>% print(n = Inf)

#'
#' ## Part 3: The frozen-model baseline for earlier waves
#'
#' For each model, country and earlier wave, compare two distances to that wave's true position: the model's year-specific C2 answer, and the model's own latest-wave answer reused unchanged (frozen). `gain` = frozen distance minus year-specific distance, averaged over a country's earlier waves. A positive gain means naming the year moved the answer toward where the country actually was. The maximum possible gain is how far the country really moved (a perfect model would gain exactly that), so the gain is also reported as a share of the country's true movement. Restricted to the 36 countries with measured movement.
#'
#+ frozen
frozen_fun <- function(d) {
  last <- d %>% group_by(model, country) %>% filter(wave == max(wave)) %>% ungroup() %>%
    select(model, country, f1 = Dim1, f2 = Dim2, last_wave = wave, t1 = gt1, t2 = gt2)
  d %>% inner_join(last, by = c("model", "country")) %>% filter(wave < last_wave) %>%
    mutate(d_year   = sqrt((Dim1 - gt1)^2 + (Dim2 - gt2)^2),
           d_frozen = sqrt((f1 - gt1)^2 + (f2 - gt2)^2),
           true_move = sqrt((t1 - gt1)^2 + (t2 - gt2)^2)) %>%
    group_by(model, country) %>%
    summarise(gain = mean(d_frozen - d_year), true_move = mean(true_move),
              d_year = mean(d_year), d_frozen = mean(d_frozen), .groups = "drop") %>%
    left_join(clsf, by = "country") %>% filter(class != "stable")
}

frozen <- list(C2 = frozen_fun(c2))
if (!is.null(c3)) frozen$C3 <- frozen_fun(c3)

frozen_res <- list()
for (k in names(frozen)) {
  d <- frozen[[k]]
  frozen_res[[k]] <- list(
    gain = show(est_ci(d, "gain"), sprintf("%s: frozen distance minus year-specific distance, earlier waves (> 0 = the year helps)", k)),
    summary = d %>% group_by(model) %>%
      summarise(mean_gain = mean(gain), mean_true_move = mean(true_move),
                share_of_possible = mean(gain) / mean(true_move),
                d_year = mean(d_year), d_frozen = mean(d_frozen), .groups = "drop"))
  cat("\n", k, ": gain as a share of the maximum possible (the country's true movement):\n", sep = "")
  print(as.data.frame(frozen_res[[k]]$summary %>% mutate(across(where(is.double), ~ round(.x, 3)))), row.names = FALSE)
}

#'
#' ## Part 4: Supplementary tables (LaTeX)
#'
#' Writes `SI_baseline_tables.tex` in the same style as the existing SI tables.
#'
#+ si-tables
f3 <- function(x) ifelse(is.na(x), "---",
        ifelse(round(x, 3) < 0, paste0("\\mn", sprintf("%.3f", abs(x))), sprintf("%.3f", x)))
cellci <- function(t, m, ref = 0) {
  r <- t[t$model == m, ]
  paste0(f3(r$est), " [", f3(r$lo), ", ", f3(r$hi), "]", ifelse(r$lo > ref | r$hi < ref, "$^{*}$", ""))
}

rowsA <- sapply(MODEL_LEVELS, function(m) sprintf("%s & %s & %s & %s & %s & %s \\\\",
  MODEL_PRETTY[[m]], f3(zone_res$C1$model$est[zone_res$C1$model$model == m]),
  cellci(zone_res$C1$gain, m), cellci(zone_res$C1$beats, m, 0.5),
  cellci(ident_res$C1$top1, m, 1 / 40), cellci(ident_res$C1$top3, m, 3 / 40)))
zone_line <- sprintf("Zone baseline & %s & --- & --- & %s & %s \\\\",
  f3(mean(zone_base$zone_dist)), f3(mean(zone_ident$rank == 1)), f3(mean(zone_ident$rank <= 3)))

tex <- c("% ---------------------------------------------------------------",
         "% Snapshot baselines. Generated by 11_tougher_baselines.qmd",
         "% ---------------------------------------------------------------",
         "\\begin{table}[H]", "\\scriptsize", "\\setlength{\\tabcolsep}{3pt}", "\\sbox{\\tabbox}{%",
         "\\begin{tabular}{lccccc}", "\\toprule",
         " & & \\multicolumn{2}{c}{Against the zone baseline} & \\multicolumn{2}{c}{Identification among 40} \\\\",
         "\\cmidrule(lr){3-4}\\cmidrule(lr){5-6}",
         "Placement & Distance & Gain & Share beating & Closest (top 1) & Among closest 3 \\\\", "\\midrule",
         rowsA, "\\addlinespace", zone_line,
         "Chance & --- & --- & --- & 0.025 & 0.075 \\\\",
         "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
         "\\caption{Snapshot accuracy against a cultural-zone baseline and against the other 39 countries (C1, latest wave, \\textit{n} = 40).}%",
         "\\label{tab:baselines}", "\\usebox{\\tabbox}\\par",
         "\\tabnote{The zone baseline places each country at the mean latest-wave survey position of the other sample countries in its Inglehart--Welzel cultural zone. Gain is the zone-baseline distance minus the model distance, so a positive value means the model places the country closer than its zone average; $^{*}$ marks an interval excluding zero. Share beating is the share of countries for which the model is closer than the zone baseline ($^{*}$: interval excluding 0.5). Identification ranks the 40 true positions by distance to the placement; top 1 is the share of countries whose own position is the closest, top 3 the share where it is among the three closest ($^{*}$: interval excluding chance). Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}",
         "\\end{minipage}", "\\end{table}", "")

frows <- unlist(lapply(names(frozen_res), function(k) sapply(MODEL_LEVELS, function(m) {
  s <- frozen_res[[k]]$summary %>% filter(model == m)
  sprintf("%s & %s & %s & %s & %s & %s \\\\", MODEL_PRETTY[[m]], k, f3(s$d_year), f3(s$d_frozen),
          cellci(frozen_res[[k]]$gain, m), paste0(ifelse(round(100 * s$share_of_possible) < 0, "\\mn", ""), sprintf("%.0f\\%%", abs(100 * s$share_of_possible))))
})))
tex <- c(tex, "\\begin{table}[H]", "\\footnotesize", "\\setlength{\\tabcolsep}{4pt}", "\\sbox{\\tabbox}{%",
         "\\begin{tabular}{llcccc}", "\\toprule",
         "Model & Condition & Year-specific & Frozen & Gain from the year & Share of possible gain \\\\", "\\midrule",
         frows, "\\bottomrule", "\\end{tabular}}%", "\\begin{minipage}{\\wd\\tabbox}",
         "\\caption{Accuracy at earlier waves: year-specific answers against each model's own latest-wave answer held fixed (moving countries, \\textit{n} = 36).}%",
         "\\label{tab:frozen}", "\\usebox{\\tabbox}\\par",
         sprintf("\\tabnote{Year-specific and frozen columns are mean distances to the true position at each country's earlier waves. Frozen reuses the model's own answer for the country's latest wave. Gain is frozen minus year-specific distance, averaged over a country's earlier waves; $^{*}$ marks an interval excluding zero. Share of possible gain divides the mean gain by the mean distance the country actually moved between each earlier wave and its latest wave (mean %s), which is the gain a perfect model would achieve. Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}",
                 f3(mean(frozen$C2$true_move[frozen$C2$model == MODEL_LEVELS[1]]))),
         "\\end{minipage}", "\\end{table}")

srows <- unlist(lapply(names(specs), function(nm) {
  d <- sens %>% filter(spec == nm) %>% mutate(model = factor(model, levels = MODEL_LEVELS)) %>% arrange(model)
  c(sprintf("\\multicolumn{4}{l}{\\textit{%s} (\\textit{n} = %d; zone baseline %s)} \\\\", nm, d$n[1], f3(d$zone_mean[1])),
    sprintf("\\quad %s & %s [%s, %s]%s & %s [%s, %s]%s \\\\", MODEL_PRETTY[as.character(d$model)],
            f3(d$gain), f3(d$gain_lo), f3(d$gain_hi), ifelse(d$gain_lo > 0 | d$gain_hi < 0, "$^{*}$", ""),
            f3(d$beats), f3(d$beats_lo), f3(d$beats_hi), ifelse(d$beats_lo > 0.5 | d$beats_hi < 0.5, "$^{*}$", "")),
    if (nm != tail(names(specs), 1)) "\\addlinespace" else NULL)
}))
tex <- c(tex, "", "\\begin{table}[H]", "\\footnotesize", "\\setlength{\\tabcolsep}{4pt}", "\\sbox{\\tabbox}{%",
         "\\begin{tabular}{lcc}", "\\toprule",
         "Specification and model & Gain over zone baseline & Share beating \\\\", "\\midrule",
         gsub("\\\\multicolumn\\{4\\}", "\\\\multicolumn{3}", srows), "\\bottomrule", "\\end{tabular}}%",
         "\\begin{minipage}{\\wd\\tabbox}",
         "\\caption{Sensitivity of the cultural-zone comparison to the zone assignments and to the two-country Protestant Europe zone (C1, latest wave).}%",
         "\\label{tab:zonesens}", "\\usebox{\\tabbox}\\par",
         "\\tabnote{Germany and the Netherlands are each other's only zone-mate in the sample. Cyprus's zone could not be confirmed from the published cultural map; it is placed in Orthodox Europe in the main analysis. Gain is the zone-baseline distance minus the model distance ($^{*}$: interval excluding zero); share beating is the share of countries placed closer than the zone baseline ($^{*}$: interval excluding 0.5). Brackets are 2.5th and 97.5th percentiles of 2{,}000 country-resampled bootstrap replicates.}",
         "\\end{minipage}", "\\end{table}")
writeLines(tex, "SI_baseline_tables.tex")
saveRDS(list(zones = zones, zone_base = zone_base, zone_sensitivity = sens, model_latest = model_latest, zone_res = zone_res,
             ident = ident, ident_res = ident_res, zone_ident = zone_ident,
             frozen = frozen, frozen_res = frozen_res), "baseline_results.rds")
cat("wrote SI_baseline_tables.tex and baseline_results.rds\n")

#'
