# Python Radar Daily Forecast Pipeline

This package automates the generation of daily Python distribution forecasts for Florida.

## 📂 File Structure

*   `00_Setup_Model.R`: **One-time setup script**. Trains the model and saves it.
*   `04_Daily_Forecast_Pipeline.R`: **Daily pipeline script**. Generates the forecast map.
*   `data/`: Directory for input data (Shapefiles, CSVs).
*   `outputs/`: Directory for results (Models, Forecast Maps).

## 🚀 Quick Start

### 1. Install Dependencies
Open R or RStudio and run:
```r
install.packages(c("tidyverse", "terra", "sf", "httr", "jsonlite", "gstat", "geoR", "lubridate", "optparse", "sdmTMB", "pacman"))
```

### 2. One-Time Setup
Run this **once** to analyze the training data and save the model.
```bash
Rscript 00_Setup_Model.R
```
*   This will create `outputs/models/final_python_model.rds` and `outputs/models/scaling_stats.rds`.

### 3. Daily Usage
To generate a forecast for **Tomorrow**, you need:
1.  **Water Level CSV**: Download from DB Hydro (Previous Day).
2.  **Fire Shapefile**: Download from NASA FIRMS (Previous Day).

Run the pipeline:
```bash
Rscript 04_Daily_Forecast_Pipeline.R \
  --water="downloads/water_levels_20260205.csv" \
  --fire="downloads/fire_archive_20260205.shp" \
  --date="2026-02-06"
```

*   **--date**: The target date for the forecast (default: Tomorrow).
*   **--water**: Path to the DB Hydro CSV.
*   **--fire**: Path to the NASA FIRMS Shapefile.

### 4. Output
The forecast map will be saved as:
`outputs/daily_forecasts/Forecast_YYYY-MM-DD.tif`

---

## 📱 Method B: Graphical App (Easy Mode)
If you prefer a point-and-click interface:

1.  Open RStudio.
2.  Open `app.R`.
3.  Click the **"Run App"** button (top right of script editor).
4.  In the App:
    *   Select Date.
    *   Upload your Water CSV.
    *   (Optional) Upload Fire Shapefile. **If you leave this empty, the App will automatically download the latest NASA data!**
    *   Click **"Generate Forecast"**.

---
## 📊 Data Sources

| Variable | Source | Action |
|---|---|---|
| **Weather** | Open-Meteo API | **Automated** (Handled by script) |
| **Water Level** | SFWMD DB Hydro | **Manual Download** (CSV) |
| **Fire** | NASA FIRMS | **Manual Download** (Shapefile) |
