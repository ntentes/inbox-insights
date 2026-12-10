source("prep/build_cohort.R")
source("R/recipes.R")

leads <- generate_funnel_raw()
cohorts <- build_funnel_cohort(leads)
snapshot <- funnel_snapshot(cohorts)

# What share of each cohort had won by the date of the email?
by_email_date <- cohort_conversion(snapshot)
print(tail(by_email_date, 4))

# What share won within its first 30 days?
first_30_days <- cohort_conversion(snapshot, within_days = 30)
print(tail(first_30_days, 4))
