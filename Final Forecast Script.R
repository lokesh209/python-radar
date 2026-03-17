###############################
#### 07_Final Forecast Script #
#### Savannah Troy Dec 2025 ###
###############################

# Packages

library(tidyverse)
library(sdmTMB)
library(sf)
library(terra)
library(pROC)

# Files

# Ensure output directory exists for maps and figures
if (!dir.exists("figures")) dir.create("figures")

# Training data CSV is expected in the project root directory.
# If you move it elsewhere, update this path accordingly.
data <- read.csv("hpg_trainingdata.csv")
mesh <- make_mesh(data,c("X","Y"), cutoff=10)

data$month <- month(data$date)
data$month <- as.factor(data$month)
data$modal.nlcd <- as.factor(data$modal.nlcd)
data$scale.fire2 <- as.vector(scale(data$fire.bright))

# modal nlcd has complete separation when because there are no presences in cat 43 and very few in 52.
data %>%
  group_by(modal.nlcd) %>%
  summarize(
    n = n(),
    n_detect = sum(detect),
    pct_detect = mean(detect) * 100
  ) %>%
  arrange(n)

data <- data %>%
  mutate(modal.nlcd.grp = case_when(
    modal.nlcd %in% c("43", "52") ~ "Other",  # the problem categories; less than 30 training points each and cat 43 has complete separation
    TRUE ~ as.character(modal.nlcd)
  ),
  modal.nlcd.grp = as.factor(modal.nlcd.grp))

formula <- as.formula(detect ~ temp + radiation + modal.nlcd.grp + baro + rain + scale.fire2 + 
                        water + scale.veght + (1 | month) + baro:rain + rain:scale.fire2 + 
                        water:scale.veght)

#### Model Evaluation #### 

# make forecast

 f.sp <- sdmTMB(
   formula = formula,
   data = data,
   mesh = mesh,
   family = binomial(link = "logit"),
   spatial = "on",           # Persistent spatial patterns
   spatiotemporal = "off",   # No daily spatiotemporal fields; toooo crazy
   time = NULL,
   priors = sdmTMBpriors(
     matern_s = pc_matern(
       range_gt = 200,    # Very large range (smooth spatial patterns only)
       sigma_lt = 0.5     # Very limited spatial variance
     ))
 )

ftest <- sdmTMB( ########### This is the one in the manuscript *************************
  formula = formula,
  data = data,
  #mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",           
  spatiotemporal = "off",   # No daily spatiotemporal fields; toooo crazy
  time = NULL)

fn.sp <- sdmTMB(
  formula = detect ~ 1,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "on",           # Persistent spatial patterns
  spatiotemporal = "off",   # No daily spatiotemporal fields; toooo crazy
  time = NULL,
  priors = sdmTMBpriors(
    matern_s = pc_matern(
      range_gt = 200,    # Very large range (smooth spatial patterns only)
      sigma_lt = 0.5     # Very limited spatial variance
    ))
)

ntest <- sdmTMB(
  formula = detect ~ 1,
  data = data,
  #mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",           # Persistent spatial patterns
  spatiotemporal = "off",   # No daily spatiotemporal fields; toooo crazy
  time = NULL)

secondtest <- sdmTMB(
  formula = detect ~ rain + scale.fire + modal.nlcd + baro * radiation + temp * radiation + water * scale.veght,
  data = data,
  #mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",
  spatiotemporal="off")

# Predictions from the non-spatial final model (used in manuscript)
pred <- predict(ftest)
roc <- pROC::roc(data$detect, plogis(pred$est))
pROC::auc(roc)

pred.n <- predict(ntest)
roc.n <- pROC::roc(data$detect,plogis(pred.n$est))
pROC::auc(roc.n)

AIC(ftest,ntest,secondtest) # f is still the best
# what are the relative weights of each predictor? 
# use z-score: coef.est/coef.se

coef_table <- tidy(f.sp, effects = "fixed")

# Calculate z-scores
coef_table$z_score <- abs(coef_table$estimate / coef_table$std.error)
coef_table$p_value <- 2 * (1 - pnorm(coef_table$z_score))

# Sort by z-score
coef_table <- coef_table[order(-coef_table$z_score), ]

# how much var is explained by environment vs effects of space? 
# Use the spatial version of the model (f.sp), which includes omega_s.
pred_spatial <- predict(f.sp)

test_decomp_coarse <- data.frame(
  logit = pred_spatial$est,
  omega_s = pred_spatial$omega_s
) %>%
  mutate(
    logit_fixed = logit - omega_s,
    prob_fixed = plogis(logit_fixed),
    prob_spatial = plogis(omega_s)
  )

summary(test_decomp_coarse[, c("prob_fixed", "prob_spatial")])

var_fixed <- var(test_decomp_coarse$logit_fixed)
var_spatial <- var(test_decomp_coarse$omega_s)
var_total <- var(test_decomp_coarse$logit)

pct_fixed <- var_fixed / var_total * 100
pct_spatial <- var_spatial / var_total * 100

cat("Variance explained by environmental predictors:", round(pct_fixed, 1), "%\n")
cat("Variance explained by spatial effects:", round(pct_spatial, 1), "%\n")

# Create summary data
decomp_summary <- data.frame(
  metric = rep(c("Mean Probability\n(non-additive)", 
                 "Variance Explained\n(log-odds)"), each = 2),
  component = rep(c("Environmental", "Spatial"), 2),
  value = c(0.35, 0.57,  # Mean probabilities
            4.2, 86)      # Variance %
)


### Cross-validation stats

data$clust <- as.numeric(as.factor(data$year))

# null model
fn.cv_spatial <- sdmTMB_cv(
  formula = detect ~ 1,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "on",
  spatiotemporal = "off",
  # Ensure folds are spatially separated
  fold_ids = data$clust,
  priors = sdmTMBpriors(
    matern_s = pc_matern(
      range_gt = 200,    # Very large range (smooth spatial patterns only)
      sigma_lt = 0.5     # Very limited spatial variance
    ))
)                                        
                                  # sum log likelihood = -7426.843
# final model
fcv_spatial <- sdmTMB_cv(
  formula = formula,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "on",
  spatiotemporal = "off",
  # Ensure folds are spatially separated
  fold_ids = data$clust,
  priors = sdmTMBpriors(
    matern_s = pc_matern(
      range_gt = 200,    # Very large range (smooth spatial patterns only)
      sigma_lt = 0.5     # Very limited spatial variance
    ))
  
)                                    # sum log likelihood = -6844.334                                     

# second best model to get stats for manuscript
secondbest_spatial <- sdmTMB_cv(
  formula = detect ~ rain + scale.fire + modal.nlcd + baro * radiation + temp * radiation + water * scale.veght,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "on",
  fold_ids = data$clust,
  priors = sdmTMBpriors(
    matern_s = pc_matern(
      range_gt = 200,    # Very large range (smooth spatial patterns only)
      sigma_lt = 0.5     # Very limited spatial variance
    ))
)
                                     # sum log likelihood = -6855.294

ftest.cv <- sdmTMB_cv(
  formula = formula,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",
  spatiotemporal = "off",
  fold_ids = data$clust)       

ntest.cv <- sdmTMB_cv(
  formula = detect ~ 1,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",
  spatiotemporal = "off",
  fold_ids = data$clust)     

