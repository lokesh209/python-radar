suppressPackageStartupMessages(library(sf))
x <- read_sf("outputs/daily_forecasts/Forecast_2026-03-10.geojson")
print(table(x$class_id))
