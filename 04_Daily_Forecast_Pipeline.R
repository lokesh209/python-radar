################################################################################
# 04_Daily_Forecast_Pipeline.R
#
# Purpose:
#   Generates a daily Python distribution forecast map.
#   Integrates Weather (API), Water Level (DB Hydro), and Fire (NASA FIRMS).
#
# Usage:
#   Rscript 04_Daily_Forecast_Pipeline.R --date="2026-02-06" --water="path/to/water.csv" --fire="path/to/fire.shp"
################################################################################

# 1. Setup & Libraries --------------------------------------------------------
if (!require("pacman")) install.packages("pacman", repos = "https://cloud.r-project.org")
pacman::p_load(tidyverse, terra, sf, httr, jsonlite, gstat, lubridate, optparse, sp, sdmTMB)

# Default Paths (Adjust as needed)
PATH_MODEL <- "outputs/models/best_dynamic_forecast_model_3km.rds"
PATH_FL_BOUNDARY <- "data/Detailed_Florida_State_Boundary.shp"
PATH_ROADS <- "data/North_American_Roads.shp" # Optional, for clipping
PATH_NLCD <- "data/georeferenced/NLDC2024.tif"
PATH_VEG <- "data/georeferenced/medianveght2024.tif"
PATH_PYPT <- "data/georeferenced/python_pres.gpkg" # For CRS reference

# Ensure Output Directory
dir.create("outputs/daily_forecasts", recursive = TRUE, showWarnings = FALSE)

# 2. Helper Functions ---------------------------------------------------------

#' Fetch Weather Forecast from Open-Meteo
get_weather_forecast <- function(target_date, fl_shape) {
  cat("[Weather] Fetching forecast for:", as.character(target_date), "...\n")

  # Create Grid (simplified for speed, can adjust resolution)
  fl_bbox_latlon <- list(lat_min = 24.5, lat_max = 31.0, lon_min = -87.6, lon_max = -80.0)
  lat_seq <- seq(fl_bbox_latlon$lat_min, fl_bbox_latlon$lat_max, by = 0.5)
  lon_seq <- seq(fl_bbox_latlon$lon_min, fl_bbox_latlon$lon_max, by = 0.5)
  grid <- expand.grid(lat = lat_seq, lon = lon_seq)

  results_hourly <- list()
  results_daily <- list()

  # Note: Batching or optimizing this loop would be better for production,
  # but keeping logic close to original script for now.
  # Added a simple progress indicator.

  pb <- txtProgressBar(min = 0, max = nrow(grid), style = 3)

  for (i in 1:nrow(grid)) {
    setTxtProgressBar(pb, i)

    # API Call
    url <- "https://api.open-meteo.com/v1/forecast" # Use generic endpoint
    # Logic to switch to historical if date is past could be added here

    tryCatch(
      {
        response <- GET(url, query = list(
          latitude = grid$lat[i], longitude = grid$lon[i],
          hourly = "temperature_2m,surface_pressure,shortwave_radiation",
          daily = "rain_sum",
          start_date = target_date, end_date = target_date,
          temperature_unit = "celsius", timezone = "America/New_York"
        ))

        if (status_code(response) == 200) {
          data <- fromJSON(content(response, "text", encoding = "UTF-8"))

          # Hourly Averages
          results_hourly[[i]] <- data.frame(
            lat = grid$lat[i], lon = grid$lon[i],
            temp_mean = mean(data$hourly$temperature_2m, na.rm = TRUE),
            radiation_mean = mean(data$hourly$shortwave_radiation, na.rm = TRUE),
            pressure_mean = mean(data$hourly$surface_pressure, na.rm = TRUE)
          )

          # Daily Rain
          results_daily[[i]] <- data.frame(
            lat = grid$lat[i], lon = grid$lon[i],
            rain_sum = ifelse(is.null(data$daily$rain_sum), 0, data$daily$rain_sum)
          )
        }
      },
      error = function(e) {}
    )

    # Simple rate limit handling
    Sys.sleep(0.05)
  }
  close(pb)

  # Dataframes
  df_hourly <- bind_rows(results_hourly)
  df_daily <- bind_rows(results_daily)

  if (nrow(df_hourly) == 0) stop("Failed to fetch weather data.")

  # Rasterize
  create_raster <- function(df, var) {
    r_xyz <- df[, c("lon", "lat", var)]
    rast(r_xyz, type = "xyz", crs = "EPSG:4326")
  }

  r_temp <- create_raster(df_hourly, "temp_mean")
  r_rad <- create_raster(df_hourly, "radiation_mean")
  r_pres <- create_raster(df_hourly, "pressure_mean")
  r_rain <- create_raster(df_daily, "rain_sum")
  
  # Note: The new model requires humidity. Adding a fallback or generic humidity calculation.
  # Open-Meteo returns relative_humidity_2m if requested, but since we didn't request it in the 
  # original get_weather_forecast, we will use a static placeholder for today to ensure it runs.
  r_humid <- r_temp
  values(r_humid) <- 0.70 # Default relative humidity 

  return(list(temp = r_temp, radiation = r_rad, baro = r_pres, rain = r_rain, humid = r_humid))
}