secondtest.cv <- sdmTMB_cv(
  formula = detect ~ rain + scale.fire + modal.nlcd + baro * radiation + temp * radiation + water * scale.veght,
  data = data,
  mesh = mesh,
  family = binomial(link = "logit"),
  spatial = "off",
  spatiotemporal="off",
  fold_ids = data$clust)

ftest.cv$sum_loglik #-12683.10, still best
ntest.cv$sum_loglik #-15887.29
secondtest.cv$sum_loglik #-12872.32

#### marginal effects plots ####

library(ggeffects)
library(patchwork)

# Define continuous predictors and their labels
continuous_predictors <- list(
  temp = "Temperature (scaled)",
  radiation = "Solar Radiation (scaled)",
  baro = "Barometric Pressure (scaled)",
  rain = "Rainfall (scaled)",
  water = "Water Level (scaled)",
  scale.veght = "Vegetation Height (scaled)",
  scale.fire2 = "Fire Brightness (scaled)"
)

# Create a list to store plots
marginal_plots <- list()

# Loop through each predictor
for (predictor_name in names(continuous_predictors)) {
  
  cat("Creating plot for", predictor_name, "\n")
  
  # Get range of predictor
  pred_range <- seq(min(data[[predictor_name]], na.rm = TRUE), 
                    max(data[[predictor_name]], na.rm = TRUE), 
                    length.out = 100)
  
  # Create prediction data - start with the varying predictor
  pred_data <- data.frame(
    x_var = pred_range  # Placeholder name
  )
  
  # Add all other predictors at their means
  pred_data$temp <- mean(data$temp, na.rm = TRUE)
  pred_data$radiation <- mean(data$radiation, na.rm = TRUE)
  pred_data$baro <- mean(data$baro, na.rm = TRUE)
  pred_data$rain <- mean(data$rain, na.rm = TRUE)
  pred_data$scale.fire2 <- mean(data$scale.fire2, na.rm = TRUE)
  pred_data$water <- mean(data$water, na.rm = TRUE)
  pred_data$scale.veght <- mean(data$scale.veght, na.rm = TRUE)
  pred_data$modal.nlcd.grp <- names(sort(table(data$modal.nlcd.grp), decreasing = TRUE))[1]
  pred_data$month <- names(sort(table(data$month), decreasing = TRUE))[1]
  #pred_data$X <- mean(data$X)
  #pred_data$Y <- mean(data$Y)
  
  # Replace the varying predictor with its range
  pred_data[[predictor_name]] <- pred_range
  
  # Convert factors
  pred_data$modal.nlcd.grp <- as.factor(pred_data$modal.nlcd.grp)
  pred_data$month <- as.factor(pred_data$month)
  
  # Spatial random effect at mean
  #spatial_effects <- pred$omega_s
  #mean_spatial_idx <- which.min(abs(spatial_effects - mean(spatial_effects)))
  #reference_X <- data$X[mean_spatial_idx]
  #reference_Y <- data$Y[mean_spatial_idx]
  #pred_data$X <- reference_X  
  #pred_data$Y <- reference_Y
  
  # Predictions from forecast model
  pred_forecast <- predict(ftest, newdata = pred_data, se_fit = TRUE)
  
  forecast_effects <- data.frame(
    x = pred_data[[predictor_name]],
    prob = plogis(pred_forecast$est),
    lower = plogis(pred_forecast$est - 1.96 * pred_forecast$est_se),
    upper = plogis(pred_forecast$est + 1.96 * pred_forecast$est_se),
    model = "Forecast Model"
  )
  
  # Predictions from null model
  pred_null <- predict(ntest, newdata = pred_data, se_fit = TRUE)
  
  null_effects <- data.frame(
    x = pred_data[[predictor_name]],
    prob = plogis(pred_null$est),
    lower = plogis(pred_null$est - 1.96 * pred_null$est_se),
    upper = plogis(pred_null$est + 1.96 * pred_null$est_se),
    model = "Null Model"
  )
  
  # Combine
  effects_combined <- bind_rows(forecast_effects, null_effects)
  
  # Create plot
  p <- ggplot() +
    # Raw data points
    geom_point(data = data, 
               aes(x = .data[[predictor_name]], y = detect),
               alpha = 0.2, 
               size = 1,
               position = position_jitter(height = 0.02, width = 0)) +
    
    # Confidence ribbons
    geom_ribbon(data = effects_combined,
                aes(x = x, ymin = lower, ymax = upper, fill = model),
                alpha = 0.3) +
    
    # Prediction lines
    geom_line(data = effects_combined,
              aes(x = x, y = prob, color = model, linetype = model),
              linewidth = 1.2) +
    
    # Colors and styling
    scale_color_manual(values = c("Forecast Model" = "yellowgreen", 
                                  "Null Model" = "#377EB8"),
                       name = "Model") +
    scale_fill_manual(values = c("Forecast Model" = "yellowgreen", 
                                 "Null Model" = "#377EB8"),
                      name = "Model") +
    scale_linetype_manual(values = c("Forecast Model" = "solid",
                                     "Null Model" = "dashed"),
                          name = "Model") +
    
    # Labels - use the nice label from the list
    labs(
      x = continuous_predictors[[predictor_name]],
      y = " "
      #title = paste("Marginal Effect of", continuous_predictors[[predictor_name]])
    ) +
    
    # Theme
    theme_minimal(base_size = 12) +
    theme(
      legend.position = "none",
      #legend.title = element_text(face = "bold"),
      panel.grid.minor = element_blank(),
      axis.title.x=element_text(face="bold",size=14)
      #plot.title = element_text(face = "bold", hjust = 0.5)
    ) +
    
    # Y-axis from 0 to 1
    scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2))
  
  # Store plot in list
  marginal_plots[[predictor_name]] <- p
  
  # Save individual plot
  #ggsave(paste0("figures/marginal_effect_", predictor_name, ".png"), p,
   #      width = 8, height = 6, dpi = 300, bg = "white")
}

# View individual plots
print(marginal_plots$temp)
print(marginal_plots$radiation)

#### for the nlcd variable, which is a category and will look different:

# Get all unique land cover categories
nlcd_levels <- unique(data$modal.nlcd.grp)

# Create prediction data for each land cover type
pred_data_nlcd <- expand.grid(
  modal.nlcd.grp = nlcd_levels,
  temp = mean(data$temp, na.rm = TRUE),
  radiation = mean(data$radiation, na.rm = TRUE),
  baro = mean(data$baro, na.rm = TRUE),
  rain = mean(data$rain, na.rm = TRUE),
  scale.fire2 = mean(data$scale.fire2, na.rm = TRUE),
  water = mean(data$water, na.rm = TRUE),
  scale.veght = mean(data$scale.veght, na.rm = TRUE),
  month = names(sort(table(data$month), decreasing = TRUE))[1]
  #X = reference_X,
  #Y = reference_Y
)

# Convert factors
pred_data_nlcd$modal.nlcd.grp <- as.factor(pred_data_nlcd$modal.nlcd.grp)
pred_data_nlcd$month <- as.factor(pred_data_nlcd$month)

# Predictions from forecast model
pred_forecast_nlcd <- predict(ftest, newdata = pred_data_nlcd, se_fit = TRUE)

