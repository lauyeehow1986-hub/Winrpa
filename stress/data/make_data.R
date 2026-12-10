# Generates the synthetic CardioSys data. Every name and number is made up.
# Rscript stress/data/make_data.R   (run from the repository root)
set.seed(20261210)
n <- 30
first <- c("Aiden", "Bella", "Chen", "Divya", "Elias", "Farah", "Goh", "Hana",
           "Ivan", "Jia", "Kumar", "Lina", "Marco", "Nadia", "Omar")
last <- c("Tan", "Lim", "Ng", "Rahman", "Pillai", "Wong", "Ortiz", "Koh",
          "Iyer", "Sato", "Brooks", "Haddad", "Chua", "Novak", "Reyes")
procs <- c("Coronary angiogram", "PCI with stent (LAD)", "PCI with stent (RCA)",
           "Right heart catheterisation", "Left heart catheterisation",
           "Fractional flow reserve", "Intravascular ultrasound")
docs <- c("Dr A. Seow", "Dr M. Varga", "Dr P. Nair", "Dr K. Hollis")
meds <- c("Aspirin 100 mg", "Clopidogrel 75 mg", "Ticagrelor 90 mg",
          "Atorvastatin 40 mg", "Bisoprolol 2.5 mg", "Heparin 5000 IU",
          "GTN 0.4 mg SL", "Ramipril 5 mg")
missing_opts <- c("Contrast volume", "Access site", "Fluoroscopy time", "Allergy status")


d <- data.frame(
  proc_no = sprintf("CP-2026-%04d", seq_len(n)),
  mrn = sprintf("M%07d", sample(1e6:9e6, n)),
  patient_name = paste(sample(first, n, TRUE), sample(last, n, TRUE)),
  dob = format(as.Date("1940-01-01") + sample(0:25000, n), "%Y-%m-%d"),
  sex = sample(c("F", "M"), n, TRUE),
  procedure = sample(procs, n, TRUE),
  proc_date = format(as.Date("2026-11-01") + sample(0:38, n, TRUE), "%Y-%m-%d"),
  cardiologist = sample(docs, n, TRUE),
  lvef = sample(25:70, n, TRUE),
  ao_pressure = sprintf("%d/%d", sample(105:165, n, TRUE), sample(55:95, n, TRUE)),
  lv_edp = sample(6:28, n, TRUE),
  cardiac_output = round(runif(n, 3.2, 7.1), 1),
  medications = vapply(seq_len(n), function(i) paste(sample(meds, sample(2:4, 1)), collapse = ";"), ""),
  missing_field = "",
  signed = "Y",
  stringsAsFactors = FALSE
)
# Fixed interruptions: every 3rd record has a missing field, every 4th is unsigned.
d$missing_field[seq(2, n, 3)] <- sample(missing_opts, length(seq(2, n, 3)), TRUE)
d$signed[seq(3, n, 4)] <- "N"

stopifnot(!any(grepl(",", as.matrix(d))))  # files are written unquoted
here <- if (file.exists("stress/data")) "stress/data" else "."
utils::write.csv(d, file.path(here, "procedures.csv"), row.names = FALSE, quote = FALSE)
run <- data.frame(proc_no = c(d$proc_no[c(1, 2, 3, 5, 8, 11, 14, 17, 20, 23, 26)], "CP-2026-9999"))
utils::write.csv(run, file.path(here, "run_list.csv"), row.names = FALSE, quote = FALSE)
cat("wrote", nrow(d), "procedures and", nrow(run), "run-list rows to", here, "\n")
