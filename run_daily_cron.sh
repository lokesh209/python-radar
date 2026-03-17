#!/bin/bash

################################################################################
# run_daily_cron.sh
# 
# Purpose:
#   Downloads today's water data, runs the spatial forecast pipeline, and 
#   generates all static PNG validation maps. Designed to run as a cron job 
#   every day at 18:00 to build the forecast archive.
# 
# Usage via crontab:
#   0 18 * * * cd /path/to/app && ./run_daily_cron.sh >> cron.log 2>&1
################################################################################

echo "================================================="
echo " Starting Daily Python Forecast Cron Job"
echo " Time: $(date)"
echo "================================================="

TARGET_DATE=$(date "+%Y-%m-%d")
echo "Target Date: $TARGET_DATE"

# 1. Download DBHydro Data for Today
# We will construct a lightweight python/R script or use curl directly.
# Using R to leverage the same exact logic as the UI for consistency.
cat << 'EOF' > run_ingest_cron.R
target_date <- Sys.Date()
cat("Downloading DBHydro CSV for:", as.character(target_date), "\n")
SFWMD_API_IDS <- paste(c("AM327", "AM331", "AM335", "AM339", "AM361", "AM363", 
                         "AM364", "42802", "42805", "43434", "42807", "AS654", 
                         "AS655", "AS747", "AS748"), collapse = ",")

api_resp <- suppressWarnings(tryCatch(
  httr::GET("https://insightsdata.api.sfwmd.gov/v1/insights-data/cont/data",
            query = list(timeseriesIds = SFWMD_API_IDS, reportType = "timeseries", 
                         format = "csv", start_date = paste0(target_date, " 00:00:00"), 
                         end_date = paste0(target_date, " 23:59:59"), datum = "NAVD88", module = "continuous"),
            httr::timeout(60), httr::add_headers(Referer = "https://insightsdata.sfwmd.gov/", 
                         Origin="https://insightsdata.sfwmd.gov", `User-Agent`="Mozilla/5.0")),
  error = function(e) NULL
))

if(is.null(api_resp) || httr::status_code(api_resp) != 200) {
  stop("API Error or Timeout")
}

raw_bytes <- httr::content(api_resp, as="raw")
dir.create("data/raw/water", recursive=TRUE, showWarnings=FALSE)
zip_path <- paste0("data/raw/water/sfwmd_cron_", target_date, ".zip")
extract_dir <- paste0("data/raw/water/extracted_cron_", target_date)
dir.create(extract_dir, recursive=TRUE, showWarnings=FALSE)
writeBin(raw_bytes, zip_path)

unzip(zip_path, exdir=extract_dir, overwrite=TRUE)
csvs <- list.files(extract_dir, pattern="\\.csv$", full.names=TRUE, recursive=TRUE)
if(length(csvs) == 0) stop("No CSV found in extracted DBHydro zip.")

target_csv <- csvs[which.max(file.info(csvs)$size)]
final_csv <- paste0("data/raw/water/water_levels_", target_date, ".csv")
invisible(file.copy(target_csv, final_csv, overwrite=TRUE))
cat(final_csv, sep="")
EOF

# Run ingest
INGEST_CSV=$(Rscript run_ingest_cron.R | tail -n 1)

if [[ ! -f "$INGEST_CSV" ]]; then
    echo "❌ Error: Failed to acquire DBHydro data. Exiting cron."
    exit 1
fi

echo "✅ DBHydro Data Acquired: $INGEST_CSV"

# 2. Run Pipeline Scripts
echo "⚙️ Running 04_Daily_Forecast_Pipeline.R..."
Rscript 04_Daily_Forecast_Pipeline.R --date="$TARGET_DATE" --water="$INGEST_CSV"

echo "🎨 Generating Static Map (05)..."
Rscript 05_Visualize_Forecast.R

echo "⭐ Generating Validation Map (06)..."
Rscript 06_Visualize_Catch_Overlay.R

# 3. Migrate Output to Persistent Archive
echo "📦 Moving maps to outputs/archive/..."
mkdir -p outputs/archive/
# Move today's generated TIF and PNGs entirely out of daily_forecasts
mv outputs/daily_forecasts/Forecast_${TARGET_DATE}* outputs/archive/

# 4. Cleanup
rm run_ingest_cron.R

echo "================================================="
echo " Cron Job Complete. Output stored in outputs/archive/"
echo "================================================="
