################################################################################
# 06_Visualize_Catch_Overlay.R
#
# Purpose:
#   Loads the Forecast GeoTIFF and the historical python catch dataset.
#   Plots the forecasted probability map over South Florida and overlays
#   red dots where historical catches occurred locally in areas that are
#   currently predicted to be >30% favorable.
#
# Usage:
#   Rscript 06_Visualize_Catch_Overlay.R -d "2026-02-28" -o "outputs/archive"
################################################################################

if (!require("pacman")) install.packages("pacman", repos = "https://cloud.r-project.org")
pacman::p_load(terra, sf, lubridate, dplyr, ggplot2, optparse)

if (exists("APP_TARGET_DATE", envir = .GlobalEnv)) {
    opt <- list(
        date = as.character(APP_TARGET_DATE),
        outdir = APP_OUTDIR
    )
} else {
    option_list <- list(
        make_option(c("-d", "--date"), type = "character", default = as.character(Sys.Date()), help = "Date of Forecast (YYYY-MM-DD)"),
        make_option(c("-o", "--outdir"), type = "character", default = "outputs/archive", help = "Directory where the TIF is located")
    )
    opt <- parse_args(OptionParser(option_list = option_list))
}

cat("=================================================\n")
cat(" Generating Historical Validation Catch Overlay \n")
cat("=================================================\n")

# 1. Target Forecast File ------------------------------------------------
target_file <- file.path(opt$outdir, paste0("Forecast_", opt$date, ".tif"))
if (!file.exists(target_file)) stop("No forecast files found at: ", target_file)

cat("Target Raster:", basename(target_file), "\n")

# 2. Load Raster & Prepare for ggplot ------------------------------------------
r <- rast(target_file)
proj_crs <- crs(r)

# Reproject raster to WGS84 (EPSG:4326) for plotting compatibility
r_wgs <- project(r, "EPSG:4326", method = "bilinear")
# Convert to DataFrame
df_rast <- as.data.frame(r_wgs, xy = TRUE)
names(df_rast) <- c("lon", "lat", "prob")

# Mask out areas below 30% to clean up the map for hunters
df_rast <- df_rast[!is.na(df_rast$prob) & df_rast$prob >= 0.30, ]

# 3. Load Historical Catch Data -----------------------------------------------
training_path <- "hpg_trainingdata_clean.csv"
if (!file.exists(training_path)) stop("Error: 'hpg_trainingdata_clean.csv' missing.")

cat("Loading historical catches...\n")
catch_df <- read.csv(training_path)

# Filter for only positive catches (detect == 1)
# Note: X and Y in this CSV were exported from EPSG:3086 (Florida Albers)
catches <- catch_df %>% filter(detect == 1)
cat("Total historical catches loaded:", nrow(catches), "\n")

# Convert km to meters to match the Raster projection native units
catches$X <- catches$X * 1000
catches$Y <- catches$Y * 1000

# Convert to sf object with the native EPSG:3086 CRS
v_catches <- st_as_sf(catches, coords = c("X", "Y"), crs = 3086)

# 4. Extract Predicted Probabilities at Catch Locations -----------------------
cat("Extracting raster values at historical locations...\n")
# Extract values using the native projection
extracted <- terra::extract(r, vect(v_catches))
prob_col_name <- names(extracted)[2]

# Append probabilities back
v_catches$prob <- extracted[[prob_col_name]]

# Filter for "Favorable" Locations (>30%)
threshold <- 0.3
v_favorable <- v_catches %>% filter(!is.na(prob) & prob >= threshold)
cat("Catches in >30% favorable zones:", nrow(v_favorable), "\n")

# Transform points to WGS84 for ggplot mapping
v_favorable_wgs <- st_transform(v_favorable, crs = 4326)

# 5. Get South Florida basemap -------------------------------------------------
if (!require("maps", quietly = TRUE)) install.packages("maps", repos = "https://cloud.r-project.org")
library(maps)
fl_map <- map("county", "florida", fill = TRUE, plot = FALSE)
fl_sf <- st_as_sf(fl_map, coords = c("x", "y"), crs = 4326)

