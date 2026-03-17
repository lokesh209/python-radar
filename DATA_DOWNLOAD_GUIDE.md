# 📥 Data Download Guide (Python Radar)

This guide walks you through exactly how to get the files needed for the daily forecast.

---

## 1. Water Level Data (SFWMD DB Hydro)

**Goal:** Download a CSV file containing daily stage (water level) data for the previous day.

1.  **Go to:** [SFWMD DBHydro Insights](https://www.sfwmd.gov/dbhydro)
2.  **Click:** "Access DBHydro Insights" (or Launch App).
3.  **Search/Filter:**
    *   **Data Type:** "Flow/Stage" or "Stage"
    *   **Frequency:** "Daily"
    *   **Region:** "WCA-3A" (This is the key area for Pythons, but checks WCA-1, WCA-2 too if possible).
    *   *Alternative (Old DBHydro Browser):* If you prefer the old list, search for these specific stations: `3A-28`, `3A-3`, `3A-4`, `3A-NE`.
4.  **Select Date Range:**
    *   **Start Date:** Yesterday
    *   **End Date:** Yesterday
5.  **Download:**
    *   Click the **Export** button.
    *   Choose **CSV** format.
    *   **Save as:** `water.csv` (or similar).

---

## 2. Fire Data (NASA FIRMS)

**Goal:** Download a Shapefile of active fires for Florida/SE USA.

1.  **Go to:** [NASA FIRMS Archive Download](https://firms.modaps.eosdis.nasa.gov/download/)
2.  **Select Data Source:** "VIIRS" (S-NPP or NOAA-20) is usually best, or "MODIS". 
    *   *Recommendation:* **VIIRS S-NPP (375m)** for higher resolution.
3.  **Create New Request:**
    *   **Area**: "Custom Region" or "Country" -> "United States".
    *   **Date**: Yesterday (e.g., if today is Feb 6, choose Feb 5).
    *   **Format**: **Shapefile** (.shp).
4.  **Submit:**
    *   You may need to enter your email.
    *   They will email you a download link immediately.
5.  **Download & Unzip:**
    *   Download the ZIP file.
    *   **Extract/Unzip** it. You should see files like `.shp`, `.shx`, `.dbf`, `.prj`.
    *   **Note:** When using the Python Radar App, verify you select **ALL** of these files.

---

## 3. Run the App
Once you have `water.csv` and the fire shapefiles:
1.  Open `app.R` in RStudio.
2.  Click **Run App**.
3.  Upload the files you just downloaded.