forecast_effects_nlcd <- data.frame(
  nlcd = pred_data_nlcd$modal.nlcd.grp,
  prob = plogis(pred_forecast_nlcd$est),
  lower = plogis(pred_forecast_nlcd$est - 1.96 * pred_forecast_nlcd$est_se),
  upper = plogis(pred_forecast_nlcd$est + 1.96 * pred_forecast_nlcd$est_se),
  model = "Forecast Model"
)

# Predictions from null model
pred_null_nlcd <- predict(ntest, newdata = pred_data_nlcd, se_fit = TRUE)

null_effects_nlcd <- data.frame(
  nlcd = pred_data_nlcd$modal.nlcd.grp,
  prob = plogis(pred_null_nlcd$est),
  lower = plogis(pred_null_nlcd$est - 1.96 * pred_null_nlcd$est_se),
  upper = plogis(pred_null_nlcd$est + 1.96 * pred_null_nlcd$est_se),
  model = "Null Model"
)

# Combine
effects_nlcd_combined <- bind_rows(forecast_effects_nlcd, null_effects_nlcd)

# merge with the real names of the LC categories

namekey <- data %>% select(modal.nlcd.grp,name)
effects_nlcd_combined <- merge(effects_nlcd_combined,namekey,by.x="nlcd",by.y="modal.nlcd.grp")

# Calculate raw detection rates
raw_rates <- data %>%
  group_by(modal.nlcd.grp) %>%
  summarize(
    detection_rate = mean(detect),
    n = n()
  )

raw_rates <- merge(raw_rates,namekey,by.x="modal.nlcd.grp",by.y="modal.nlcd.grp")

# Create plot for categorical variable
plot_nlcd <- ggplot() +
  # Raw detection rates
  geom_point(data = raw_rates,
             aes(x = name, y = detection_rate),
             size = 3, alpha = 0.5, color = "gray30") +
  
  # Error bars for model predictions
  geom_errorbar(data = effects_nlcd_combined,
                aes(x = name, ymin = lower, ymax = upper, color = model),
                width = 0.3,
                linewidth = 0.8,
                position = position_dodge(width = 0.5)) +
  
  # Points for model predictions
  geom_point(data = effects_nlcd_combined,
             aes(x = name, y = prob, color = model, shape = model),
             size = 3,
             position = position_dodge(width = 0.5)) +
  
  # Colors and styling
  scale_color_manual(values = c("Forecast Model" = "yellowgreen", 
                                "Null Model" = "#377EB8"),
                     name = "Model") +
  scale_shape_manual(values = c("Forecast Model" = 16,
                                "Null Model" = 17),
                     name = "Model") +
  
  # Labels
  labs(
    x = "Land Cover Type (NLCD)",
    y = " "
    #caption = "Gray points = observed detection rates"
  ) +
  
  # Theme
  theme_minimal(base_size = 12) +
  theme(
    legend.position = "bottom",
    legend.title = element_text(face = "bold"),
    panel.grid.minor = element_blank(),
    panel.grid.major.x = element_blank(),
    axis.title.x = element_text(face="bold",size=14),
    axis.text.x = element_text(angle = 45, hjust = 1, size = 12)
  ) +
  
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2))

# Save
#ggsave("figures/marginaleffect_landcover.png", plot_nlcd,
#       width = 8, height = 6, dpi = 300, bg = "white")

# Add to list of plots
marginal_plots$modal.nlcd.grp <- plot_nlcd

# all plots

combined_plot <- wrap_plots(marginal_plots, ncol = 3) +
  plot_annotation(
    title = "Marginal Effects of Environmental Predictors on Python Detection",
    theme = theme(plot.title = element_text(face = "bold", size = 14, hjust = 0.5))
  )

print(combined_plot)


## interaction terms

# Create a list to store interaction plots
interaction_plots <- list()

#### INTERACTION 1: baro:rain ####

# Create a grid of values for both interacting variables
baro_vals <- seq(min(data$baro, na.rm = TRUE), 
                 max(data$baro, na.rm = TRUE), 
                 length.out = 100)
rain_levels <- quantile(data$rain, probs = c(0.1, 0.9), na.rm = TRUE)

# Create prediction data
pred_data_baro_rain <- expand.grid(
  baro = baro_vals,
  rain = rain_levels
)

# Add all other predictors at their means
pred_data_baro_rain$temp <- mean(data$temp, na.rm = TRUE)
pred_data_baro_rain$radiation <- mean(data$radiation, na.rm = TRUE)
pred_data_baro_rain$scale.fire2 <- mean(data$scale.fire2, na.rm = TRUE)
pred_data_baro_rain$water <- mean(data$water, na.rm = TRUE)
pred_data_baro_rain$scale.veght <- mean(data$scale.veght, na.rm = TRUE)
pred_data_baro_rain$modal.nlcd.grp <- as.factor(names(sort(table(data$modal.nlcd.grp), decreasing = TRUE))[1])
pred_data_baro_rain$month <- as.factor(names(sort(table(data$month), decreasing = TRUE))[1])

# Predictions from forecast model
pred_forecast_int1 <- predict(ftest, newdata = pred_data_baro_rain, se_fit = TRUE)

forecast_int1 <- data.frame(
  baro = pred_data_baro_rain$baro,
  rain = pred_data_baro_rain$rain,
  prob = plogis(pred_forecast_int1$est),
  lower = plogis(pred_forecast_int1$est - 1.96 * pred_forecast_int1$est_se),
  upper = plogis(pred_forecast_int1$est + 1.96 * pred_forecast_int1$est_se),
  model = "Forecast Model"
)

# Create rain level labels
levellabel <- c("10th Percentile","90th Percentile")
forecast_int1$rain_cat <- factor(
  forecast_int1$rain,
  levels = rain_levels,
  labels = paste0("Rain = ",levellabel))


pred_null_int1 <- predict(ntest, newdata = pred_data_baro_rain, se_fit = TRUE)

null_effects_int1 <- data.frame(
  baro = pred_null_int1$baro,
  rain = pred_null_int1$rain,
  prob = plogis(pred_null_int1$est),
  lower = plogis(pred_null_int1$est - 1.96 * pred_null_int1$est_se),
  upper = plogis(pred_null_int1$est + 1.96 * pred_null_int1$est_se),
  model = "Null Model"
)
null_effects_int1$rain_cat <- "Null"

# Combine
forecast_int1 <- bind_rows(forecast_int1, null_effects_int1)

