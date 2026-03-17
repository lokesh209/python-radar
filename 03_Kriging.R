########################################
#### McCleery Lab Climate Data Prep ####
#### Savannah Troy 2025 ################
########################################

#### Library ####

library(tidyverse)
library(terra)
library(sf)
library(gstat)
library(geoR)

#flclip <- st_read("data/georeferenced/fl.gpkg")
#flbox <- st_bbox(flclip)
pypt <- st_read("data/georeferenced/python_pres.gpkg")

#### Section 1: Interpolate a single day/single variable ####
## for water level data from SFWMD that doesn't have a forecast available

target.date <- date("2026-01-10") # fill in your target date here

dayj <- # load your spatial points data here for target date water level
dayj.coords <- st_coordinates(dayj)
dayj.vals <- dayj$scaled
dayj.df <- cbind(dayj.coords,dayj.vals)
dayj.gd <- as.geodata(dayj.df,coords.col=1:2,data.col=3)
dayj.gd <- jitterDupCoords(dayj.gd,dayj.coords)

# Get partial sill from empirical variogram

vm <- variog(dayj.gd, max.dist = 0.6 * max(dist(dayj.coords))) # rule of thumb is 2/3rds
max_gamma <- max(vm$v)
psill <- max_gamma*0.90 # assumes small nugget
rangeguess <- vm$u[which.min(abs(vm$v - max_gamma*0.9))] #dist when it reaches psill


# Fit a theoretical model to the empirical variance

vmt <- variofit(vm,ini=c(psill,rangeguess),wei="equal")
modshp <- vmt$cov.model

# Krige

k <- krige.conv(dayj.gd,
                locations = pred.grid,
                krige = krige.control(cov.pars = c(vmt$cov.pars[1],
                                                   vmt$cov.pars[2]),
                                      nugget = vmt$nugget,
                                      micro.scale=0,
                                      cov.model = modshp,
                                      type.krige = "OK"))

# save maps

rast <- rast(data.frame(
  x = pred.grid[,1],      
  y = pred.grid[,2],      
  predict = k$predict 
))

#### Section 2: Defining Extent - skip after first run ####
# Define extent that all maps will be created to match

fl <- st_read("data/Detailed_Florida_State_Boundary.shp")
fl <- st_transform(fl, crs(pypt))

# set ext by merging bbox of pythons, rainfall, and water levels
# bbox <- ext(pypt)
# bbox1 <- ext(rain)
# bbox2 <- ext(water)
# 
# extend <- union(bbox,bbox1)                 
# extend <- union(extend,bbox2)

# use this extent to clip FL shape
# flclip <- st_crop(fl,extend)
# flbox <- st_bbox(flclip)
# st_write(flclip,"data/georeferenced/fl.gpkg")

# just use the whole state and trim later; not a significant difference for 
# runtime

flbox <- st_bbox(fl)

#### Section 3: Interpolate all training dates and all vars ####

rain <- st_read("data/georeferenced/rainfall.gpkg")
water <- st_read("data/georeferenced/waterlvl.gpkg")
baro <- st_read("data/georeferenced/barometric.gpkg")
humid <- st_read("data/georeferenced/humid.gpkg")
temp <- st_read("data/georeferenced/temp.gpkg")
radiation <- st_read("data/georeferenced/radiation.gpkg")

length(unique(baro$Daily.Date)) 

all_dates <- list(
  baro = unique(baro$Daily.Date),
  humid = unique(humid$Daily.Date),
  temp = unique(temp$Daily.Date),
  radiation = unique(radiation$Daily.Date),
  rain = unique(rain$Daily.Date),
  water = unique(water$Daily.Date)
)

# Find dates that are present in ALL datasets
common_dates <- Reduce(intersect, all_dates)

# Filter each dataset to only include common dates; center and scale vars
baro <- baro %>% filter(Daily.Date %in% common_dates) %>%
  mutate(scaled = (scale(VALUE))) # already normal
humid <- humid %>% filter(Daily.Date %in% common_dates) %>%
  mutate(log = log(VALUE),
    scaled = (scale(log))) # log transform
temp <- temp %>% filter(Daily.Date %in% common_dates) %>%
  mutate(scaled = (scale(VALUE))) # already normal
radiation <- radiation %>% filter(Daily.Date %in% common_dates) %>%
  mutate(scaled = (scale(VALUE))) #  normal ish
rain <- rain %>% filter(Daily.Date %in% common_dates) %>%
  mutate(log = log(VALUE+0.0001),
    scaled = (scale(VALUE))) # log transform
water <- water %>% filter(Daily.Date %in% common_dates) %>% 
  filter(VALUE > -40) %>% # omit outlier that is def an error
  mutate(scaled = (scale(VALUE))) # normal

length(unique(pypt$Date))
checktbl <- pypt$Date %in% common_dates # all good

#### Kriging ####

# prep important metadata info

