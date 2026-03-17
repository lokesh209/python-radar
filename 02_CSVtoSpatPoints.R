########################################
#### McCleery Lab Climate Data Prep ####
#### Savannah Troy 2025 ################
########################################

#### Library ####

library(tidyverse)
library(terra)
library(sf)

path <- list.files("data/raw/")
path <- path[c(1:6,9:10)] 
path <- paste0("data/raw/",path)
names <- as.data.frame(c("barometric","humid","radiation","temp"))
names(names) <- "names"
names$filenames <- paste0("data/georeferenced/",names$names,".gpkg")

#### Unite Values with Coords ####

# First, correct the format of the coordinates from unformatted DMS to 
# formatted decimal degrees

parse_dms <- function(coord_string, coord_type = "lat") {
  
  # Convert to character and pad with leading zeros if needed
  coord_str <- sprintf("%06d", as.numeric(coord_string))
  
  # Extract degrees, minutes, seconds
  degrees <- as.numeric(substr(coord_str, 1, 2))
  minutes <- as.numeric(substr(coord_str, 3, 4))  
  seconds <- as.numeric(substr(coord_str, 5, 6))
  
  # Convert to decimal degrees
  decimal_deg <- degrees + minutes/60 + seconds/3600
  
  # Apply sign based on coordinate type and typical Florida location
  if (coord_type == "lat") {
    # Florida latitudes are positive (North)
    return(decimal_deg)
  } else if (coord_type == "lon") {
    # Florida longitudes are negative (West)
    return(-decimal_deg)
  }
}

num <- c(1,3,5,7)
names <- cbind(num,names)

for(i in num){
  
  # Load variable values and metadata
  
  vals <- read.csv(path[i])
  meta <- read.csv(path[i+1])
  
  vals <- vals %>% filter(!is.na(VALUE))
  vals$Daily.Date <- mdy(vals$TIMESTAMP)
  vals <- vals %>% dplyr::select(STATION, Daily.Date, VALUE)
  
  meta <- meta %>%
    mutate(
      # Extract degrees, minutes, seconds for latitude (2-digit degrees)
      lat_deg = floor(Latitude / 10000),
      lat_min = floor((Latitude %% 10000) / 100),
      lat_sec = Latitude %% 100,
      
      # Extract degrees, minutes, seconds for longitude (2-digit degrees)
      lon_deg = floor(Longitude / 10000),
      lon_min = floor((Longitude %% 10000) / 100), 
      lon_sec = Longitude %% 100,
      
      # Format as DMS strings
      lat_dms = sprintf("%02.0f°%02.0f'%04.1f\"", lat_deg, lat_min, lat_sec),
      lon_dms = sprintf("%02.0f°%02.0f'%04.1f\"", lon_deg, lon_min, lon_sec),
      
      # Convert to decimal degrees
      lat_dd = lat_deg + lat_min/60 + lat_sec/3600,
      lon_dd = -(lon_deg + lon_min/60 + lon_sec/3600)  # Negative for West longitude
    ) %>%
    dplyr::select(STATION = Station, TYPE = Parameter, UNITS = Units, 
                  STAT = Statistic.Type, STRATA = Strata, RCDR = Recorder, 
                  CNTY = County, lat_dd, lon_dd)
  # Combine into single df
  
  merged <- merge(vals, meta, by.x="STATION", by.y="STATION")
  
  # Make spdf
  
  merged.sf <- st_as_sf(merged, 
                    coords = c("lon_dd", "lat_dd"), 
                    crs = 4326)
  
  # Transform to Florida Albers (EPSG:6439)
  
  merged.sf <- st_transform(merged.sf, crs = 6439)
  
  # Save to georeferenced folder
  
  st_write(merged.sf, names$filenames[names$num==i])
}




#### Water Values with Coords ####

rain <- read.csv("data/cleaned/rainfall_wmd.csv")
lvl1 <- read.csv("data/cleaned/waterlvl1_wmd.csv")
lvl2 <- read.csv("data/cleaned/waterlvl2_wmd.csv")
water <- rbind(lvl1,lvl2)
baro <- read.csv("data/raw/barometric.csv")
barosite <- read.csv("data/raw/barosites.csv")
rainsite <- read.csv("data/raw/rainfallsites.csv")
watersites <- read.csv("data/raw/waterlvlsites.csv")

vals <- baro %>% filter(!is.na(VALUE))
vals$Daily.Date <- as.Date(vals$TIMESTAMP, format = "%m/%d/%Y")
vals <- vals %>% dplyr::select(STATION, Daily.Date, VALUE)

meta <- barosite %>%
  mutate(
    # Extract degrees, minutes, seconds for latitude (2-digit degrees)
    lat_deg = floor(Latitude / 10000),
    lat_min = floor((Latitude %% 10000) / 100),
    lat_sec = Latitude %% 100,
    
    # Extract degrees, minutes, seconds for longitude (2-digit degrees)
    lon_deg = floor(Longitude / 10000),
    lon_min = floor((Longitude %% 10000) / 100), 
    lon_sec = Longitude %% 100,
    
    # Format as DMS strings
    lat_dms = sprintf("%02.0f°%02.0f'%04.1f\"", lat_deg, lat_min, lat_sec),
    lon_dms = sprintf("%02.0f°%02.0f'%04.1f\"", lon_deg, lon_min, lon_sec),
    
    # Convert to decimal degrees
    lat_dd = lat_deg + lat_min/60 + lat_sec/3600,
    lon_dd = -(lon_deg + lon_min/60 + lon_sec/3600)  # Negative for West longitude
  ) %>%
  dplyr::select(STATION = Station, TYPE = Parameter, UNITS = Units, 
                STAT = Statistic.Type, STRATA = Strata, RCDR = Recorder, 
                CNTY = County, lat_dd, lon_dd)

# Combine into single df

merged <- merge(vals, meta, by.x="STATION", by.y="STATION")

# Make spdf

merged.sf <- st_as_sf(merged, 
                      coords = c("lon_dd", "lat_dd"), 
                      crs = 4326)

# Transform to Florida Albers (EPSG:6439)

merged.sf <- st_transform(merged.sf, crs = 6439)

# Save to georeferenced folder

st_write(merged.sf, "data/georeferenced/barometric.gpkg", overwrite=T) 



#### Python detections (presence only) ####

py <- read.csv("data/cleaned/python-captures_cleaned.csv")

pypt <- st_as_sf(py, 
         coords = c("x", "y"), 
         crs = 4326)

plot(pypt)

pypt <- st_transform(pypt, crs = 6439)
pypt$Year <- str_sub(pypt$Date, 1, 4)

# Save to georeferenced folder

st_write(pypt, "data/georeferenced/python_pres.gpkg")



