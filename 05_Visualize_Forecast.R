################################################################################
# 05_Visualize_Forecast.R
#
# Purpose:
#   Renders the Forecast GeoTIFF as a PNG overlaid on a South Florida basemap.
#   Accepts --date and --outdir arguments.
#
# Usage:
#   Rscript 05_Visualize_Forecast.R -d "2026-02-28" -o "outputs/archive"
################################################################################

if (!require("pacman")) install.packages("pacman", repos = "https://cloud.r-project.org")
pacman::p_load(terra, sf, ggplot2, optparse)

if (exists("APP_TARGET_DATE", envir = .GlobalEnv)) {
  opt <- list(
    date = as.character(APP_TARGET_DATE),
    outdir = APP_OUTDIR
  )
} else {
  option_list <- list(
    make_option(c("-d", "--date"),
      type = "character", default = as.character(Sys.Date()),
      help = "Date of Forecast (YYYY-MM-DD)"
    ),
    make_option(c("-o", "--outdir"),
      type = "character", default = "outputs/archive",
      help = "Directory where the TIF lives"
    )
  )
  opt <- parse_args(OptionParser(option_list = option_list))
}

# 1. Load Raster ---------------------------------------------------------------
target_file <- file.path(opt$outdir, paste0("Forecast_", opt$date, ".tif"))
if (!file.exists(target_file)) stop("Forecast file not found: ", target_file)
cat("Visualizing:", basename(target_file), "\n")

r <- rast(target_file)

# Reproject raster to WGS84 (EPSG:4326) so it aligns with map package outlines
r_wgs <- project(r, "EPSG:4326", method = "bilinear")

# Convert raster to data frame for ggplot
df <- as.data.frame(r_wgs, xy = TRUE)
names(df) <- c("lon", "lat", "prob")

# Mask out areas below 30% to clean up the map for hunters
df <- df[!is.na(df$prob) & df$prob >= 0.30, ]

# 2. Get South Florida outline from built-in maps package ----------------------
if (!require("maps", quietly = TRUE)) install.packages("maps", repos = "https://cloud.r-project.org")
library(maps)
fl_map <- map("county", "florida", fill = TRUE, plot = FALSE)
fl_sf <- st_as_sf(fl_map, coords = c("x", "y"), crs = 4326)

# Pull Florida state outline too
fl_state <- map("state", "florida", fill = TRUE, plot = FALSE)
fl_state_sf <- st_as_sf(fl_state, coords = c("x", "y"), crs = 4326)

# Focus bounding box on South Florida (where predictions occur)
lon_min <- max(min(df$lon) - 0.3, -82.0)
lon_max <- min(max(df$lon) + 0.3, -79.8)
lat_min <- max(min(df$lat) - 0.3, 24.2)
lat_max <- min(max(df$lat) + 0.3, 27.5)

# 2.5 Load Area of Interest Boundary (if available) ----------------------------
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

# 3. Plot with ggplot2 ---------------------------------------------------------
p <- ggplot() +
  # County grid (light grey fill for context)
  geom_sf(data = fl_sf, fill = "grey90", color = "grey70", linewidth = 0.3) +
  # Heatmap overlay
  geom_tile(data = df, aes(x = lon, y = lat, fill = prob), alpha = 0.85) +
  scale_fill_gradientn(
    colours = c("#0072B2", "#F0E442", "#D55E00", "#CC0000"),
    limits  = c(0.30, 0.70),
    breaks  = c(0.30, 0.40, 0.50, 0.60, 0.70),
    oob     = scales::squish,
    labels  = scales::percent,
    name    = "Python\nProb."
  ) +
  # State border on top
  geom_sf(data = fl_state_sf, fill = NA, color = "grey30", linewidth = 0.8)

# Optionally draw the Area of Interest border in prominent red
if (!is.null(aoi_sf)) {
  p <- p + geom_sf(data = aoi_sf, fill = NA, color = "#ff0000", linewidth = 1.0, linetype = "dashed")
}

p <- p +
  coord_sf(xlim = c(lon_min, lon_max), ylim = c(lat_min, lat_max), expand = FALSE) +
  labs(
    title = paste("Python Radar: Forecast for", opt$date),
    subtitle = paste("Generated:", format(Sys.time(), "%b %d, %Y at %I:%M %p", tz = "America/New_York")),
    x = NULL, y = NULL
  ) +
  theme_minimal(base_size = 11) +
  theme(
    panel.background = element_rect(fill = "#cce5f5"), # light blue for water
    panel.grid       = element_line(color = "white", linewidth = 0.2),
    legend.position  = "right",
    plot.title       = element_text(face = "bold", size = 13),
    plot.subtitle    = element_text(size = 9, color = "grey40")
  )

# 4. Save ----------------------------------------------------------------------
output_png <- sub(".tif$", ".png", target_file)
ggsave(output_png, plot = p, width = 10, height = 9, dpi = 150)

cat("Saved to:", output_png, "\n")
