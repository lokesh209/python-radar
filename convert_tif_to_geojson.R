suppressPackageStartupMessages({
    library(terra)
    library(sf)
})

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) {
    stop("Please provide input tif file")
}
input_tif <- args[1]
output_json <- args[2]

cat("Reading", input_tif, "\n")
r <- rast(input_tif)

# 1. Project to WGS84 for Mapbox
r_wgs <- project(r, "EPSG:4326", method = "bilinear")

# 2. Reclassify probabilities into strict Mapbox integer IDs using a Matrix
# This drops <30% noise (NA) and guarantees the surviving polygons are labeled 2, 3, 4, 5
rcl_mat <- matrix(c(
    0.0, 0.3, NA, # Drop everything below 30% (make it NA)
    0.3, 0.4, 2, # 30-40% -> Class 2 (Blue)
    0.4, 0.5, 3, # 40-50% -> Class 3 (Yellow)
    0.5, 0.6, 4, # 50-60% -> Class 4 (Orange)
    0.6, 1.0, 5 # >60%   -> Class 5 (Red)
), ncol = 3, byrow = TRUE)

r_class <- classify(r_wgs, rcl = rcl_mat, include.lowest = TRUE, right = FALSE)

cat("Converting to polygons...\n")
# 3. Convert to polygons (dissolve merges adjacent cells of same class into massive single polygons)
polys <- as.polygons(r_class, dissolve = TRUE)

# Rename the first attribute directly to what Mapbox expects
names(polys) <- "class_id"

cat("Writing GeoJSON to", output_json, "\n")
writeVector(polys, output_json, filetype = "GeoJSON", overwrite = TRUE)
cat("Done! File size:", file.size(output_json) / 1024, "KB\n")