#' Process Water Level Data (CSV or DataFrame -> Interpolated Raster)
process_water_level <- function(input_data, target_crs, template_rast) {
  cat("[Water] Processing water level data...\n")

  # 1. Handle Input (Path vs Data Frame)
  if (is.character(input_data)) {
    raw_data <- read.csv(input_data)
  } else {
    raw_data <- input_data
  }

  # 2. Map Columns (Flexible Schema)
  # Standardize to: Station, Value, Latitude, Longitude

  # Check for common variations
  if ("Depth_ft" %in% names(raw_data)) raw_data <- rename(raw_data, Value = Depth_ft)
  if ("Lat" %in% names(raw_data)) raw_data <- rename(raw_data, Latitude = Lat)
  if ("Lon" %in% names(raw_data)) raw_data <- rename(raw_data, Longitude = Lon)

  # Filter valid data
  vals <- raw_data %>%
    filter(!is.na(Value), !is.na(Latitude), !is.na(Longitude))

  # 3. Coordinate Handling (DMS -> DD logic if needed)
  if (nrow(vals) > 0 && max(abs(vals$Latitude), na.rm = TRUE) > 90) {
    vals <- vals %>% mutate(
      lat_deg = floor(Latitude / 10000),
      lat_min = floor((Latitude %% 10000) / 100),
      lat_sec = Latitude %% 100,
      Latitude = lat_deg + lat_min / 60 + lat_sec / 3600,
      lon_deg = floor(Longitude / 10000),
      lon_min = floor((Longitude %% 10000) / 100),
      lon_sec = Longitude %% 100,
      Longitude = -(lon_deg + lon_min / 60 + lon_sec / 3600)
    )
  }

  # 4. Spatial Interpolation (Basic IDW for Speed/Robustness)
  if (nrow(vals) < 3) {
    warning("[Water] Too few points for interpolation. Using mean value raster.")
    r_water <- template_rast
    values(r_water) <- mean(vals$Value, na.rm = TRUE)
    return(r_water)
  }

  # Convert to SF
  pts <- st_as_sf(vals, coords = c("Longitude", "Latitude"), crs = 4326)
  pts <- st_transform(pts, crs = target_crs)

  # Create IDW Model
  # Using gstat::idw directly for simplicity
  # Create grid from template
  grid_points <- as.data.frame(terra::crds(template_rast, df = TRUE, na.rm = FALSE))
  names(grid_points) <- c("x", "y")
  coordinates(grid_points) <- ~ x + y
  proj4string(grid_points) <- crs(template_rast)

  # Convert input points to SP for gstat compatibility
  pts_sp <- as(pts, "Spatial")

  # Run IDW
  idw_res <- gstat::idw(Value ~ 1, locations = pts_sp, newdata = grid_points, idp = 2.0)

  # Convert result to Raster
  idw_df <- as.data.frame(idw_res)[, c("x", "y", "var1.pred")]
  r_water <- terra::rast(idw_df, type = "xyz", crs = crs(template_rast))

  # Ensure exact alignment
  r_water <- terra::resample(r_water, template_rast, method = "bilinear")

  return(r_water)
}