varslist <- c("baro","humid","radiation","rain","temp","water")
folders <- list.files("outputs")
key <- as.data.frame(varslist) %>% arrange(varslist)
key$folders <- paste0("outputs/",folders,"/")
key$center <- NA
key$scale <- NA

for(i in 1:6){
  
  obj <- get(varslist[i])
  key$center[i] <- attr(obj$scaled,"scaled:center")
  key$scale[i] <- attr(obj$scaled,"scaled:scale")

}

key$ndays <- 3103
key$transform <- c("none","log","none","log","none","none")

#write.csv(key,"data/trainingdatakey.csv")
#write.csv(common_dates,"data/trainingdatadates.csv")

# save rain cutoff to omit negatives

zeroval <- -0.3307665

# Create prediction grid

xseq <- seq(flbox["xmin"],flbox["xmax"],length.out=2000) # about 350x350m resolution
yseq <- seq(flbox["ymin"],flbox["ymax"],length.out=2000)
pred.grid <- expand.grid(x = xseq, y = yseq)

# run 

#for(i in 1:length(varslist)){ # by variable
  
  for(j in 1232:length(common_dates)){# by date
    
    tryCatch({
      # Prep geodata object
      
      dayj <- get(varslist[i]) %>% filter(Daily.Date==common_dates[j])
      dayj.coords <- st_coordinates(dayj)
      dayj.vals <- dayj$scaled
      dayj.df <- cbind(dayj.coords,dayj.vals)
      dayj.gd <- as.geodata(dayj.df,coords.col=1:2,data.col=3)
      dayj.gd <- jitterDupCoords(dayj.gd,dayj.coords)
      
      # Get partial sill from empirical variogram
      
      vm <- variog(dayj.gd, max.dist = 0.6 * max(dist(dayj.coords))) # rule of thumb is 2/3rds
      max_gamma <- max(vm$v)
      psill <- max_gamma*0.90 # assumes small nugget
      rangeguess <- vm$u[which.min(abs(vm$v - max_gamma*0.9))] #dist when it reaches psill
      
      
      # Fit a theoretical model to the empirical variance
      
      vmt <- variofit(vm,ini=c(psill,rangeguess),wei="equal")
      modshp <- vmt$cov.model
      
      # Krige
      
      k <- krige.conv(dayj.gd,
                      locations = pred.grid,
                      krige = krige.control(cov.pars = c(vmt$cov.pars[1],
                                                         vmt$cov.pars[2]),
                                            nugget = vmt$nugget,
                                            micro.scale=0,
                                            cov.model = modshp,
                                            type.krige = "OK"))
      
      # save maps
      
      rast <- rast(data.frame(
        x = pred.grid[,1],      
        y = pred.grid[,2],      
        predict = k$predict 
      ))
      
      if(i==4){
        
        rast <- clamp(rast, lower=zeroval)
        
      } else {
        
        print(i)
        
      }
      
      rastvar <- rast(data.frame(
        x = pred.grid[,1],
        y = pred.grid[,2],
        variance = k$krige.var
      ))
      
      rast <- c(rast, rastvar)
      names(rast) <- c("predictions", "variance")
      crs(rast) <- crs(pypt)
      rastmask <- mask(rast, fl)
      
      filename <- paste0(key$folders[i],key$varslist[i],common_dates[j],".tif")
      writeRaster(rastmask,filename,overwrite=T)
      rm(dayj,dayj.coords,dayj.df,dayj.gd,vm,k,rast,rastvar,rastmask)
      gc()
      print(j)
      
    }, error = function(e) {
      cat("Error at j =", j, ":", conditionMessage(e), "\n")
    })
    
  }
#}


#### Check for any missing maps and fix ####

key <- read.csv("data/trainingdatakey.csv")

#humidity, rainfall, temp, missing 1 to 4 maps each

filekey <- as.data.frame(common_dates)
filekey$filenames <- paste0("temp",common_dates,".tif")
existfiles <- list.files("outputs/temp")
misslist <- filekey$filenames[!(filekey$filenames %in% existfiles)]
missdate <- filekey %>% filter(filenames %in% misslist)

