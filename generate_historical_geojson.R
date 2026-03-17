suppressPackageStartupMessages({
    library(sf)
    library(dplyr)
})

catches <- read.csv("hpg_trainingdata_clean.csv") %>% filter(detect == 1)
catches$X <- catches$X * 1000
catches$Y <- catches$Y * 1000

# Convert to sf object with EPSG:3086 (Florida Albers)
v_catches <- st_as_sf(catches, coords = c("X", "Y"), crs = 3086)

# Transform to WGS 84
v_wgs <- st_transform(v_catches, crs = 4326)

if (!dir.exists("outputs")) dir.create("outputs")
write_sf(v_wgs, "outputs/historical_catches.geojson", delete_dsn = TRUE)
cat("Wrote", nrow(v_wgs), "points to outputs/historical_catches.geojson\n")