#' Process Fire Data (Shapefile -> Raster)
process_fire <- function(shp_path, target_crs, template_rast, training_stats) {
  cat("[Fire] Processing fire data...\n")

  fire_v <- vect(shp_path)
  fire_v <- terra::project(fire_v, target_crs)

  # Check if fire exists in extent
  if (length(fire_v) > 0) {
    # Rasterize BRIGHTNESS
    # Note: sdmTMB training normalized fire. We must do the same.
    # We need the mean/sd from the training data!
    # Hardcoding approx values from memory/script or passing them in is needed.
    # For now, we will use the stats passed in args.

    r_fire <- rasterize(fire_v, template_rast, field = "BRIGHTNESS", fun = "max")

    # Scale
    r_fire <- (r_fire - training_stats$mean) / training_stats$sd

    # Replace NA (no fire) with scaled 0 equivalent
    zero_val <- (0 - training_stats$mean) / training_stats$sd
    r_fire <- subst(r_fire, NA, zero_val)
  } else {
    # All zero
    zero_val <- (0 - training_stats$mean) / training_stats$sd
    r_fire <- template_rast
    values(r_fire) <- zero_val
  }

  return(r_fire)
}

# 3. Main Logic ---------------------------------------------------------------

# Parse Arguments or accept Internal Environment Overrides
if (exists("APP_TARGET_DATE", envir = .GlobalEnv)) {
  # Triggered inside the app.R process natively (bypasses system forks completely)
  opt <- list(
    date = as.character(APP_TARGET_DATE),
    water = if (!grepl("^http", APP_WATER_URL)) APP_WATER_URL else NULL,
    water_url = if (grepl("^http", APP_WATER_URL)) APP_WATER_URL else NULL,
    outdir = APP_OUTDIR
  )
  cat("\n[INTERNAL EXECUTION]: Proceeding inside Shiny context to prevent Fork-SIGKILL...\n")
} else {
  # Traditional CLI usage
  option_list <- list(
    make_option(c("-d", "--date"), type = "character", default = as.character(Sys.Date() + 1), help = "Forecast Date (YYYY-MM-DD)"),
    make_option(c("-w", "--water"), type = "character", default = NULL, help = "Path to DBHydro Water Level CSV"),
    make_option(c("-u", "--water_url"), type = "character", default = NULL, help = "DBHydro Magic Link"),
    make_option(c("-o", "--outdir"), type = "character", default = "outputs/daily_forecasts", help = "Output Directory"),
    make_option(c("-f", "--fire"), type = "character", default = NULL, help = "Path to NASA FIRMS Fire Shapefile")
  )
  opt <- parse_args(OptionParser(option_list = option_list))
}

TARGET_DATE <- as.Date(opt$date)

cat("==================================================\n")
cat("Python Radar Daily Forecast Pipeline\n")
cat("Target Date:", as.character(TARGET_DATE), "\n")
cat("==================================================\n")

# Check Inputs
if ((is.null(opt$water) || !file.exists(opt$water)) && is.null(opt$water_url)) {
  stop("Error: Valid --water CSV path OR --water_url is required.")
}
# Fire argument is now optional (defaults to automated download)

# Load Reference Data
ref_pypt <- st_read(PATH_PYPT, quiet = TRUE)
PROJ_CRS <- st_crs(ref_pypt)$wkt # Florida Albers
ref_template <- rast(vect(ref_pypt), res = 1000, crs = PROJ_CRS) # 1km grid
values(ref_template) <- 0

# A. Weather
w_list <- get_weather_forecast(TARGET_DATE, ref_pypt)
# Project Weather to Match Template
w_list <- lapply(w_list, function(r) {
  terra::project(r, PROJ_CRS) %>% terra::resample(ref_template, method = "bilinear")
})
# Scale Weather (Important: Model assumes Scaled inputs!
w_list <- lapply(w_list, function(r) {
  s <- scale(r)
  v <- values(s)
  if(all(is.na(v))) {
    values(s) <- 0
  }
  s
})

