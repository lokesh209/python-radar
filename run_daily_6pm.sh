#!/bin/bash
# ═══════════════════════════════════════════════════
# Python Radar — Daily 6:00 PM Archive Generator
# ═══════════════════════════════════════════════════
#
# This script runs the full R prediction pipeline and saves
# the result as an official daily archive forecast.
#
# Schedule with crontab:
#   crontab -e
#   0 18 * * * /path/to/untitled_folder_3/run_daily_6pm.sh >> /tmp/python_radar_cron.log 2>&1
#

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

DATE=$(date +%Y-%m-%d)
ARCHIVES_DIR="outputs/archives"
FORECASTS_DIR="outputs/daily_forecasts"

echo "[$DATE $(date +%H:%M:%S)] Starting daily 6 PM forecast generation..."

# 1. Run the core prediction pipeline
echo "Running R prediction pipeline..."
Rscript 04_Daily_Forecast_Pipeline.R -d "$DATE" -w "data/raw/water/water_levels_2026-02-23.csv"

if [ $? -ne 0 ]; then
    echo "ERROR: Prediction pipeline failed!"
    exit 1
fi

# 2. Generate GeoJSON for Mapbox
TIF_FILE="$FORECASTS_DIR/Forecast_${DATE}.tif"
JSON_FILE="$FORECASTS_DIR/Forecast_${DATE}.geojson"
echo "Converting TIF to GeoJSON..."
Rscript convert_tif_to_geojson.R "$TIF_FILE" "$JSON_FILE"

# 3. Generate visualization PNGs
echo "Generating R visualization maps..."
Rscript 05_Visualize_Forecast.R -d "$DATE" -o "$FORECASTS_DIR"
Rscript 06_Visualize_Catch_Overlay.R -d "$DATE" -o "$FORECASTS_DIR"

# 4. Copy to archives (official daily forecast)
echo "Copying to archives..."
mkdir -p "$ARCHIVES_DIR"
for f in "$FORECASTS_DIR/Forecast_${DATE}"*; do
    if [ -f "$f" ]; then
        cp "$f" "$ARCHIVES_DIR/"
        echo "  Archived: $(basename $f)"
    fi
done

echo "[$DATE $(date +%H:%M:%S)] Daily forecast archived successfully!"
