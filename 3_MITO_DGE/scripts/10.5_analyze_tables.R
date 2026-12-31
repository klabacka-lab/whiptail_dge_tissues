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
  summarise(mean_frac = mean(marm_frac), n_rows = n())

#interacting vs non-interacting
interacting_summary <- gene_table |>
  group_by(Interaction_Binary) |>
  summarise(mean(mean_frac), median(mean_frac), n())

#run a wilcoxon test
wilcox.test(mean_frac ~ Interaction_Binary, data = gene_table)

#summaries by categories
tissue_table <- newdata |>
  filter(Interaction_Binary == 1) |>
  group_by(GENE, Tissue) |>
  summarise(mean_frac = mean(marm_frac), n_rows = n())
tissue_summary <- tissue_table |>
  group_by(Tissue) |>
  summarise(mean(mean_frac), median(mean_frac), n())

type_table <- newdata |>
  filter(Interaction_Binary == 1) |>
  group_by(GENE, Interaction_Type) |>
  summarise(mean_frac = mean(marm_frac), n_rows = n())
type_summary <- type_table |>
  group_by(Interaction_Type) |>
  summarise(mean(mean_frac), median(mean_frac), n())

subloc_table <- newdata |>
  filter(Interaction_Binary == 1) |>
  group_by(GENE, SubLocalization) |>
  summarise(mean_frac = mean(marm_frac), n_rows = n())
subloc_summary <- subloc_table |>
  group_by(SubLocalization) |>
  summarise(mean(mean_frac), median(mean_frac), n())

#Oxidative Phosphorylation Complexes
complex_1 <- c("MT-ND1", "MT-ND2", "MT-ND3", "MT-ND4", "MT-ND4L", "MT-ND5", "MT-ND6",
               "NDUFA1", "NDUFA2", "NDUFA3", "NDUFA5", "NDUFA6", "NDUFA7", "NDUFA8",
               "NDUFA9", "NDUFA10", "NDUFA11", "NDUFA12", "NDUFA13", "NDUFAB1",
               "NDUFB1", "NDUFB2", "NDUFB3", "NDUFB4", "NDUFB5", "NDUFB6", "NDUFB7",
               "NDUFB8", "NDUFB9", "NDUFB10", "NDUFB11", "NDUFC1", "NDUFC2",
               "NDUFS1", "NDUFS2", "NDUFS3", "NDUFS4", "NDUFS5", "NDUFS6", "NDUFS7",
               "NDUFS8", "NDUFV1", "NDUFV2", "NDUFV3")

complex_3 <- c("MT-CYB", "CYC1", "UQCR10", "UQCR11", "UQCRB", "UQCRC1", "UQCRC2",
               "UQCRFS1", "UQCRH", "UQCRQ")

complex_4 <- c("MT-CO1", "MT-CO2", "MT-CO3", "COX4I1", "COX4I2", "COX5A", "COX5B",
               "COX6A1", "COX6A2", "COX6B1", "COX6B2", "COX6C", "COX7A1", "COX7A2",
               "COX7A2L", "COX7B", "COX7B2", "COX7C", "COX8A", "COX8C", "NDUFA4")

complex_5 <- c("MT-ATP6", "MT-ATP8", "ATP5F1A", "ATP5F1B", "ATP5F1C", "ATP5F1D",
               "ATP5F1E", "ATP5IF1", "ATP5MC1", "ATP5MC2", "ATP5MC3", "ATP5MK",
               "ATP5ME", "ATP5MF", "ATP5MG", "ATP5MJ", "ATP5PB", "ATP5PD", "ATP5PF",
               "ATP5PO", "DMAC2L")

oxphos <- list(CI = complex_1, CIII = complex_3, CIV = complex_4, CV = complex_5)

oxphos_lookup <- oxphos |>
  enframe(name = "complex", value = "GENE") |>
  unnest("GENE")

oxphos_table <- newdata |>
  filter(Interaction_Binary == 1) |>
  inner_join(oxphos_lookup, by = "GENE") |>
  group_by(GENE, complex) |>
  summarise(mean_frac = mean(marm_frac), n_rows = n())

oxphos_summary <- oxphos_table |>
  group_by(complex) |>
  summarise(mean(mean_frac), median(mean_frac), n())

#Thoughts on the oxphos section:
#I chose to categorize each by where the gene itself was located not by the genes it interacts with
#This means that with certain genes that interact across mulitple complexes only the complex of origin was counted not sure if this is the best move
#Also, all the complex V genes recorded have no listed MT interactions so they won't be included due to the filter by only interacting genes