# Plot
plot_baro_rain <- ggplot() +
  # Raw data points - jittered by rain level
  geom_point(data = data, 
             aes(x = baro, y = detect),
             alpha = 0.2, 
             size = 1,
             position = position_jitter(height = 0.02, width = 0)) +
  
  # Confidence ribbons - separate for each rain level
  geom_ribbon(data = forecast_int1,
              aes(x = baro, ymin = lower, ymax = upper, fill = rain_cat),
              alpha = 0.3) +
  
  # Prediction lines
  geom_line(data = forecast_int1,
            aes(x = baro, y = prob, color = rain_cat, linetype = model),
            linewidth = 1.2) +
  
  # Colors and styling
  scale_color_manual(values = c("Rain = 10th Percentile" = "aquamarine1", 
                                #"Rain = 50th Percentile" = "seagreen4",
                                "Rain = 90th Percentile" = "darkgreen",
                                "Null" = "#377EB8"),
                     name = "Model") +
  scale_fill_manual(values = c("Rain = 10th Percentile" = "aquamarine1", 
                               #"Rain = 50th Percentile" = "seagreen4",
                               "Rain = 90th Percentile" = "darkgreen",
                               "Null" = "#377EB8"),
                    name = "Model") +
  scale_linetype_manual(values = c("Forecast Model" = "solid",
                                   "Null Model" = "dashed"),
                        name = "Model") +
  # Remove fill from legend, keep only color 
  guides(fill = "none") +
  # Labels
  labs(
    x = "Barometric Pressure (scaled)",  # Or use your nice label
    y = " "
  ) +
  
  # Theme
  theme_minimal(base_size = 12) +
  theme(
    legend.position = "bottom",
    panel.grid.minor = element_blank(),
    axis.title.x = element_text(face = "bold", size = 14)
  ) +
  
  # Y-axis from 0 to 1
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2)) 

interaction_plots$baro_rain <- plot_baro_rain

#### INTERACTION 2: rain:scale.fire2 ####

# Create a grid of values
rain_vals <- seq(min(data$rain, na.rm = TRUE), 
                 max(data$rain, na.rm = TRUE), 
                 length.out = 100)
fire_levels <- quantile(data$scale.fire2, probs = c(0.1, 0.9), na.rm = TRUE)

# Create prediction data
pred_data_rain_fire <- expand.grid(
  rain = rain_vals,
  scale.fire2 = fire_levels
)

# Add all other predictors at their means
pred_data_rain_fire$temp <- mean(data$temp, na.rm = TRUE)
pred_data_rain_fire$radiation <- mean(data$radiation, na.rm = TRUE)
pred_data_rain_fire$baro <- mean(data$baro, na.rm = TRUE)
pred_data_rain_fire$water <- mean(data$water, na.rm = TRUE)
pred_data_rain_fire$scale.veght <- mean(data$scale.veght, na.rm = TRUE)
pred_data_rain_fire$modal.nlcd.grp <- as.factor(names(sort(table(data$modal.nlcd.grp), decreasing = TRUE))[1])
pred_data_rain_fire$month <- as.factor(names(sort(table(data$month), decreasing = TRUE))[1])

# Predictions from forecast model
pred_forecast_int2 <- predict(ftest, newdata = pred_data_rain_fire, se_fit = TRUE, re_form = NA)

forecast_int2 <- data.frame(
  rain = pred_data_rain_fire$rain,
  fire = pred_data_rain_fire$scale.fire2,
  prob = plogis(pred_forecast_int2$est),
  lower = plogis(pred_forecast_int2$est - 1.96 * pred_forecast_int2$est_se),
  upper = plogis(pred_forecast_int2$est + 1.96 * pred_forecast_int2$est_se),
  model = "Forecast Model"
)

# Create fire level labels

forecast_int2$fire_cat <- factor(
  forecast_int2$fire,
  levels = fire_levels,
  labels = paste0("Fire = ", levellabel))


# Plot
# Create a grid of values
rain_vals <- seq(min(data$rain, na.rm = TRUE), 
                 max(data$rain, na.rm = TRUE), 
                 length.out = 100)
fire_levels <- quantile(data$scale.fire2, probs = c(0.1, 0.9), na.rm = TRUE)

# Create prediction data
pred_data_rain_fire <- expand.grid(
  rain = rain_vals,
  scale.fire2 = fire_levels
)

# Add all other predictors at their means
pred_data_rain_fire$temp <- mean(data$temp, na.rm = TRUE)
pred_data_rain_fire$radiation <- mean(data$radiation, na.rm = TRUE)
pred_data_rain_fire$baro <- mean(data$baro, na.rm = TRUE)
pred_data_rain_fire$water <- mean(data$water, na.rm = TRUE)
pred_data_rain_fire$scale.veght <- mean(data$scale.veght, na.rm = TRUE)
pred_data_rain_fire$modal.nlcd.grp <- as.factor(names(sort(table(data$modal.nlcd.grp), decreasing = TRUE))[1])
pred_data_rain_fire$month <- as.factor(names(sort(table(data$month), decreasing = TRUE))[1])

# Predictions from forecast model
pred_forecast_int2 <- predict(ftest, newdata = pred_data_rain_fire, se_fit = TRUE)
forecast_int2 <- data.frame(
  rain = pred_data_rain_fire$rain,
  fire = pred_data_rain_fire$scale.fire2,
  prob = plogis(pred_forecast_int2$est),
  lower = plogis(pred_forecast_int2$est - 1.96 * pred_forecast_int2$est_se),
  upper = plogis(pred_forecast_int2$est + 1.96 * pred_forecast_int2$est_se),
  model = "Forecast Model"
)

# Create fire level labels
levellabel <- c("10th Percentile", "90th Percentile")
forecast_int2$fire_cat <- factor(
  forecast_int2$fire,
  levels = fire_levels,
  labels = paste0("Fire = ", levellabel)
)

# Predictions from null model
pred_null_int2 <- predict(ntest, newdata = pred_data_rain_fire, se_fit = TRUE)
null_effects_int2 <- data.frame(
  rain = pred_data_rain_fire$rain,
  fire = pred_data_rain_fire$scale.fire2,
  prob = plogis(pred_null_int2$est),
  lower = plogis(pred_null_int2$est - 1.96 * pred_null_int2$est_se),
  upper = plogis(pred_null_int2$est + 1.96 * pred_null_int2$est_se),
  model = "Null Model"
)
null_effects_int2$fire_cat <- "Null"

# Combine
forecast_int2 <- bind_rows(forecast_int2, null_effects_int2)

# Plot
plot_rain_fire <- ggplot() +
  # Raw data points - jittered by rain level
  geom_point(data = data, 
             aes(x = rain, y = detect),
             alpha = 0.2, 
             size = 1,
             position = position_jitter(height = 0.02, width = 0)) +
  
  # Confidence ribbons - separate for each rain level
  geom_ribbon(data = forecast_int2,
              aes(x = rain, ymin = lower, ymax = upper, fill = fire_cat),
              alpha = 0.3) +
  
  # Prediction lines
  geom_line(data = forecast_int2,
            aes(x = rain, y = prob, color = fire_cat, linetype = model),
            linewidth = 1.2) +
  
  # Colors and styling
  scale_color_manual(values = c("Fire = 10th Percentile" = "aquamarine1", 
                                #"Rain = 50th Percentile" = "seagreen4",
                                "Fire = 90th Percentile" = "darkgreen",
                                "Null" = "#377EB8"),
                     name = "Model") +
  scale_fill_manual(values = c("Fire = 10th Percentile" = "aquamarine1", 
                               #"Rain = 50th Percentile" = "seagreen4",
                               "Fire = 90th Percentile" = "darkgreen",
                               "Null" = "#377EB8"),
                    name = "Model") +
  scale_linetype_manual(values = c("Forecast Model" = "solid",
                                   "Null Model" = "dashed"),
                        name = "Model") +
  # Remove fill from legend, keep only color 
  guides(fill = "none") +
  # Labels
  labs(
    x = "Rainfall (scaled)",  
    y = " "
  ) +
  
  # Theme
  theme_minimal(base_size = 12) +
  theme(
    legend.position = "bottom",
    panel.grid.minor = element_blank(),
    axis.title.x = element_text(face = "bold", size = 14)
  ) +
  
  # Y-axis from 0 to 1
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2)) 