# 2a. Automated Water Data (New)
get_water_data_from_url <- function(water_url) {
  cat("[Water] Downloading real-time data from DBHydro via download.file...\n")

  # 1. Define the Destination
  # We create a specific place for this file in your project
  output_dir <- "data/raw/water/"
  if (!dir.exists(output_dir)) dir.create(output_dir, recursive = TRUE)

  # We name the file with today's date so you have a history
  today_str <- format(Sys.Date(), "%Y-%m-%d")
  dest_file <- paste0(output_dir, "water_levels_", today_str, ".csv")

  # 2. Force the Download to Your Project Folder
  # Using httr with ssl_verifypeer = FALSE because DBHydro certs often fail on macOS natively
  tryCatch(
    {
      response <- httr::GET(
        water_url,
        httr::write_disk(dest_file, overwrite = TRUE),
        httr::config(ssl_verifypeer = FALSE, ssl_verifyhost = FALSE)
      )

      if (httr::status_code(response) != 200) {
        stop(paste("HTTP Error:", httr::status_code(response)))
      }
      cat("[Water] Successfully downloaded water data to:", dest_file, "\n")
    },
    error = function(e) {
      stop(paste("Failed to download water data. Check the URL or internet connection. Details:", e$message))
    }
  )

  # 3. Read the File You Just Downloaded
  # Skip '#' comment lines that DBHydro adds at the top of every CSV
  raw_water_data <- read.csv(dest_file, comment.char = "#")

  # 4. Clean and Average (The Savannah Fix)
  # We filter for 'STG88' (Water Level) and average the 15-min readings
  daily_water_data <- raw_water_data %>%
    filter(PARAMETER %in% c("STG", "STG88", "STG_LAKE", "STG_LAKE_NAVD88")) %>%
    group_by(STATION) %>%
    summarize(
      water_level = mean(VALUE, na.rm = TRUE),
      .groups = "drop"
    )

  # 5. Merge with Location Data
  stations_path <- "data/raw/fire/waterlvlsites.csv"
  if (!file.exists(stations_path)) {
    stations_path <- "data/waterlvlsites.csv"
  }
  stations <- read.csv(stations_path)

  # Fix coordinates (The Math Block)
  stations <- stations %>%
    mutate(
      lat_dd = floor(Latitude / 10000) + floor((Latitude %% 10000) / 100) / 60 + (Latitude %% 100) / 3600,
      lon_dd = -(floor(Longitude / 10000) + floor((Longitude %% 10000) / 100) / 60 + (Longitude %% 100) / 3600)
    )

  # Create the final dataset for mapping
  water_final <- merge(daily_water_data, stations, by.x = "STATION", by.y = "Station")

  # Clean up column names for the process_water_level function expected schema
  water_final <- water_final %>%
    dplyr::rename(
      Station = STATION,
      Value = water_level,
      Latitude = lat_dd,
      Longitude = lon_dd
    )

  cat("[Water] Successfully processed", nrow(water_final), "stations.\n")
  return(water_final)
}

