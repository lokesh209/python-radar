# Base image with R and required system libraries
FROM rocker/r-ver:4.3.2

# Set working directory
WORKDIR /app

# Install system dependencies needed for R spatial packages and Node.js
RUN apt-get update && apt-get install -y \
    curl \
    libgdal-dev \
    libproj-dev \
    libgeos-dev \
    libudunits2-dev \
    libcairo2-dev \
    libxt-dev \
    && curl -fsSL https://deb.nodesource.com/setup_20.x | bash - \
    && apt-get install -y nodejs \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/*

# Install R packages
# We install exactly what your scripts use
RUN R -e "install.packages(c('raster', 'sf', 'geojsonio', 'ggplot2', 'ggspatial', 'terra', 'dplyr', 'lubridate', 'randomForest', 'sdmTMB', 'httr', 'jsonlite', 'gstat', 'optparse', 'pacman', 'sp', 'tidyverse', 'ggnewscale'), repos='http://cran.rstudio.com/')"

# Copy root package.json and install Node dependencies
COPY server/package*.json ./server/
RUN cd server && npm install

# Copy everything else
COPY . .

# Ensure outputs directory exists (Render Persistent Disk will mount here)
RUN mkdir -p /app/outputs/archives /app/outputs/downloads

# Change to server directory
WORKDIR /app/server

# Expose the API port
EXPOSE 3000

# Start the Node.js API
CMD ["node", "index.js"]