for(j in 1:nrow(missdate)){# by date
  
    # Prep geodata object
    
    dayj <- get(varslist[i]) %>% filter(Daily.Date==missdate$common_dates[j])
    dayj.coords <- st_coordinates(dayj)
    dayj.vals <- dayj$scaled
    dayj.df <- cbind(dayj.coords,dayj.vals)
    dayj.gd <- as.geodata(dayj.df,coords.col=1:2,data.col=3)
    dayj.gd <- jitterDupCoords(dayj.gd,dayj.coords)
    
    # Get partial sill from empirical variogram
    
    vm <- variog(dayj.gd, max.dist = 0.6 * max(dist(dayj.coords))) # rule of thumb is 2/3rds
    max_gamma <- max(vm$v)
    psill <- max_gamma*0.90 # assumes small nugget
    rangeguess <- vm$u[which.min(abs(vm$v - max_gamma*0.9))] #dist when it reaches psill
    
    # Create prediction grid
    
    xseq <- seq(flbox["xmin"],flbox["xmax"],length.out=500) # 500 will be ~500 x 700m res cells
    yseq <- seq(flbox["ymin"],flbox["ymax"],length.out=500)
    pred.grid <- expand.grid(x = xseq, y = yseq)
    
    # Fit a theoretical model to the empirical variance
    
    vmt <- variofit(vm,ini=c(psill,rangeguess),wei="equal")
    modshp <- vmt$cov.model
    
    # Krige
    
    k <- krige.conv(dayj.gd,
                    locations = pred.grid,
                    krige = krige.control(cov.pars = c(vmt$cov.pars[1],
                                                       vmt$cov.pars[2]),
                                          nugget = 0,
                                          micro.scale=0,
                                          cov.model = modshp,
                                          type.krige = "OK"))
    
    # save maps
    
    rast <- rast(data.frame(
      x = pred.grid[,1],      
      y = pred.grid[,2],      
      predict = k$predict 
    ))
    
    if(i==4){
      
      rast <- clamp(rast, lower=zeroval)
      
    } else {
      
      print(i)
      
    }
    
    rastvar <- rast(data.frame(
      x = pred.grid[,1],
      y = pred.grid[,2],
      variance = k$krige.var
    ))
    
    rast <- c(rast, rastvar)
    names(rast) <- c("predictions", "variance")
    crs(rast) <- crs(flclip)
    rastmask <- mask(rast, flclip)
    
    filename <- paste0(key$folders[i],key$varslist[i],missdate$common_dates[j],".tif")
    writeRaster(rastmask,filename,overwrite=TRUE)
    print(j)
    
}


#### OLD: kriging test run ####
# Kriging test run on rainfall; pick just one day

rain.std <- rain %>% mutate(scaled = as.numeric(scale(VALUE))) 

rain.samp <- rain.std[rain.std$Daily.Date=="2017-01-01",]
rain.samp <- rain[rain$Daily.Date=="2024-08-10",]

# Create geodata object of rainfall points

rain.coords <- st_coordinates(rain.samp)
vals <- rain.samp$scaled
raindf <- cbind(rain.coords,vals)
rain.gd <- as.geodata(raindf, coords.col=1:2, data.col=3)
rain.gd <- jitterDupCoords(rain.gd,rain.coords)

# Create prediction grid

xseq <- seq(flbox["xmin"],flbox["xmax"],length.out=500) # 500 will be ~500m res cells??
yseq <- seq(flbox["ymin"],flbox["ymax"],length.out=500)
pred.grid <- expand.grid(x = xseq, y = yseq)
# pred.grid.sf <- st_as_sf(pred.grid, coords=c("x","y"), crs = st_crs(flclip))
# in.fl <- st_intersects(pred.grid.sf,flclip,sparse=F)
# pred.grid <- pred.grid[as.vector(in.fl),] # not in the ocean
# pred.grid <- as.matrix(pred.grid)

# Make variogram model

vm <- variog(rain.gd, max.dist = 0.6 * max(dist(rain.coords))) # rule of thumb is 2/3rds
vma <- variog4(rain.gd, max.dist = 0.6 * max(dist(rain.coords)))

max(vm$v) - min(vm$v) # partial sill = 0.017; round to 0.02
plot(vm)  # range is approx 50000 m

max_gamma <- max(vm$v)
psill <- max_gamma*0.90 # assumes small nugget
rangeguess <- vm$u[which.min(abs(vm$v - max_gamma*0.9))] #dist when it reaches psill
vt <- variofit(vm,ini=c(psill,rangeguess),wei="equal")

# Use maximum likelihood estimation for different types of variogram models to select best

vm1e <- likfit(rain.gd, cov.model = "exp", ini = c(6,200000))
vm1s <- likfit(rain.gd, cov.model = "sph", ini = c(6,200000))
vm1m <- likfit(rain.gd, cov.model = "matern", ini = c(6,200000))

AIC(vm1e, vm1s, vm1m) # spherical was best here

# Krige

result <- krige.conv(rain.gd,
                     locations = pred.grid,
                     krige = krige.control(cov.pars = c(vm1s$cov.pars[1],
                                                        vm1s$cov.pars[2]),
                                           nugget = vm1s$nugget,
                                           cov.model = "exp",
                                           type.krige = "OK"))

rainrast <- rast(data.frame(
  x = pred.grid[,1],      
  y = pred.grid[,2],      
  predict = result$predict 
))

rainrastvar <- rast(data.frame(
  x = pred.grid[,1],
  y = pred.grid[,2],
  variance = result$krige.var
))

rainrast <- c(rainrast, rainrastvar)
names(rainrast) <- c("predictions", "variance")
crs(rainrast) <- crs(flclip)
rainrast.mask <- mask(rainrast, flclip)