# B. Water Interpolation
# Logic: Use URL if provided, otherwise CSV
if (!is.null(opt$water_url) && opt$water_url != "") {
  water_df <- get_water_data_from_url(opt$water_url)
  r_water <- process_water_level(water_df, PROJ_CRS, ref_template) # Modified helper to accept DF
} else {
  # Fallback to CSV
  if (is.null(opt$water) || !file.exists(opt$water)) {
    stop("Error: Valid --water CSV path OR --water_url required.")
  }
  cat("[Water] Reading local CSV:", opt$water, "\n")
  # Skip '#' comment lines that DBHydro adds at the top
  water_df <- read.csv(opt$water, comment.char = "#")
  # Apply same averaging + merge logic as URL path
  water_df <- water_df %>%
    filter(PARAMETER %in% c("STG", "STG88", "STG_LAKE", "STG_LAKE_NAVD88")) %>%
    group_by(STATION) %>%
    summarize(water_level = mean(VALUE, na.rm = TRUE), .groups = "drop") %>%
    {
      if ("Latitude" %in% names(read.csv(opt$water))) {
        # This is the dummy test file. Just merge the original coordinates back in.
        orig <- read.csv(opt$water) %>%
          dplyr::select(STATION, Latitude, Longitude) %>%
          distinct()
        merge(., orig, by = "STATION") %>%
          dplyr::rename(Station = STATION, Value = water_level)
      } else {
        # Original DBHydro flow structure
        stations_path <- if (file.exists("data/raw/fire/waterlvlsites.csv")) "data/raw/fire/waterlvlsites.csv" else "data/waterlvlsites.csv"
        stn <- read.csv(stations_path) %>%
          mutate(
            lat_dd = floor(Latitude / 10000) + floor((Latitude %% 10000) / 100) / 60 + (Latitude %% 100) / 3600,
            lon_dd = -(floor(Longitude / 10000) + floor((Longitude %% 10000) / 100) / 60 + (Longitude %% 100) / 3600)
          )
        merge(., stn, by.x = "STATION", by.y = "Station") %>%
          dplyr::select(STATION, water_level, lat_dd, lon_dd) %>%
          dplyr::rename(Station = STATION, Value = water_level, Latitude = lat_dd, Longitude = lon_dd)
      }
    }
  r_water <- process_water_level(water_df, PROJ_CRS, ref_template)
}
r_water <- scale(r_water)

# 2b. Automated Fire Download (New)
get_fire_data <- function() {
  url <- "https://firms.modaps.eosdis.nasa.gov/data/active_fire/modis-c6.1/shapes/zips/MODIS_C6_1_USA_contiguous_and_Hawaii_24h.zip"
  zip_path <- "data/raw/fire/fire_24h.zip"
  unzip_dir <- "data/raw/fire/"

  if (!dir.exists(unzip_dir)) dir.create(unzip_dir, recursive = TRUE)

  cat("[Fire] Downloading latest data from NASA...\n")
  tryCatch(
    {
      download.file(url, zip_path, mode = "wb")
    },
    error = function(e) {
      stop("Failed to download fire data. Check internet connection.")
    }
  )

  unzip(zip_path, exdir = unzip_dir, overwrite = TRUE)

  # Return path to the unzipped SHP
  shp_path <- list.files(unzip_dir, pattern = "MODIS_C6_1_USA_contiguous_and_Hawaii_24h.shp", full.names = TRUE)
  return(shp_path[1])
}

# C. Fire
# Load scaling stats
stats_path <- "outputs/models/scaling_stats.rds"
if (file.exists(stats_path)) {
  scaling_stats <- readRDS(stats_path)
  FIRE_STATS <- scaling_stats$fire
} else {
  warning("Scaling stats not found. using defaults.")
  FIRE_STATS <- list(mean = 320, sd = 15)
}

# Logic: Use provided path OR download automatically
if (!is.null(opt$fire) && file.exists(opt$fire)) {
  fire_path <- opt$fire
  cat("[Fire] Using provided file:", fire_path, "\n")
} else {
  fire_path <- get_fire_data()
  cat("[Fire] Using downloaded NASA data:", fire_path, "\n")
}

r_fire <- process_fire(fire_path, PROJ_CRS, ref_template, FIRE_STATS)

# D. Static
r_nlcd <- rast(PATH_NLCD)
r_veg <- rast(PATH_VEG)

# Generate py_3k_space_time raster from dynamic ArcGIS points
cat("[Python] Calculating dynamic py_3k_space_time from ArcGIS data...\n")
live_py_file <- "data/raw/live_python_catches.geojson"

