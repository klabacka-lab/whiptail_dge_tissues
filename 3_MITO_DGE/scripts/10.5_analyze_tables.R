library(tidyverse)

#load the csv into R
data <- read_csv("/home/vanwper/nobackup/autodelete/dge_tesselatus/analysis/snp_tables/all_mito_snps_annotated.csv")

#split data by reference
marm <- data |>
  filter(REF_GENOME == "marm")
sept <- data |>
  filter(REF_GENOME == "sept")

#check to make sure that the data is completely encapsulated
stopifnot(
  nrow(marm) + nrow(sept) == nrow(data)
)

#calculate marm and sept fractions i.e. fraction of total depth at each site
marm <- marm |>
  mutate(total_depth = REF_ALLELE_DEPTH + ALT_ALLELE_DEPTH) |>
  mutate(marm_frac = REF_ALLELE_DEPTH / total_depth)
sept <- sept |>
  mutate(total_depth = REF_ALLELE_DEPTH + ALT_ALLELE_DEPTH) |>
  mutate(marm_frac = ALT_ALLELE_DEPTH / total_depth)

#put the new data back together
newdata <- bind_rows(marm, sept) |>
  filter(total_depth >= 10)

#summaries for overall marm and sept fractions
overall_summary <- newdata |>
  group_by(REF_GENOME) |>
  summarise(mean = mean(marm_frac), median = median(marm_frac), n = n())

#summary by gene
gene_table <- newdata |>
  group_by(GENE, Interaction_Binary) |>
  summarise(mean_frac = mean(marm_frac), n_sites = n())

#interacting vs non-interacting
interacting_summary <- gene_table |>
  group_by(Interaction_Binary) |>
  summarise(mean(mean_frac), median(mean_frac), n())

#run a wilcoxon test
wilcox.test(mean_frac ~ Interaction_Binary, data = gene_table)

#summaries by categories
tissue_summary <- newdata |>
  filter(Interaction_Binary == 1) |>
  group_by(GENE, Tissue) |>
  summarise(Tissue)