plot_rain_fire
interaction_plots$rain_fire <- plot_rain_fire
#ggsave("figures/interaction_rain_fire.png", plot_rain_fire,
 #      width = 8, height = 6, dpi = 300, bg = "white")


#### INTERACTION 3: water:scale.veght ####

# Create a grid of values
water_vals <- seq(min(data$water, na.rm = TRUE), 
                  max(data$water, na.rm = TRUE), 
                  length.out = 100)
veght_levels <- quantile(data$scale.veght, probs = c(0.1, 0.9), na.rm = TRUE)

# Create prediction data
pred_data_water_veght <- expand.grid(
  water = water_vals,
  scale.veght = veght_levels
)

# Add all other predictors at their means
pred_data_water_veght$temp <- mean(data$temp, na.rm = TRUE)
pred_data_water_veght$radiation <- mean(data$radiation, na.rm = TRUE)
pred_data_water_veght$baro <- mean(data$baro, na.rm = TRUE)
pred_data_water_veght$rain <- mean(data$rain, na.rm = TRUE)
pred_data_water_veght$scale.fire2 <- mean(data$scale.fire2, na.rm = TRUE)
pred_data_water_veght$modal.nlcd.grp <- as.factor(names(sort(table(data$modal.nlcd.grp), decreasing = TRUE))[1])
pred_data_water_veght$month <- as.factor(names(sort(table(data$month), decreasing = TRUE))[1])

# Predictions from forecast model
pred_forecast_int3 <- predict(ftest, newdata = pred_data_water_veght, se_fit = TRUE)
forecast_int3 <- data.frame(
  water = pred_data_water_veght$water,
  veght = pred_data_water_veght$scale.veght,
  prob = plogis(pred_forecast_int3$est),
  lower = plogis(pred_forecast_int3$est - 1.96 * pred_forecast_int3$est_se),
  upper = plogis(pred_forecast_int3$est + 1.96 * pred_forecast_int3$est_se),
  model = "Forecast Model"
)

# Create veght level labels
levellabel <- c("10th Percentile", "90th Percentile")
forecast_int3$veght_cat <- factor(
  forecast_int3$veght,
  levels = veght_levels,
  labels = paste0("Vegetation Height = ", levellabel)
)

# Predictions from null model
pred_null_int3 <- predict(ntest, newdata = pred_data_water_veght, se_fit = TRUE)
null_effects_int3 <- data.frame(
  water = pred_data_water_veght$water,
  veght = pred_data_water_veght$scale.veght,
  prob = plogis(pred_null_int3$est),
  lower = plogis(pred_null_int3$est - 1.96 * pred_null_int3$est_se),
  upper = plogis(pred_null_int3$est + 1.96 * pred_null_int3$est_se),
  model = "Null Model"
)
null_effects_int3$veght_cat <- "Null"

# Combine
forecast_int3 <- bind_rows(forecast_int3, null_effects_int3)

# Plot
plot_water_veght <- ggplot() +
  # Raw data points - jittered by water level
  geom_point(data = data, 
             aes(x = water, y = detect),
             alpha = 0.2, 
             size = 1,
             position = position_jitter(height = 0.02, width = 0)) +
  
  # Confidence ribbons - separate for each veght level
  geom_ribbon(data = forecast_int3,
              aes(x = water, ymin = lower, ymax = upper, fill = veght_cat),
              alpha = 0.3) +
  
  # Prediction lines
  geom_line(data = forecast_int3,
            aes(x = water, y = prob, color = veght_cat, linetype = model),
            linewidth = 1.2) +
  
  # Colors and styling
  scale_color_manual(values = c("Vegetation Height = 10th Percentile" = "aquamarine1", 
                                "Vegetation Height = 90th Percentile" = "darkgreen",
                                "Null" = "#377EB8"),
                     name = "Model") +
  scale_fill_manual(values = c("Vegetation Height = 10th Percentile" = "aquamarine1", 
                               "Vegetation Height = 90th Percentile" = "darkgreen",
                               "Null" = "#377EB8"),
                    name = "Model") +
  scale_linetype_manual(values = c("Forecast Model" = "solid",
                                   "Null Model" = "dashed"),
                        name = "Model") +
  # Remove fill from legend, keep only color 
  guides(fill = "none") +
  # Labels
  labs(
    x = "Water Level (scaled)",  
    y = " "
  ) +
  
  # Theme
  theme_minimal(base_size = 12) +
  theme(
    legend.position = "bottom",
    panel.grid.minor = element_blank(),
    axis.title.x = element_text(face = "bold", size = 14)
  ) +
  
  # Y-axis from 0 to 1
  scale_y_continuous(limits = c(0, 1), breaks = seq(0, 1, 0.2)) 

plot_water_veght
interaction_plots$water_veght <- plot_water_veght


#### COMBINED INTERACTION PLOT ####
combined_interaction_plot <- wrap_plots(interaction_plots, ncol = 2) +
  plot_annotation(
    title = "Interaction Effects on Python Detection Probability",
    theme = theme(plot.title = element_text(face = "bold", size = 14, hjust = 0.5))
  )

print(combined_interaction_plot)

#### Example Hind-cast ####

### Load and format all the predictor variables as rasters
fl <- st_read("data/Detailed_Florida_State_Boundary.shp")
pypt <- st_read("data/georeferenced/python_pres.gpkg")
fl <- st_transform(fl,crs(pypt))

baro_rast <- rast("outputs/barometric/baro2024-08-11.tif")
temp_rast <- rast("outputs/temp/temp2024-08-11.tif")
radiation_rast <- rast("outputs/radiation/radiation2024-08-11.tif")
rain_rast <- rast("outputs/rainfall/rain2024-08-11.tif")
water_rast <- rast("outputs/waterlevel/water2024-08-11.tif")
veght_rast <- rast("data/georeferenced/medianveght2024.tif")
nlcd_rast <- rast("data/georeferenced/NLDC2024.tif")
veght_rast <- scale(veght_rast)

template <- rast(vect(pypt),res=1000,crs=crs(pypt))
template <- crop(template,ext(temp_rast))
values(template) <- 0

baro_rast <- resample(baro_rast,template,method="bilinear")
temp_rast <- resample(temp_rast,template,method="bilinear")
radiation_rast <- resample(radiation_rast,template,method="bilinear")
rain_rast <- resample(rain_rast,template,method="bilinear")
water_rast <- resample(water_rast,template,method="bilinear")
veght_rast <- resample(veght_rast,template,method="bilinear")
nlcd_rast <- resample(nlcd_rast,template,method="near")
veght_rast <- resample(veght_rast,template,method="bilinear")

# Fire is vector data. convert it to raster.

fire <- st_read("data/raw/fire/fire_archive_M-C61_671025.shp")
fire2 <- st_read("data/raw/fire/fire_archive_M-C61_677054.shp")
fire <- rbind(fire,fire2)
fire <- st_transform(fire,st_crs(pypt))
firevect <- vect(fire)
firevect <- firevect[firevect$ACQ_DATE=="2024-08-11"]

