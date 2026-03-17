################################################################################
# 00_Setup_Model.R
#
# Purpose:
#   Trains the Python detection model (sdmTMB) using the provided training data
#   and saves the model object as an .rds file.
#   This needs to be run ONLY ONCE (or whenever training data updates).
#
# Usage:
#   Rscript 00_Setup_Model.R
################################################################################

# 1. Load Packages
if (!require("pacman")) install.packages("pacman", repos = "https://cloud.r-project.org")
pacman::p_load(tidyverse, sdmTMB, lubridate)

# 2. Load Data
# Assuming 'hpg_trainingdata_clean.csv' is in the project root
if (!file.exists("hpg_trainingdata_clean.csv")) {
  stop("Error: 'hpg_trainingdata_clean.csv' not found. Please place it in the project root.")
}

cat("Loading CLEAN training data...\n")
data <- read.csv("hpg_trainingdata_clean.csv")

# 3. Data Processing
# Using logic from 'Final Forecast Script.R'

# Create Mesh (required by sdmTMB even if spatial='off' sometimes, but we'll follow script)
# The script uses make_mesh(data, c("X","Y"), cutoff=10)
mesh <- make_mesh(data, c("X", "Y"), cutoff = 10)

# Process variables
data$month <- month(data$date)
data$month <- as.factor(data$month)
data$modal.nlcd <- as.factor(data$modal.nlcd)
data$scale.fire2 <- as.vector(scale(data$fire.bright))

# Handle NLCD categories (Merging small categories)
data <- data %>%
  mutate(
    modal.nlcd.grp = case_when(
      modal.nlcd %in% c("43", "52") ~ "Other", # Problem categories
      TRUE ~ as.character(modal.nlcd)
    ),
    modal.nlcd.grp = as.factor(modal.nlcd.grp)
  )

# Define Formula
# Note: 'detect' is the response variable
model_formula <- as.formula(detect ~ temp + radiation + modal.nlcd.grp + baro + rain + scale.fire2 +
  water + scale.veght + (1 | month) + baro:rain + rain:scale.fire2 +
  water:scale.veght)

# 4. Train Model
# Using the 'ftest' specification from 'Final Forecast Script.R'
# This was identified as the best model in the manuscript.

cat("Training model (this may take a moment)...\n")

ftest <- sdmTMB(
  formula = model_formula,
  data = data,
  # mesh = mesh, # Commented out in original script for ftest
  family = binomial(link = "logit"),
  spatial = "off",
  spatiotemporal = "off",
  time = NULL
)

# 5. Save Model & Stats
output_dir <- "outputs/models"
if (!dir.exists(output_dir)) dir.create(output_dir, recursive = TRUE)

output_path <- file.path(output_dir, "final_python_model.rds")
saveRDS(ftest, output_path)

# Save Scaling Stats (Crucial for pipeline)
# We need to save the mean/sd of the training data for Fire, Veg, etc.
# so the pipeline can scale new data exactly the same way.

scaling_stats <- list(
  fire = list(mean = mean(data$fire.bright, na.rm = T), sd = sd(data$fire.bright, na.rm = T)),
  # Add others if they were manually scaled in the script,
  # but sdmTMB might handle some? The script manually scaled fire explicitly.
  # "scale.veght" seems to be pre-scaled in data?
  # Let's check the script:
  # "data$scale.veght" exists. "veght_rast <- scale(veght_rast)" is done in hindcast.
  # So we assume standard scaling (mean=0, sd=1) is fine for others if the inputs are raw?
  # Actually, `scale()` on a raster in R uses the raster's own mean/sd unless centers are provided.
  # The original script just ran `scale(veght_rast)`. This implies it scales based on the *current map's* distribution.
  # This is risky but we will stick to the script's logic for now, except for Fire which was explicit.
  fire_zero = unique(data$scale.fire2[data$fire.bright == 0]) # Special zero handling mentioned in script
)

saveRDS(scaling_stats, file.path(output_dir, "scaling_stats.rds"))

cat("Model trained and saved to:", output_path, "\n")
cat("Scaling stats saved to:", file.path(output_dir, "scaling_stats.rds"), "\n")
cat("Setup complete!\n")
