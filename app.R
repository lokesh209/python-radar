library(shiny)
library(bslib)
library(fs)
library(leaflet)
library(leaflet.extras)
library(htmltools)
library(sf)
library(terra)
library(lubridate)
library(ggplot2)
library(httr)
# This prevents UTC server drift from rolling the date to "tomorrow" at 7 PM Eastern.
fl_date <- function() {
  as.Date(format(Sys.time(), tz = "America/New_York"))
}

ui <- page_sidebar(
  fillable = TRUE,
  title = "Python Radar: GPS Navigation",
  theme = bs_theme(bootswatch = "cerulean"),
  tags$head(
    tags$meta(name = "viewport", content = "width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no, viewport-fit=cover"),
    tags$script(HTML("
      Shiny.addCustomMessageHandler('save_map', function(message) {
        try {
          localStorage.setItem('user_map_ptr', message);
          console.log('Session pointer saved to LocalStorage');
        } catch(err) { console.error(err); }
      });
      Shiny.addCustomMessageHandler('clear_map', function(message) {
        try {
          localStorage.removeItem('user_map_ptr');
          console.log('Expired map cleared from LocalStorage');
        } catch(err) {}
      });
      $(document).on('shiny:sessioninitialized', function(event) {
        try {
          var value = localStorage.getItem('user_map_ptr');
          if (value !== null) {
            setTimeout(function() {
              Shiny.setInputValue('user_map_base64', value, {priority: 'event'});
            }, 500);
          }
        } catch(err) { console.error('localStorage error:', err); }
      });
    "))
  ),
  sidebar = sidebar(
    # New Archive Selection
    selectInput("archive_date", "📁 Load Archived Map:", choices = NULL),
    hr(),
    actionButton("test_auto_fetch", "⚡ Predict Now (Live Data)",
      class = "btn-warning",
      style = "width: 100%; margin-top: 5px;",
      title = "Opens DBHydro, downloads today's water data, runs the forecast pipeline"
    ),
    hr(),
    accordion(
      open = FALSE,
      accordion_panel(
        "🛠️ Advanced: Manual Hindcast",
        dateInput("target_date", "Target Date:", value = fl_date()),
        fileInput("water_file", "1. Upload Water Levels (CSV)",
          accept = ".csv"
        ),
        textInput("water_url", "OR Paste DBHydro Direct CSV Link:",
          value = "",
          placeholder = "https://... (Must be direct CSV download)"
        ),
        fileInput("fire_file", "2. Upload Fire Data (Optional)",
          multiple = TRUE,
          accept = c(".shp", ".dbf", ".shx", ".prj"),
          buttonLabel = "Browse...",
          placeholder = "Select .shp, .shx, .dbf, .prj"
        ),
        helpText("Note: Fire data will be downloaded automatically if not provided."),
        actionButton("run_pipeline", "📅 Run Hindcast",
          class = "btn-primary",
          style = "width: 100%; margin-top: 10px;"
        )
      )
    ),
    hr(),
    actionButton("clear_route", "🗑️ Clear Route",
      class = "btn-danger btn-sm",
      style = "width: 100%; margin-top: 5px;"
    )
  ),
  navset_card_tab(
    full_screen = TRUE,
    nav_panel(
      "📍 Interactive & Navigation",
      # Floating status panel — bottom-left of map
      div(
        style = "position:relative; width:100%; min-height:80vh;",
        leafletOutput("map_leaf", height = "80vh", width = "100%"),
        uiOutput("forecast_status_panel")
      ),
      # JS: always keep the forecast raster ON TOP when base layer switches
      tags$script(HTML("
        $(document).on('shiny:sessioninitialized', function() {
          setTimeout(function() {
            var map = HTMLWidgets.find('#map_leaf').getMap();
            map.on('baselayerchange', function() {
              // Wait a tick for the new tiles to load, then re-raise raster
              setTimeout(function() {
                $('.leaflet-image-layer').css({'z-index': '500', 'position': 'relative'});
                $('.leaflet-overlay-pane').css('z-index', '500');
              }, 300);
            });
          }, 1000);
        });
      ")),
      tags$style(HTML("
        #forecast_status_panel {
          position: absolute;
          bottom: 30px;
          left: 10px;
          z-index: 1000;
          background: rgba(0,0,0,0.72);
          color: #fff;
          padding: 7px 12px;
          border-radius: 8px;
          font-size: 12px;
          line-height: 1.6;
          pointer-events: auto; /* Allow clicks on buttons inside */
          max-width: 260px;
        }
        .status-spinner {
          display: inline-block;
          animation: spin 1s linear infinite;
        }
        @keyframes spin { 100% { transform: rotate(360deg); } }

        /* Mobile Specific Overrides */
        @media (max-width: 768px) {
          #forecast_status_panel {
            bottom: 15px;
            left: 5px;
            font-size: 10px;
            padding: 5px 8px;
            max-width: 200px;
          }
          /* Ensure the Leaflet layer control is also not blocked */
          .leaflet-control-layers {
             margin-bottom: 20px !important;
          }
        }
      "))
    ),
    nav_panel(
      "🗺️ Static Map Only",
      div(
        style = "width:100%; height:100%; min-height:80vh; display:flex; flex-direction:column; justify-content:center; align-items:center; background:#f8f9fa; overflow:auto;",
        downloadButton("download_static", "Download Map", class = "btn-secondary", style = "margin: 10px;"),
        imageOutput("static_map_png", height = "auto")
      )
    ),
    nav_panel(
      "📍 Historical Validation Map",
      div(
        style = "width:100%; text-align:center; padding-top:20px;",
        h4("Past Pythons in Today's Hotspots"),
        p("Bright red dots indicate where historically caught pythons overlap with today's >30% probability zones."),
        downloadButton("download_val", "Download Map", class = "btn-secondary", style = "margin-bottom: 20px;"),
        imageOutput("validation_map_png", height = "auto")
      )
    )
  )
)

server <- function(input, output, session) {
  # --- Browser LocalStorage Sync ---
  # Listen for the browser sending stored map session pointers back when the user refreshes
  observeEvent(input$user_map_base64,
    {
      req(input$user_map_base64)
      tryCatch(
        {
          # Format is "YYYY-MM-DD|UNIX_TIMESTAMP"
          parts <- strsplit(input$user_map_base64, "|", fixed = TRUE)[[1]]
          if (length(parts) == 2) {
            stored_date <- as.Date(parts[1])
            if (stored_date < fl_date()) {
              session$sendCustomMessage("clear_map", TRUE)
              showNotification("🧹 Cleared yesterday's forecast from your browser cache.", type = "message", duration = 5)
              return()
            }

            # Map the exact files we expect from the pointer
            expected_tif <- file.path("outputs/daily_forecasts", paste0("Forecast_", stored_date, ".tif"))
            if (!file.exists(expected_tif)) {
              expected_tif <- file.path("outputs/archive", paste0("Forecast_", stored_date, ".tif"))
            }

            if (file.exists(expected_tif)) {
              restored_time <- as.POSIXct(as.numeric(parts[2]), origin = "1970-01-01", tz = "America/New_York")

              result_tif(expected_tif)
              result_time(restored_time)
              local_cache_tif(expected_tif)
              local_cache_time(restored_time)

              tifs <- list.files("outputs/archive", pattern = "\\.tif$", full.names = FALSE)
              dates <- sort(gsub("Forecast_|\\.tif", "", tifs), decreasing = TRUE)
              updateSelectInput(session, "archive_date",
                choices = c("Local Browser Cache" = "local", setNames(dates, dates)),
                selected = "local"
              )

              showNotification("✅ Restored your previous forecast from browser storage.",
                type = "message", duration = 6
              )
            } else {
              # If the ephemeral container slept and deleted the manual run, just regenerate it!
              showNotification("🔄 Server re-allocating your session... Re-fetching today's prediction automatically.", type = "message", duration = 8)
              run_auto_fetch(stored_date, is_cron = FALSE)
            }
          }
        },
        error = function(e) {
          warning("Failed to parse map pointer: ", e$message)
        }
      )
    },
    ignoreInit = FALSE
  )

  # Auto-load the most recent TIF from disk so forecast shows immediately
  # Primary: look in archive (permanent cron maps)
  existing_tifs <- list.files("outputs/archive", pattern = "\\.tif$", full.names = TRUE)
  # Fallback: if archive is empty, use daily_forecasts
  if (length(existing_tifs) == 0) {
    existing_tifs <- list.files("outputs/daily_forecasts", pattern = "\\.tif$", full.names = TRUE)
  }
  latest_tif <- if (length(existing_tifs) > 0) existing_tifs[which.max(file.mtime(existing_tifs))] else NULL
  result_tif <- reactiveVal(latest_tif)
  result_time <- reactiveVal(if (!is.null(latest_tif)) file.mtime(latest_tif) else NULL)

  # Track private local cache to securely snap back when standard UI dropdown is clicked
  local_cache_tif <- reactiveVal(NULL)
  local_cache_time <- reactiveVal(NULL)

  # Populate Archive Dropdown on Load (Only fully processed cron maps map)
  observe({
    tifs <- list.files("outputs/archive", pattern = "\\.tif$", full.names = FALSE)
    if (length(tifs) > 0) {
      # Extract dates from "Forecast_YYYY-MM-DD.tif"
      dates <- gsub("Forecast_|.tif", "", tifs)
      # Sort descending (newest first)
      dates <- sort(dates, decreasing = TRUE)
      isolate({
        if (is.null(input$archive_date) || input$archive_date != "local") {
          updateSelectInput(session, "archive_date", choices = dates, selected = dates[1])
        }
      })
    }
  })

  # When Archive Dropdown changes, update the map instantly
  observeEvent(input$archive_date,
    {
      req(input$archive_date)
      if (input$archive_date == "local") {
        if (!is.null(local_cache_tif()) && file.exists(local_cache_tif())) {
          result_tif(local_cache_tif())
          result_time(local_cache_time())
        }
        return()
      }

      expected_tif <- paste0("outputs/archive/Forecast_", input$archive_date, ".tif")
      if (file.exists(expected_tif)) {
        result_tif(expected_tif)
        result_time(file.mtime(expected_tif))
      }
    },
    ignoreInit = TRUE
  )

  # Status panel reactives
  forecast_busy <- reactiveVal(FALSE)

  # Render the floating status panel
  output$forecast_status_panel <- renderUI({
    if (forecast_busy()) {
      div(
        id = "forecast_status_panel",
        span(class = "status-spinner", "⌛"), " Generating new forecast..."
      )
    } else if (!is.null(result_tif())) {
      tif_time <- format(if (!is.null(result_time())) result_time() else Sys.time(), "%b %d, %Y at %I:%M %p", tz = "America/New_York")
      tif_name <- gsub("Forecast_|.tif", "", basename(result_tif()))
      div(
        id = "forecast_status_panel",
        HTML(paste0(
          "✅ <b>Forecast ready</b><br>",
          "📊 For date: <b>", tif_name, "</b><br>",
          "⏰ Generated: ", tif_time, "<br>"
        )),
        div(
          style = "margin-top: 8px;",
          downloadButton("download_static_main", "Download Map", class = "btn-success btn-sm", onclick = "event.stopPropagation();")
        )
      )
    } else {
      div(id = "forecast_status_panel", "⚠️ No forecast loaded")
    }
  })

  # Render static PNG if available
  output$static_map_png <- renderImage(
    {
      req(result_tif())
      png_path <- sub("\\.tif$", ".png", result_tif())
      if (file.exists(png_path)) {
        list(src = normalizePath(png_path), width = "95%", alt = "Static Forecast Map")
      } else {
        # Return a blank/placeholder if no PNG yet
        list(src = "", alt = "No static map available")
      }
    },
    deleteFile = FALSE
  )

  # Render validation PNG if available
  output$validation_map_png <- renderImage(
    {
      req(result_tif())
      png_path <- sub("\\.tif$", "_historical_overlay.png", result_tif())
      if (file.exists(png_path)) {
        list(src = normalizePath(png_path), width = "95%", alt = "Historical Validation Map")
      } else {
        # Return a blank/placeholder if no PNG yet
        list(src = "", alt = "No validation map available")
      }
    },
    deleteFile = FALSE
  )

  # Download Handlers
  output$download_static_main <- downloadHandler(
    filename = function() {
      req(result_tif())
      basename(sub("\\.tif$", ".png", result_tif()))
    },
    content = function(file) {
      req(result_tif())
      png_path <- sub("\\.tif$", ".png", result_tif())
      file.copy(png_path, file)
    }
  )

  output$download_static <- downloadHandler(
    filename = function() {
      req(result_tif())
      basename(sub("\\.tif$", ".png", result_tif()))
    },
    content = function(file) {
      req(result_tif())
      png_path <- sub("\\.tif$", ".png", result_tif())
      file.copy(png_path, file)
    }
  )

  output$download_val <- downloadHandler(
    filename = function() {
      req(result_tif())
      basename(sub("\\.tif$", "_historical_overlay.png", result_tif()))
    },
    content = function(file) {
      req(result_tif())
      png_path <- sub("\\.tif$", "_historical_overlay.png", result_tif())
      file.copy(png_path, file)
    }
  )

  # Used to prevent the 6PM auto-run from firing immediately on app startup
  app_start_time <- Sys.time()
  attr(app_start_time, "tzone") <- "America/New_York"

  # Initialize empty map with Layer Control
  output$map_leaf <- renderLeaflet({
    leaflet() %>%
      addMapPane("forecastPane", zIndex = 450) %>% # always above satellite tiles (z~400)
      addProviderTiles(providers$CartoDB.Positron, group = "Street Map") %>%
      addProviderTiles(providers$Esri.WorldImagery, group = "Satellite") %>%
      addProviderTiles(providers$CartoDB.PositronNoLabels, group = "Plain Canvas") %>%
      setView(lng = -80.8, lat = 25.8, zoom = 9) %>%
      addLayersControl(
        baseGroups = c("Street Map", "Satellite", "Plain Canvas"),
        overlayGroups = c("Forecast", "Distance", "Navigation"),
        options = layersControlOptions(collapsed = FALSE)
      ) %>%
      addControlGPS(
        options = gpsOptions(
          position = "topleft", activate = TRUE,
          autoCenter = TRUE, maxZoom = 15,
          setView = TRUE
        )
      )
  })

  observeEvent(input$run_pipeline, {
    # Check for Water Source (File OR URL)
    if (is.null(input$water_file) && (is.null(input$water_url) || input$water_url == "")) {
      showNotification("Error: Please upload Water CSV or provide a DBHydro Link.", type = "error")
      return()
    }
    forecast_busy(TRUE) # show spinner on map immediately
    req(input$target_date)
    withProgress(message = "Running Pipeline...", value = 0, {
      # 1. Setup Temp Directory
      incProgress(0.1, detail = "Preparing files...")
      temp_dir <- file.path(tempdir(), paste0("run_", as.numeric(Sys.time())))
      dir.create(temp_dir)

      cmd <- paste(
        "Rscript 04_Daily_Forecast_Pipeline.R",
        paste0("--date=\"", input$target_date, "\"")
      )

      # 2. Handle Water Input
      if (!is.null(input$water_file)) {
        water_path <- file.path(temp_dir, "water.csv")
        file.copy(input$water_file$datapath, water_path)
        cmd <- paste0(cmd, " --water=\"", water_path, "\"")
      } else {
        incProgress(0.15, detail = "Using DBHydro Link...")
        cmd <- paste0(cmd, " --water_url=\"", input$water_url, "\"")
      }

      # Route the predictions into the temporary workspace so it doesn't pollute the Archive
      cmd <- paste0(cmd, " --outdir=\"", temp_dir, "\"")

      # 3. Handle Fire Shapefiles
      fire_shp_path <- NULL

      if (!is.null(input$fire_file)) {
        incProgress(0.15, detail = "Processing Fire Files...")
        fire_files <- input$fire_file
        for (i in 1:nrow(fire_files)) {
          original_name <- fire_files$name[i]
          new_path <- file.path(temp_dir, original_name)
          file.copy(fire_files$datapath[i], new_path)
          if (grepl("\\.shp$", original_name, ignore.case = TRUE)) {
            fire_shp_path <- new_path
          }
        }
      }

      # 4. Run Pipeline Script
      incProgress(0.3, detail = "Crunching numbers...")

      # Only add fire argument if user provided it
      if (!is.null(fire_shp_path)) {
        cmd <- paste0(cmd, " --fire=\"", fire_shp_path, "\"")
      } else {
        incProgress(0.35, detail = "Downloading NASA Data...")
      }

      res_code <- system(cmd, intern = FALSE)
      if (res_code != 0) {
        forecast_busy(FALSE)
        showNotification("\u274c Forecast calculation failed! Invalid input data or API failure. Showing latest valid map.", type = "error", duration = 12)
        return()
      }

      # Generate Static Map & Validation PNG
      incProgress(0.85, detail = "Generating Static PNG Map...")
      system(paste0("Rscript 05_Visualize_Forecast.R -d \"", input$target_date, "\" -o \"", temp_dir, "\""), intern = FALSE)

      incProgress(0.88, detail = "Generating Validation Map...")
      system(paste0("Rscript 06_Visualize_Catch_Overlay.R -d \"", input$target_date, "\" -o \"", temp_dir, "\""), intern = FALSE)

      # 5. Check Result
      incProgress(0.9, detail = "Rendering Map...")
      expected_tif <- file.path(temp_dir, paste0("Forecast_", input$target_date, ".tif"))

      if (file.exists(expected_tif)) {
        result_tif(expected_tif)
        result_time(Sys.time())
        forecast_busy(FALSE)
        showNotification("✅ Forecast Updated!", type = "message")
      } else {
        forecast_busy(FALSE)
        showNotification("Error: Pipeline failed.", type = "error")
      }
    })
  })

  # Helper: render raster onto map (into high-z forecastPane, above satellite tiles)
  render_forecast <- function(tif_path) {
    r <- rast(tif_path)
    r_web <- project(r, "EPSG:3857", method = "near")
    r_web[r_web < 0.30] <- NA

    # Contrast palette focused purely on 30%-70% variance
    pal <- colorNumeric(
      palette = c("#0072B2", "#F0E442", "#D55E00", "#CC0000"),
      domain = c(0.30, 0.70),
      na.color = "transparent"
    )

    leafletProxy("map_leaf") %>%
      clearImages() %>%
      clearControls() %>%
      addRasterImage(
        r_web,
        colors = pal, opacity = 0.70,
        group = "Forecast", project = FALSE,
        options = pathOptions(pane = "forecastPane") # render inside high-z pane
      ) %>%
      addLegend(
        pal = pal, values = c(0.30, 0.70),
        title = "Python Prob.",
        labFormat = labelFormat(suffix = "%", transform = function(x) round(x * 100)),
        layerId = "forecast_legend"
      )

    # 2.5 Draw Boundary Polygon if Present, and Zoom exactly to it
    aoi_path <- "data/Area for forecast/areaOFinterest.shp"
    if (file.exists(aoi_path)) {
      aoi_sf <- tryCatch(st_transform(st_read(aoi_path, quiet = TRUE), 4326), error = function(e) NULL)
      if (!is.null(aoi_sf)) {
        box <- st_bbox(aoi_sf)
        leafletProxy("map_leaf") %>%
          addPolygons(
            data = aoi_sf,
            fill = FALSE,
            color = "#ff0000",
            weight = 3,
            dashArray = "5, 5",
            group = "Forecast",
            options = pathOptions(pane = "forecastPane")
          ) %>%
          fitBounds(box[["xmin"]], box[["ymin"]], box[["xmax"]], box[["ymax"]])
      }
    }
  }

  # Update Map when TIF is ready
  observe({
    req(result_tif())
    render_forecast(result_tif())
  })

  # 6. GPS location → always the start point
  user_location <- reactiveVal(NULL)

  observeEvent(input$map_leaf_gps_located, {
    evt <- input$map_leaf_gps_located
    loc <- c(evt$coordinates$lng, evt$coordinates$lat)
    user_location(loc)
    leafletProxy("map_leaf") %>%
      clearGroup("gps_marker") %>%
      addCircleMarkers(
        lng = loc[1], lat = loc[2], group = "gps_marker",
        radius = 10, color = "#0066ff", fillOpacity = 0.9,
        popup = "<b>📍 Your Location</b>"
      )
    showNotification("✅ GPS location set as start point. Now click any destination.", type = "message")
  })

  # 7. Click-to-click navigation: first click = Point A, second click = Point B → distance + Google Maps
  nav_pointA <- reactiveVal(NULL)

  observeEvent(input$map_leaf_click, {
    # If the user turns off the Navigation layer, abort the click event so they can double-tap to zoom without dropping pins!
    req("Navigation" %in% input$map_leaf_groups)

    click <- c(input$map_leaf_click$lng, input$map_leaf_click$lat)
    gps <- user_location()

    if (!is.null(gps)) {
      # GPS is available → always route FROM gps TO clicked point
      dest <- click
      from <- gps
    } else if (is.null(nav_pointA())) {
      # No GPS, no Point A → set this as Point A
      nav_pointA(click)
      leafletProxy("map_leaf") %>%
        clearGroup("nav_pointA") %>%
        addMarkers(
          lng = click[1], lat = click[2], group = "nav_pointA",
          label = "Point A",
          popup = "<b>📍 Point A</b><br>Click another spot for distance."
        )
      showNotification("Point A set! Now click Point B.", type = "message")
      return()
    } else {
      # Point A already set → this is Point B
      from <- nav_pointA()
      dest <- click
    }

    # Calculate straight-line distance
    pt_from <- st_point(from) %>%
      st_sfc(crs = 4326) %>%
      st_transform(3086)
    pt_dest <- st_point(dest) %>%
      st_sfc(crs = 4326) %>%
      st_transform(3086)
    dist_mi <- as.numeric(st_distance(pt_from, pt_dest)) / 1000 * 0.621371

    # Google Maps turn-by-turn directions link (uses road routing)
    gmaps_url <- sprintf(
      "https://www.google.com/maps/dir/?api=1&origin=%s,%s&destination=%s,%s&travelmode=driving",
      from[2], from[1], dest[2], dest[1]
    )

    popup_html <- paste0(
      "<b>📏 Distance:</b> ", round(dist_mi, 1), " miles (straight line)<br>",
      "<a href='", gmaps_url, "' target='_blank' ",
      "style='color:#0066ff; font-weight:bold;'>",
      "🗺️ Open Google Maps Directions</a>"
    )

    # Show distance + Google Maps link as a sidebar notification
    # (never blocks map clicks, user can immediately start a new route)
    showNotification(
      HTML(paste0(
        "<b>📏 ", round(dist_mi, 1), " miles</b><br>",
        "<a href='", gmaps_url, "' target='_blank' style='color:#fff; text-decoration:underline;'>",
        "🗺️ Open Google Maps Directions</a>"
      )),
      type = "message", duration = 15
    )

    leafletProxy("map_leaf") %>%
      clearGroup("nav_pointA") %>%
      clearGroup("nav_route") %>%
      addMarkers(
        lng = dest[1], lat = dest[2], group = "nav_route",
        popup = popup_html,
        popupOptions = popupOptions(autoClose = FALSE, closeOnClick = FALSE)
      ) %>%
      addPolylines(
        lng = c(from[1], dest[1]),
        lat = c(from[2], dest[2]),
        color = "#0066ff", weight = 3, dashArray = "8, 6",
        group = "nav_route"
      )

    # Reset Point A so user can start a new pair
    nav_pointA(NULL)
  })

  # Clear Route button
  observeEvent(input$clear_route, {
    nav_pointA(NULL)
    leafletProxy("map_leaf") %>%
      clearGroup("nav_route") %>%
      clearGroup("nav_pointA")
    showNotification("Route cleared.", type = "message", duration = 2)
  })

  # --- 8. Manual Execution via "Predict Now" ---

  # -- Direct SFWMD API download (no browser required) -----------------------
  # Real XHR endpoint used by the insightsdata SPA (intercepted from browser)
  SFWMD_API_IDS <- paste(c(
    "AM327", "AM331", "AM335", "AM339", "AM361", "AM363", "AM364",
    "42802", "42805", "43434", "42807", "AS654", "AS655", "AS747", "AS748"
  ), collapse = ",")

  run_auto_fetch <- function(target_date, is_cron = FALSE) {
    force(target_date) # Eagerly evaluate target_date promise before async callback
    sess_shiny <- session
    r_busy <- forecast_busy # capture reactiveVal references now
    r_tif <- result_tif

    later::later(function() {
      # Defensive helpers: if session/reactive already dead, fail silently
      safe_notify <- function(msg, type = "message", dur = 6) {
        tryCatch(
          showNotification(msg, type = type, duration = dur, session = sess_shiny),
          error = function(e) NULL
        )
      }
      safe_busy <- function(val) {
        tryCatch(r_busy(val), error = function(e) NULL)
      }
      safe_tif <- function(path) {
        tryCatch(r_tif(path), error = function(e) NULL)
      }

      safe_busy(TRUE)
      on.exit(safe_busy(FALSE), add = TRUE)

      safe_notify(paste0("\u2b07\ufe0f Downloading water levels for ", target_date, "..."), dur = 10)

      # 1. Get session cookie from the portal
      portal <- tryCatch(
        httr::GET(
          "https://insightsdata.sfwmd.gov/",
          httr::timeout(10),
          httr::add_headers(`User-Agent` = "Mozilla/5.0")
        ),
        error = function(e) NULL
      )
      if (is.null(portal) || httr::status_code(portal) != 200) {
        safe_notify("\u274c Cannot reach SFWMD portal. Check your internet connection.", type = "error", dur = 12)
        return(NULL)
      }

      # 2. Call the real data export API (returns a ZIP)
      api_resp <- tryCatch(
        httr::GET(
          "https://insightsdata.api.sfwmd.gov/v1/insights-data/cont/data",
          query = list(
            timeseriesIds = SFWMD_API_IDS,
            reportType    = "timeseries",
            format        = "csv",
            start_date    = paste0(target_date, " 00:00:00"),
            end_date      = paste0(target_date, " 23:59:59"),
            datum         = "NAVD88",
            module        = "continuous"
          ),
          httr::timeout(90),
          httr::add_headers(
            Referer        = "https://insightsdata.sfwmd.gov/",
            Origin         = "https://insightsdata.sfwmd.gov",
            `User-Agent`   = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
          )
        ),
        error = function(e) NULL
      )

      if (is.null(api_resp) || httr::status_code(api_resp) != 200) {
        code <- if (!is.null(api_resp)) httr::status_code(api_resp) else "no response"
        safe_notify(paste0("\u274c SFWMD API error (", code, "). The portal may be temporarily down."),
          type = "error", dur = 12
        )
        return(NULL)
      }

      raw_bytes <- httr::content(api_resp, as = "raw")
      if (length(raw_bytes) < 100) {
        # Today's data not published yet — retry with yesterday
        yesterday <- as.character(as.Date(target_date) - 1)
        safe_notify(paste0("\u26a0\ufe0f Today's water data not yet published. Trying yesterday (", yesterday, ")..."),
          type = "warning", dur = 8
        )
        api_resp2 <- tryCatch(
          httr::GET(
            "https://insightsdata.api.sfwmd.gov/v1/insights-data/cont/data",
            query = list(
              timeseriesIds = SFWMD_API_IDS,
              reportType    = "timeseries",
              format        = "csv",
              start_date    = paste0(yesterday, " 00:00:00"),
              end_date      = paste0(yesterday, " 23:59:59"),
              datum         = "NAVD88",
              module        = "continuous"
            ),
            httr::timeout(90),
            httr::add_headers(
              Referer      = "https://insightsdata.sfwmd.gov/",
              Origin       = "https://insightsdata.sfwmd.gov",
              `User-Agent` = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
            )
          ),
          error = function(e) NULL
        )
        if (!is.null(api_resp2) && httr::status_code(api_resp2) == 200) {
          raw_bytes2 <- httr::content(api_resp2, as = "raw")
          if (length(raw_bytes2) >= 100) {
            raw_bytes <- raw_bytes2
            safe_notify(paste0("\u2705 Using yesterday's water data (", yesterday, ") for today's forecast."),
              type = "message", dur = 8
            )
          } else {
            safe_notify("\u274c SFWMD data not available for today or yesterday. Try uploading a CSV manually.", type = "error", dur = 12)
            return(NULL)
          }
        } else {
          safe_notify("\u274c SFWMD data unavailable. Try uploading a water level CSV manually.", type = "error", dur = 12)
          return(NULL)
        }
      }

      # Setup Temp Workspace
      temp_dir <- file.path(tempdir(), paste0("run_", as.numeric(Sys.time())))
      dir.create(temp_dir, showWarnings = FALSE)

      zip_path <- file.path(temp_dir, paste0("sfwmd_raw_", target_date, ".zip"))
      extract_dir <- file.path(temp_dir, paste0("extracted_", target_date))
      dir.create(extract_dir, showWarnings = FALSE)

      writeBin(raw_bytes, zip_path)

      unzip_ok <- tryCatch(
        {
          unzip(zip_path, exdir = extract_dir, overwrite = TRUE)
          TRUE
        },
        error = function(e) {
          safe_notify(paste("ZIP error:", e$message), type = "error")
          FALSE
        }
      )
      if (!unzip_ok) {
        return(NULL)
      }

      inner_csvs <- list.files(extract_dir, pattern = "\\.csv$", full.names = TRUE, recursive = TRUE)
      if (length(inner_csvs) == 0) {
        safe_notify("\u274c No CSV found inside downloaded ZIP.", type = "error")
        return(NULL)
      }

      ingest_path <- file.path(temp_dir, paste0("water_levels_", target_date, ".csv"))
      file.copy(inner_csvs[which.max(file.info(inner_csvs)$size)], ingest_path, overwrite = TRUE)
      safe_notify("\u2705 Water data ready! Running forecast pipeline...", dur = 10)

      # 4. Run the pipeline logic
      # Direct output to permanent or temporary folder
      out_dir <- temp_dir
      current_hour <- as.numeric(format(Sys.time(), "%H", tz = "America/New_York"))
      today_str <- as.character(fl_date())
      is_today <- as.character(target_date) == today_str
      archive_missing <- !file.exists(file.path("outputs/archive", paste0("Forecast_", today_str, ".tif")))

      # If it's a cron job, OR it's a manual run after 6 PM and the archive is missing... make it permanent!
      promoted_to_archive <- FALSE
      if (is_cron || (!is_cron && is_today && current_hour >= 18 && archive_missing)) {
        out_dir <- "outputs/archive"
        promoted_to_archive <- TRUE
      }

      dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

      cat("Executing 04_Daily_Forecast_Pipeline in a posix_spawn() isolated process...\n")
      # Use processx to invoke Rscript bypassing the traditional bash fork() which copies memory!
      if (!require("processx")) install.packages("processx")

      res_code <- tryCatch(
        {
          p <- processx::run(
            command = "Rscript",
            args = c(
              "04_Daily_Forecast_Pipeline.R",
              "--date", as.character(target_date),
              "--water", as.character(ingest_path),
              "--outdir", as.character(out_dir)
            ),
            error_on_status = FALSE,
            echo = TRUE
          )
          p$status
        },
        error = function(e) {
          warning("PIPELINE FATAL ERROR (processx): ", e$message)
          1
        }
      )


      if (res_code != 0) {
        safe_notify("\u274c Pipeline Initialization Memory Crash! Reverting to archived map.", type = "error", dur = 15)
        return(NULL)
      }

      safe_notify("Map predicted! Generating Static Map...", dur = 5)
      cat("Executing Visualizers in isolated processes...\n")
      # B) Visualize Raw Forecast (POSIX_SPAWN to prevent Fork constraint)
      tryCatch(
        {
          processx::run("Rscript", args = c("05_Visualize_Forecast.R", "-d", as.character(target_date), "-o", as.character(out_dir)), error_on_status = FALSE)
          processx::run("Rscript", args = c("06_Visualize_Catch_Overlay.R", "-d", as.character(target_date), "-o", as.character(out_dir)), error_on_status = FALSE)
        },
        error = function(e) {
          warning("Visualization subprocess error: ", e$message)
        }
      )
      expected_tif <- file.path(out_dir, paste0("Forecast_", target_date, ".tif"))

      if (file.exists(expected_tif)) {
        if (promoted_to_archive) {
          # Cron or Promoted Run: refresh the archive dropdown with the new date
          tifs <- list.files("outputs/archive", pattern = "\\.tif$", full.names = FALSE)
          dates <- sort(gsub("Forecast_|\\.tif", "", tifs), decreasing = TRUE)
          updateSelectInput(session, "archive_date", choices = dates, selected = as.character(target_date))
        } else {
          # Private Run: Make sure the UI overtly tells the user they are viewing a private cache!
          tifs <- list.files("outputs/archive", pattern = "\\.tif$", full.names = FALSE)
          dates <- sort(gsub("Forecast_|\\.tif", "", tifs), decreasing = TRUE)
          updateSelectInput(session, "archive_date",
            choices = c("Local Browser Cache" = "local", dates),
            selected = "local"
          )
        }
        # Point the reactive map at the new TIF (works for both cron and manual)
        result_tif(expected_tif)
        current_time <- Sys.time()
        result_time(current_time)
        if (!is_cron) {
          local_cache_tif(expected_tif)
          local_cache_time(current_time)
        }
        safe_notify("\u2705 Forecast complete! Map updated.", dur = 12)

        # Save exact map pointer to user's personal browser LocalStorage!
        if (!is_cron) {
          tryCatch(
            {
              # Store just the date and exact generation time, server handles the TIF reading directly
              store_string <- paste0(fl_date(), "|", as.numeric(current_time))
              session$sendCustomMessage("save_map", store_string)
              safe_notify(paste0("💾 Forecast session saved to your browser!"), dur = 10)
            },
            error = function(e) {
              warning("Failed to cache map to LocalStorage: ", e$message)
            }
          )
        }
      } else {
        safe_notify("Pipeline ran but no TIF was produced. Check logs.", type = "error")
      }
    }, delay = 0)
  }

  # Test button: run auto-fetch right now (regardless of time)
  observeEvent(input$test_auto_fetch, {
    showNotification("⚡ Running manual forecast for Today (Live Data)...", type = "message", duration = 5)
    run_auto_fetch(fl_date(), is_cron = FALSE)
  })
}

shinyApp(ui, server)