# scale the fire brightness to match how it was done in training data

firemean <- mean(data$fire.bright,na.rm=T)
firesd <- sd(data$fire.bright,na.rm=T)
firezero <- unique(data$scale.fire2[data$fire.bright==0])

if(any(relate(template,firevect,"contains"))==TRUE){
  
  # Apply the SAME scaling to new data
  fire_rast <- rasterize(firevect, template, field = "BRIGHTNESS", fun = "max")
  fire_rast_scaled <- (fire_rast - firemean) / firesd
  fire_rast_scaled <- subst(fire_rast_scaled, NA, firezero)  
  fire_rast_scaled <- mask(fire_rast_scaled, fl)
  
} else {
  
  fire_rast_scaled <- template
  fire_rast_scaled <- subst(fire_rast_scaled,0,firezero)
  fire_rast_scaled <- mask(fire_rast_scaled,fl)
  
}

# Stack them
env_stack <- c(temp_rast[[1]], radiation_rast[[1]], nlcd_rast, baro_rast[[1]], rain_rast[[1]],
               water_rast[[1]], veght_rast, fire_rast_scaled)
names(env_stack) <- c("temp",  "radiation","modal.nlcd.grp","baro","rain",
                      "water", "scale.veght", "scale.fire2")

# Format as dataframe for use in prediction
pred_df <- as.data.frame(env_stack, xy = TRUE)
names(pred_df)[1:2] <- c("X", "Y")
pred_df$X <- pred_df$X/1000
pred_df$Y <- pred_df$Y/1000

pred_df <- pred_df[complete.cases(pred_df), ]
pred_df <- pred_df %>%
  mutate(modal.nlcd.grp = case_when(
    modal.nlcd.grp %in% c("43", "52") ~ "Other",  # the problem categories; less than 30 training points each and cat 43 has complete separation
    TRUE ~ as.character(modal.nlcd.grp)
  ),
  modal.nlcd.grp = as.factor(modal.nlcd.grp))
pred_df$modal.nlcd.grp <- factor(pred_df$modal.nlcd.grp,levels=levels(data$modal.nlcd.grp)) #### Modal NLCD is a factor and creates issues with pred (levels must be identical)
pred_df$month <- 2
pred_df$month <- factor(pred_df$month,levels=levels(data$month))
pred_df <- pred_df %>% filter(!is.na(modal.nlcd.grp))

### Predict

batch_size <- 500  # Adjust based on your RAM
n_batches <- ceiling(nrow(pred_df) / batch_size)

all_predictions <- list()

for(i in 1:n_batches) {
  
  cat("Processing batch", i, "of", n_batches, "\n")
  
  # Get batch indices
  start_idx <- (i - 1) * batch_size + 1
  end_idx <- min(i * batch_size, nrow(pred_df))
  
  batch_df <- pred_df[start_idx:end_idx, ]
  
  # Predict on batch
  batch_pred <- predict(ftest, 
                        newdata = batch_df,
                        xy_cols = c("X", "Y"),
                        return_tmb_object = FALSE)
  
  # Store predictions
  all_predictions[[i]] <- data.frame(
    X = batch_df$X,
    Y = batch_df$Y,
    est = batch_pred$est,
    prob_presence = plogis(batch_pred$est)
  )
  
  # Clean up memory
  rm(batch_pred, batch_df)
  gc()
}

# Combine all batches
pred_results <- bind_rows(all_predictions)
pred_results$X <- pred_results$X*1000
pred_results$Y <- pred_results$Y*1000

# Convert to raster
prob_raster <- rast(pred_results[, c("X", "Y", "prob_presence")],
                    type = "xyz", 
                    crs = crs(pypt))
plot(prob_raster)
plot(pypt$geom[pypt$Date=="2024-08-11"],add=T,col="red",pch=16)
minipt <- pypt[pypt$Date=="2024-08-11",]
st_write(minipt,"figures/augpypt.shp")
writeRaster(prob_raster,"figures/hindcast_2024-08-11.tif")

roads <- st_read("data/North_American_Roads.shp")
roads <- st_transform(roads,st_crs(pypt))
roads <- st_crop(roads,pypt)
roadbuff <- st_buffer(roads,dist=5000,joinStyle="MITRE")

clip1 <- mask(prob_raster,roadbuff)
writeRaster(clip1,"figures/august road clip.tif",overwrite=T)

######## second date with different weather to make sure it changes

baro_rast <- rast("outputs/barometric/baro2018-01-20.tif")
temp_rast <- rast("outputs/temp/temp2018-01-20.tif")
radiation_rast <- rast("outputs/radiation/radiation2018-01-20.tif")
rain_rast <- rast("outputs/rainfall/rain2018-01-20.tif")
water_rast <- rast("outputs/waterlevel/water2018-01-20.tif")
veght_rast <- rast("data/georeferenced/medianveght2018.tif")
nlcd_rast <- rast("data/georeferenced/NLDC2018.tif")
veght_rast <- scale(veght_rast)

template <- rast(vect(pypt),res=1000,crs=crs(pypt))
template <- crop(template,ext(temp_rast))
values(template) <- 0

baro_rast <- resample(baro_rast,template,method="bilinear")
temp_rast <- resample(temp_rast,template,method="bilinear")
radiation_rast <- resample(radiation_rast,template,method="bilinear")
rain_rast <- resample(rain_rast,template,method="bilinear")
water_rast <- resample(water_rast,template,method="bilinear")
veght_rast <- resample(veght_rast,template,method="bilinear")
nlcd_rast <- resample(nlcd_rast,template,method="near")
veght_rast <- resample(veght_rast,template,method="bilinear")

# Fire is vector data. convert it to raster.

fire <- st_read("data/raw/fire/fire_archive_M-C61_671025.shp")
fire2 <- st_read("data/raw/fire/fire_archive_M-C61_677054.shp")
fire <- rbind(fire,fire2)
fire <- st_transform(fire,st_crs(pypt))
firevect <- vect(fire)
firevect <- firevect[firevect$ACQ_DATE=="2018-01-20"]

# scale the fire brightness to match how it was done in training data

firemean <- mean(data$fire.bright,na.rm=T)
firesd <- sd(data$fire.bright,na.rm=T)
firezero <- unique(data$scale.fire2[data$fire.bright==0])

if(any(relate(template,firevect,"contains"))==TRUE){
  
  # Apply the SAME scaling to new data
  fire_rast <- rasterize(firevect, template, field = "BRIGHTNESS", fun = "max")
  fire_rast_scaled <- (fire_rast - firemean) / firesd
  fire_rast_scaled <- subst(fire_rast_scaled, NA, firezero)  
  fire_rast_scaled <- mask(fire_rast_scaled, fl)
  
} else {
  
  fire_rast_scaled <- template
  fire_rast_scaled <- subst(fire_rast_scaled,0,firezero)
  fire_rast_scaled <- mask(fire_rast_scaled,fl)
  
}

# Stack them
env_stack <- c(temp_rast[[1]], radiation_rast[[1]], nlcd_rast, baro_rast[[1]], rain_rast[[1]],
               water_rast[[1]], veght_rast, fire_rast_scaled)
names(env_stack) <- c("temp",  "radiation","modal.nlcd.grp","baro","rain",
                      "water", "scale.veght", "scale.fire2")