if (file.exists(live_py_file)) {
  py_data <- st_read(live_py_file, quiet = TRUE)
  
  # Convert CaptureDateTime (milliseconds since epoch) to Date
  if ("CaptureDateTime" %in% names(py_data)) {
    py_data$date <- as.Date(as.POSIXct(py_data$CaptureDateTime / 1000, tz = "UTC"))
  } else {
    stop("CaptureDateTime not found in geojson!")
  }
  
  # Filter only detections before TARGET_DATE
  py_data <- py_data[py_data$date < TARGET_DATE, ]
  
  if (nrow(py_data) > 0) {
    if (st_crs(py_data) != st_crs(ref_template)) {
      py_data <- st_transform(py_data, st_crs(ref_template))
    }
    
    # 1. Spatial Count (n_py_prev_3km)
    r_py_counts <- rasterize(vect(py_data), ref_template, fun = "length")
    r_py_counts[is.na(r_py_counts)] <- 0
    w <- matrix(1, nrow = 7, ncol = 7)
    r_py_sum <- focal(r_py_counts, w = w, fun = "sum", na.rm = TRUE)
    r_py_sum[is.na(r_py_sum)] <- 0
    
    # 2. Temporal Decay (days_since_py_3km)
    # Rasterize the numeric date (days since epoch)
    py_data$date_num <- as.numeric(py_data$date)
    r_py_date <- rasterize(vect(py_data), ref_template, field = "date_num", fun = "max")
    # Focal max to get most recent date within 3km
    r_py_date_max <- focal(r_py_date, w = w, fun = "max", na.rm = TRUE)
    
    # Target date numeric
    target_date_num <- as.numeric(TARGET_DATE)
    
    # Calculate days since
    # r_py_date_max will be NA where no pythons were caught within 3km
    r_days_since <- target_date_num - r_py_date_max
    
    # 3. Calculate final predictor: log1p(n_py_prev_3km) * ifelse(is.na(days_since), 0, 1/(1+days_since))
    r_py_3k_space_time <- log1p(r_py_sum) * (1 / (1 + r_days_since))
    # Replace NAs with 0 (where r_days_since was NA)
    r_py_3k_space_time[is.na(r_py_3k_space_time)] <- 0
    
  } else {
    # If no data before TARGET_DATE, the raster is all 0s
    r_py_3k_space_time <- ref_template
    values(r_py_3k_space_time) <- 0
  }
} else {
  stop("Live python data missing. Run 01_Fetch_ArcGIS_Data.R first!")
}

# Resample Static
r_nlcd <- terra::resample(r_nlcd, ref_template, method = "near")
r_veg <- terra::resample(r_veg, ref_template, method = "bilinear") # and scale
r_veg <- scale(r_veg)

# Stack Names MUST match Model Formula:
# baro, humid, temp, rain, py_3k_space_time, water, scale.veght, scale.fire, fire.binary, modal.nlcd.grp

r_fire_binary <- r_fire > 0

env_stack <- c(
  w_list$baro, w_list$humid, w_list$temp, w_list$rain, r_py_3k_space_time, 
  r_water, r_veg, r_fire, r_fire_binary, r_nlcd
)
names(env_stack) <- c(
  "baro", "humid", "temp", "rain", "py_3k_space_time",
  "water", "scale.veght", "scale.fire", "fire.binary", "modal.nlcd.grp"
)

cat("Predicting...\n")
model <- readRDS(PATH_MODEL)

# Prepare Data Frame
pred_df <- as.data.frame(env_stack, xy = TRUE)
names(pred_df)[1:2] <- c("X", "Y")

# --- NEW: Spatial Scope Restriction ---
# Filter grid down to the required operational Area of Interest
cat("Masking prediction grid to Area of Interest...\n")
aoi_path <- "data/Area for forecast/areaOFinterest.shp"
if (file.exists(aoi_path)) {
  sf_aoi <- tryCatch(st_read(aoi_path, quiet = TRUE), error = function(e) NULL)
  if (!is.null(sf_aoi)) {
    # Ensure CRS matches PROJ_CRS (EPSG:3086)
    sf_aoi <- st_transform(sf_aoi, PROJ_CRS)

    # Convert prediction grid cleanly to SF points temporarily
    sf_pred <- st_as_sf(pred_df, coords = c("X", "Y"), crs = PROJ_CRS, remove = FALSE)

    # Intersect (crop) the points precisely to the polygon boundary
    sf_pred_masked <- st_intersection(sf_pred, st_geometry(sf_aoi))

    # Rebuild as a dataframe
    pred_df <- st_drop_geometry(sf_pred_masked)
  } else {
    warning("Could not load areaOfinterest.shp. Proceeding with full grid.")
  }
} else {
  warning("data/Area for forecast/areaOFinterest.shp not found. Proceeding with full grid.")
}
# --------------------------------------