fl_state <- map("state", "florida", fill = TRUE, plot = FALSE)
fl_state_sf <- st_as_sf(fl_state, coords = c("x", "y"), crs = 4326)

# Set map boundaries based on the prediction raster
lon_min <- max(min(df_rast$lon) - 0.3, -82.0)
lon_max <- min(max(df_rast$lon) + 0.3, -79.8)
lat_min <- max(min(df_rast$lat) - 0.3, 24.2)
lat_max <- min(max(df_rast$lat) + 0.3, 27.5)

# 5.5 Load Area of Interest Boundary (if available) ----------------------------
aoi_path <- "data/Area for forecast/areaOFinterest.shp"
aoi_sf <- NULL
if (file.exists(aoi_path)) {
    aoi_sf <- tryCatch(st_read(aoi_path, quiet = TRUE), error = function(e) NULL)
    if (!is.null(aoi_sf)) {
        aoi_sf <- st_transform(aoi_sf, 4326)
        # Tightly bound the map to the Area of Interest with a small buffer
        bbox <- st_bbox(aoi_sf)
        x_range <- bbox["xmax"] - bbox["xmin"]
        y_range <- bbox["ymax"] - bbox["ymin"]
        lon_min <- bbox["xmin"] - x_range * 0.1
        lon_max <- bbox["xmax"] + x_range * 0.1
        lat_min <- bbox["ymin"] - y_range * 0.1
        lat_max <- bbox["ymax"] + y_range * 0.1
    }
}

# 6. Plot & Save PNG & GeoJSON -------------------------------------------------
output_png <- sub(".tif$", "_historical_overlay.png", target_file)
cat("Rendering map to:", output_png, "\n")

output_geojson <- sub(".tif$", "_historical.geojson", target_file)
cat("Exporting targeted interactive GeoJSON to:", output_geojson, "\n")
write_sf(v_favorable_wgs, output_geojson, delete_dsn = TRUE)

p <- ggplot() +
    # Map background
    geom_sf(data = fl_sf, fill = "grey90", color = "grey70", linewidth = 0.3) +
    # Prediction heatmap
    geom_tile(data = df_rast, aes(x = lon, y = lat, fill = prob), alpha = 0.85) +
    scale_fill_gradientn(
        colours = c("#0072B2", "#F0E442", "#D55E00", "#CC0000"),
        limits  = c(0.30, 0.70),
        breaks  = c(0.30, 0.40, 0.50, 0.60, 0.70),
        oob     = scales::squish,
        labels  = scales::percent,
        name    = "Predicted\nProb."
    ) +
    # State border
    geom_sf(data = fl_state_sf, fill = NA, color = "grey30", linewidth = 0.8) +
    # Historical Caught Pythons (Black Dots for contrast against red probability zones)
    geom_sf(data = v_favorable_wgs, fill = "black", color = "white", shape = 21, size = 1.8, stroke = 0.5)

# Optionally draw the Area of Interest border in prominent red
if (!is.null(aoi_sf)) {
    p <- p + geom_sf(data = aoi_sf, fill = NA, color = "#ff0000", linewidth = 1.0, linetype = "dashed")
}

p <- p +
    # Bounding box limits
    coord_sf(xlim = c(lon_min, lon_max), ylim = c(lat_min, lat_max), expand = FALSE) +
    labs(
        title = paste("Validation Overlay:", opt$date),
        subtitle = paste0("Showing historical captures within current >30% probability zones.\nGenerated: ", format(Sys.time(), "%b %d, %Y at %I:%M %p", tz = "America/New_York")),
        x = NULL, y = NULL
    ) +
    theme_minimal(base_size = 11) +
    theme(
        panel.background = element_rect(fill = "#cce5f5"),
        panel.grid       = element_line(color = "white", linewidth = 0.2),
        legend.position  = "right",
        plot.title       = element_text(face = "bold", size = 13),
        plot.subtitle    = element_text(size = 9, color = "grey40")
    )

ggsave(output_png, plot = p, width = 10, height = 9, dpi = 150)

cat("Success! Validation map saved to:", output_png, "\n")
cat("=================================================\n")