# Format as dataframe for use in prediction
pred_df <- as.data.frame(env_stack, xy = TRUE)
names(pred_df)[1:2] <- c("X", "Y")
pred_df$X <- pred_df$X/1000
pred_df$Y <- pred_df$Y/1000

pred_df <- pred_df[complete.cases(pred_df), ]
pred_df <- pred_df %>%
  mutate(modal.nlcd.grp = case_when(
    modal.nlcd.grp %in% c("43", "52") ~ "Other",  # the problem categories; less than 30 training points each and cat 43 has complete separation
    TRUE ~ as.character(modal.nlcd.grp)
  ),
  modal.nlcd.grp = as.factor(modal.nlcd.grp))
pred_df$modal.nlcd.grp <- factor(pred_df$modal.nlcd.grp,levels=levels(data$modal.nlcd.grp)) #### Modal NLCD is a factor and creates issues with pred (levels must be identical)
pred_df$month <- 2
pred_df$month <- factor(pred_df$month,levels=levels(data$month))
pred_df <- pred_df %>% filter(!is.na(modal.nlcd.grp))


### Predict

batch_size <- 500  # Adjust based on your RAM
n_batches <- ceiling(nrow(pred_df) / batch_size)

all_predictions <- list()

for(i in 1:n_batches) {
  
  cat("Processing batch", i, "of", n_batches, "\n")
  
  # Get batch indices
  start_idx <- (i - 1) * batch_size + 1
  end_idx <- min(i * batch_size, nrow(pred_df))
  
  batch_df <- pred_df[start_idx:end_idx, ]
  
  # Predict on batch
  batch_pred <- predict(ftest, 
                        newdata = batch_df,
                        xy_cols = c("X", "Y"),
                        return_tmb_object = FALSE)
  
  # Store predictions
  all_predictions[[i]] <- data.frame(
    X = batch_df$X,
    Y = batch_df$Y,
    est = batch_pred$est,
    prob_presence = plogis(batch_pred$est)
  )
  
  # Clean up memory
  rm(batch_pred, batch_df)
  gc()
}

# Combine all batches
pred_results <- bind_rows(all_predictions)
pred_results$X <- pred_results$X*1000
pred_results$Y <- pred_results$Y*1000

# Convert to raster
prob_raster2 <- rast(pred_results[, c("X", "Y", "prob_presence")],
                    type = "xyz", 
                    crs = crs(pypt))
plot(prob_raster2)
plot(pypt$geom[pypt$Date=="2018-01-20"],add=T,col="red",pch=16)

clip2 <- mask(prob_raster2,roadbuff)
plot(clip2)
writeRaster(clip2,"figures/jan road clip.tif")

cor(values(prob_raster), values(prob_raster2), use = "complete.obs")

#### True future forecast ####
### This may or may not be needed for the purposes of the app. Day-of data
# from SFWMD could be sufficient for an evening update. 

### How to call Weather forecasts from open-meteo: 
library(httr)
library(jsonlite)

fl_bbox <- st_bbox(fl)
fl_bbox_latlon <- list(
  lat_min = 24.5,
  lat_max = 31.0,
  lon_min = -87.6,
  lon_max = -80.0
)

# Create grid of points across Florida (0.1 degree resolution)
lat_seq <- seq(fl_bbox_latlon$lat_min, fl_bbox_latlon$lat_max, by = 0.1)
lon_seq <- seq(fl_bbox_latlon$lon_min, fl_bbox_latlon$lon_max, by = 0.1)
grid <- expand.grid(lat = lat_seq, lon = lon_seq)

# Fetch forecast for florida
# replace target date as needed

get_forecast <- function(lat, lon, target_date = "2025-02-25", max_retries = 3) {
  
  #url <- "https://api.open-meteo.com/v1/forecast" # for dates in the future
  
  url <- "https://previous-runs-api.open-meteo.com/v1/forecast" # for past dates
  
  for (attempt in 1:max_retries) {
    tryCatch({
      response <- GET(url, query = list(
        latitude = lat,
        longitude = lon,
        hourly = paste(c("temperature_2m", "surface_pressure", "shortwave_radiation"), collapse = ","),
        daily = "rain_sum",
        start_date = target_date,
        end_date = target_date,
        temperature_unit = "celsius",
        timezone = "America/New_York"
      ))
      
      if (status_code(response) == 200) {
        data <- fromJSON(content(response, "text"))
        return(list(
          hourly = data$hourly,
          daily = data$daily
        ))
      } else if (status_code(response) == 400) {
        error_content <- content(response, "text")
        if (grepl("limit exceeded", error_content, ignore.case = TRUE)) {
          cat("Rate limit hit at lat:", lat, "lon:", lon, "\n")
          return("RATE_LIMIT")
        } else {
          cat("Error at lat:", lat, "lon:", lon, "\n")
          cat("Error message:", error_content, "\n")
          return(NULL)
        }
      } else {
        cat("HTTP error", status_code(response), "at lat:", lat, "lon:", lon, "\n")
        return(NULL)
      }
    }, error = function(e) {
      if (attempt < max_retries) {
        cat("Connection error (attempt", attempt, "of", max_retries, ") at lat:", lat, "lon:", lon, "\n")
        cat("Error:", e$message, "\n")
        cat("Waiting 5 seconds before retry...\n")
        Sys.sleep(5)
      } else {
        cat("Failed after", max_retries, "attempts at lat:", lat, "lon:", lon, "\n")
        return(NULL)
      }
    })
  }
  
  return(NULL)
}

# Initialize BOTH result lists
results_hourly <- list()
results_daily <- list()

# Fetch data for all grid points - SLOW!!!

cat("Fetching weather data for", nrow(grid), "grid points...\n")
cat("Estimated time: ~", round(nrow(grid) * 0.15 / 60, 1), "minutes\n")

for (i in 1:nrow(grid)) {
  if (i %% 50 == 0) cat("Progress:", i, "/", nrow(grid), "\n")
  
  forecast <- get_forecast(grid$lat[i], grid$lon[i], target_date = "2025-02-25")
  
  # Check if we hit rate limit
  if (!is.null(forecast) && is.character(forecast) && forecast == "RATE_LIMIT") {
    cat("Rate limit hit. Waiting 65 minutes before continuing...\n")
    Sys.sleep(65 * 60)
    forecast <- get_forecast(grid$lat[i], grid$lon[i], target_date = "2025-02-25")
  }
  
  if (!is.null(forecast) && is.list(forecast)) {
    # Average hourly data across the day
    results_hourly[[i]] <- data.frame(
      lat = grid$lat[i],
      lon = grid$lon[i],
      temp_mean = mean(forecast$hourly$temperature_2m, na.rm = TRUE),
      radiation_mean = mean(forecast$hourly$shortwave_radiation, na.rm = TRUE),
      pressure_mean = mean(forecast$hourly$surface_pressure, na.rm = TRUE)
    )
    
    # Extract daily data
    results_daily[[i]] <- data.frame(
      lat = grid$lat[i],
      lon = grid$lon[i],
      date = forecast$daily$time,
      rain = forecast$daily$rain_sum
    )
  }
  
  # Longer delay to respect API limits
  Sys.sleep(0.15)
}

