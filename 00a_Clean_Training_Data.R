################################################################################
# 00a_Clean_Training_Data.R
#
# Purpose:
#   Loads the original full training dataset and the user-provided Excel sheet
#   of fraudulent captures. Performs a spatial location match to strictly
#   remove any training records that correspond to the fraud locations.
#   Outputs a purified training dataset for model retraining.
################################################################################

if (!require("pacman")) install.packages("pacman", repos = "https://cloud.r-project.org")
pacman::p_load(tidyverse, sf, terra, readxl)

cat("=================================================\n")
cat(" Removing Fraud Captures from Training Data\n")
cat("=================================================\n")

# 1. Load Original Training Data
cat("Loading original training data: hpg_trainingdata.csv...\n")
original_train <- read.csv("hpg_trainingdata.csv")
cat("Original rows:", nrow(original_train), "\n")

# Only check detection points for fraud, background non-detects remain untouched
catches <- original_train %>% filter(detect == 1)
backgrounds <- original_train %>% filter(detect == 0)

# Convert catches to spatial object (EPSG:3086 assumed for Florida, but they are in KM! So we leave as numeric for projection matching)
# Actually, the easiest way is to project the WGS84 Frauds to EPSG:3086, then divide their coords by 1000 to match `hpg_trainingdata`.

# 2. Load Fraud Data
cat("Loading fraud records: data/georeferenced/FraudCaptures_022626.xlsx...\n")
frauds <- read_excel("data/georeferenced/FraudCaptures_022626.xlsx")
cat("Fraud rows loaded:", nrow(frauds), "\n")

# Filter out rows missing spatial coordinates
frauds_clean <- frauds %>% filter(!is.na(x) & !is.na(y))

# Convert fraud to spatial object (WGS84 is Longitude x, Latitude y)
sf_frauds_wgs84 <- st_as_sf(frauds_clean, coords = c("x", "y"), crs = 4326, remove = FALSE)

# Project to EPSG:3086 (Meters)
sf_frauds_3086 <- st_transform(sf_frauds_wgs84, 3086)

# Extract coordinates and scale to KM to match the training data
fraud_coords_km <- st_coordinates(sf_frauds_3086) / 1000
sf_frauds <- st_as_sf(data.frame(fraud_coords_km), coords = c("X", "Y"), crs = NA)

# Create a generic planar spatial object for the catches too since both are now just KM units
sf_catches <- st_as_sf(catches, coords = c("X", "Y"), crs = NA, remove = FALSE)

# 3. Spatial Anti-Join (Remove points that intersect linearly)
# We will use a highly strict tolerance (0.1 KM = 100 meters distance) to match frauds to training data
cat("Spatially matching frauds to training dataset points...\n")
distances <- st_distance(sf_catches, sf_frauds)

# Find any catch that is within 0.1 KM of a fraud point
is_fraud <- apply(distances, 1, function(row_dists) any(as.numeric(row_dists) < 0.1))

# Filter out the matches
clean_catches <- sf_catches[!is_fraud, ]
cat("Identified and removed", sum(is_fraud), "fraudulent training points.\n")

# Drop the sf geometry to return to a standard dataframe
clean_catches_df <- st_drop_geometry(clean_catches)

# 4. Reconstruct and Save Clean Training Data
cat("Recompiling full clean dataset...\n")
final_clean_df <- bind_rows(clean_catches_df, backgrounds)

# Sort back into the original order
final_clean_df <- final_clean_df %>% arrange(date)

cat("Final clean rows:", nrow(final_clean_df), "\n")
write.csv(final_clean_df, "hpg_trainingdata_clean.csv", row.names = FALSE)
cat("Success! Clean dataset saved to: hpg_trainingdata_clean.csv\n")
cat("=================================================\n")