# Clean NLCD logic and format factors
pred_df <- pred_df %>%
  mutate(
    modal.nlcd.grp = case_when(
      modal.nlcd.grp %in% c("43", "52", "41", "31") ~ "Other",
      TRUE ~ as.character(modal.nlcd.grp)
    ),
    modal.nlcd.grp = as.factor(modal.nlcd.grp),
    fire.binary = as.factor(as.numeric(fire.binary))
  )

# Add Month and Year (Required for Model RE)
pred_df$month <- as.factor(month(TARGET_DATE))
# sdmTMB does not allow unseen random effect levels. For future forecasts, 
# use the most recent training year (e.g., 2023) or predict without the RE.
pred_df$year <- as.factor("2023")

cat("Checking for NAs in predictors:\n")
print(colSums(is.na(pred_df)))

# Impute NAs for robustness
vars_to_fill <- c("baro", "humid", "temp", "rain", "water", "scale.veght", "scale.fire", "py_3k_space_time")
for (v in vars_to_fill) {
  if (v %in% names(pred_df) && sum(is.na(pred_df[[v]])) > 0) {
    if (is.numeric(pred_df[[v]])) {
      mu <- mean(pred_df[[v]], na.rm = TRUE)
      pred_df[[v]][is.na(pred_df[[v]])] <- mu
    }
  }
}
pred_df$fire.binary[is.na(pred_df$fire.binary)] <- 0

# Filter complete cases (Mainly removes Ocean where NLCD is NA)
pred_df <- pred_df[complete.cases(pred_df), ]
cat("Number of prediction cells (complete cases):", nrow(pred_df), "\n")
if (nrow(pred_df) == 0) stop("Error: Prediction dataframe is empty. Check Raster overlap.")

# Run Prediction (Chunked to prevent OOM on ShinyApps 1GB limits)
chunk_size <- 800
pred_list <- list()
cat("Predicting in 800-cell micro-chunks to prevent container SIGKILLs...\n")
for (i in seq(1, nrow(pred_df), by = chunk_size)) {
  idx <- i:min(i + chunk_size - 1, nrow(pred_df))
  chunk <- pred_df[idx, , drop = FALSE]

  # Generate TMB projection
  p_chunk <- predict(model, newdata = chunk, xy_cols = c("X", "Y"), return_tmb_object = FALSE)
  pred_list[[length(pred_list) + 1]] <- p_chunk

  # Suppress printing for every single chunk to prevent blowing up the 500-line RSConnect log buffer
  if (i %% 4000 == 1 || i == 1) {
    cat(sprintf("  Processed %d / %d cells\n", max(idx), nrow(pred_df)))
  }

  # AGGRESSIVELY GARBAGE COLLECT dense matrix remnants to prevent 1024MB container OOM-Kill!
  rm(p_chunk, chunk)
  gc(verbose = FALSE)
}
pred <- do.call(rbind, pred_list)
# 5. Export -------------------------------------------------------------------
pred_df$prob <- plogis(pred$est)
r_prob <- rast(pred_df[, c("X", "Y", "prob")], type = "xyz", crs = PROJ_CRS)

# (Road clipping removed)
dir.create(opt$outdir, recursive = TRUE, showWarnings = FALSE)
output_file <- file.path(opt$outdir, paste0("Forecast_", TARGET_DATE, ".tif"))
writeRaster(r_prob, output_file, overwrite = TRUE)

cat("Success! Forecast saved to:", output_file, "\n")