# Combine into dataframes
weather_data_hourly <- bind_rows(results_hourly)
weather_data_daily <- bind_rows(results_daily)

# Convert to rasters so they can be appropriately re-projected

create_raster <- function(data, var_name) {
  df <- data[, c("lon", "lat", var_name)]
  colnames(df) <- c("x", "y", "z")
  df <- df[complete.cases(df), ]
  
  rast(df, type = "xyz", crs = "EPSG:4326")
}

# Generate rasters for hourly averages

temp_mean_rast <- create_raster(weather_data_hourly, "temp_mean")
radiation_mean_rast <- create_raster(weather_data_hourly, "radiation_mean")
pressure_mean_rast <- create_raster(weather_data_hourly, "pressure_mean")
rain_sum_rast <- create_raster(weather_data_daily, "rain")

# project to match 

temp_mean_rast <- project(temp_mean_rast,crs(pypt))
radiation_mean_rast <- project(radiation_mean_rast,crs(pypt))
pressure_mean_rast <- project(pressure_mean_rast,crs(pypt))
rain_sum_rast <- project(rain_sum_rast,crs(pypt))

# they can now be used in prediction per lines 93-119 above.

### Water Level
# Use previous day's water level
# Download from DBHydro using filters described in first table of 
# Analysis Protocol Notes document
# https://insightsdata.sfwmd.gov/#/continuous
# Convert downloaded .csv to spatial points using script 02_CSVtoSpatPoints.R
# Interpolate using 03_Kriging.R section 1

### NCLD and veg height are annual measures. Just use the latest published vers
# Make sure to project it to match pypt crs (Florida GDL Albers) and be 1km resolution
# if using one I haven't already formatted in the data>georeferenced folder.

### Fire has no comparable forecast. Use previous day's data: 
# https://firms.modaps.eosdis.nasa.gov/usfs/active_fire/
# download MODIS 1km 24h, use the BRIGHTNESS variable.

#### Test the hind-cast on forecasted predictors instead of actual:

baro_rast <- scale(pressure_mean_rast)
temp_rast <- scale(temp_mean_rast)
radiation_rast <- scale(radiation_mean_rast)
rain_rast <- scale(rain_sum_rast)
water_rast <- rast("outputs/waterlevel/water2025-02-24.tif") # use day before, as you would with a future date
veght_rast <- rast("data/georeferenced/medianveght2024.tif")
nlcd_rast <- rast("data/georeferenced/NLDC2024.tif")
veght_rast <- scale(veght_rast)

template <- rast(vect(pypt),res=1000,crs=crs(pypt))
template <- crop(template,ext(temp_rast))
values(template) <- 0

baro_rast <- resample(baro_rast,template,method="bilinear")
temp_rast <- resample(temp_rast,template,method="bilinear")
radiation_rast <- resample(radiation_rast,template,method="bilinear")
rain_rast <- resample(rain_rast,template,method="bilinear")
water_rast <- resample(water_rast,template,method="bilinear")
veght_rast <- resample(veght_rast,template,method="bilinear")
nlcd_rast <- resample(nlcd_rast,template,method="near")
veght_rast <- resample(veght_rast,template,method="bilinear")

# Fire is vector data. convert it to raster.

fire <- st_read("data/raw/fire/fire_archive_M-C61_671025.shp")
fire2 <- st_read("data/raw/fire/fire_archive_M-C61_677054.shp")
fire <- rbind(fire,fire2)
fire <- st_transform(fire,st_crs(pypt))
firevect <- vect(fire)
firevect <- firevect[firevect$ACQ_DATE=="2025-02-24"] # also have to use the previous day here
# scale the fire brightness to match how it was done in training data

firemean <- mean(data$fire.bright,na.rm=T)
firesd <- sd(data$fire.bright,na.rm=T)
firezero <- unique(data$scale.fire2[data$fire.bright==0])

if(any(relate(template,firevect,"contains"))==TRUE){
  
  # Apply the SAME scaling to new data
  fire_rast <- rasterize(firevect, template, field = "BRIGHTNESS", fun = "max")
  fire_rast_scaled <- (fire_rast - firemean) / firesd
  fire_rast_scaled <- subst(fire_rast_scaled, NA, firezero)  
  fire_rast_scaled <- mask(fire_rast_scaled, fl)
  
} else {
  
  fire_rast_scaled <- template
  fire_rast_scaled <- subst(fire_rast_scaled,0,firezero)
  fire_rast_scaled <- mask(fire_rast_scaled,fl)
  
}

# Stack them
env_stack <- c(temp_rast[[1]], radiation_rast[[1]], nlcd_rast, baro_rast[[1]], rain_rast[[1]],
               water_rast[[1]], veght_rast, fire_rast_scaled)
names(env_stack) <- c("temp",  "radiation","modal.nlcd","baro","rain",
                      "water", "scale.veght", "scale.fire2")

# Format as dataframe for use in prediction
pred_df <- as.data.frame(env_stack, xy = TRUE)
names(pred_df)[1:2] <- c("X", "Y")
pred_df$X <- pred_df$X/1000
pred_df$Y <- pred_df$Y/1000

pred_df <- pred_df[complete.cases(pred_df), ]
pred_df <- pred_df %>%
  mutate(modal.nlcd.grp = case_when(
    modal.nlcd.grp %in% c("43", "52") ~ "Other",  # combine these categories to avoid complete separation
    TRUE ~ as.character(modal.nlcd.grp)
  ),
  modal.nlcd.grp = as.factor(modal.nlcd.grp))
pred_df$modal.nlcd.grp <- factor(pred_df$modal.nlcd.grp,levels=levels(data$modal.nlcd.grp))
pred_df$month <- 2
pred_df$month <- factor(pred_df$month,levels=levels(data$month))
pred_df <- pred_df %>% filter(!is.na(modal.nlcd.grp))


### Predict

batch_size <- 500  # Adjust based on your RAM
n_batches <- ceiling(nrow(pred_df2) / batch_size)

all_predictions2 <- list()

for(i in 1:n_batches) {
  
  cat("Processing batch", i, "of", n_batches, "\n")
  
  # Get batch indices
  start_idx <- (i - 1) * batch_size + 1
  end_idx <- min(i * batch_size, nrow(pred_df2))
  
  batch_df <- pred_df[start_idx:end_idx, ]
  
  # Predict on batch
  batch_pred <- predict(f, 
                        newdata = batch_df,
                        xy_cols = c("X", "Y"),
                        return_tmb_object = FALSE)
  
  # Store predictions
  all_predictions2[[i]] <- data.frame(
    X = batch_df$X,
    Y = batch_df$Y,
    est = batch_pred$est,
    prob_presence = plogis(batch_pred$est)
  )
  
  # Clean up memory
  rm(batch_pred, batch_df)
  gc()
}

# Combine all batches
pred_results2 <- bind_rows(all_predictions2)
pred_results2$X <- pred_results2$X*1000
pred_results2$Y <- pred_results2$Y*1000

# Convert to raster
prob_raster2 <- rast(pred_results2[, c("X", "Y", "prob_presence")],
                    type = "xyz", 
                    crs = crs(pypt))
plot(prob_raster2)
plot(pypt$geom[pypt$Date=="2025-02-25"],add=T,col="red",pch=16)

