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
  mutate(marm_frac = REF_ALLELE_DEPTH / total_depth) |>
  mutate(marm_reads = REF_ALLELE_DEPTH)
sept <- sept |>
  mutate(total_depth = REF_ALLELE_DEPTH + ALT_ALLELE_DEPTH) |>
  mutate(marm_frac = ALT_ALLELE_DEPTH / total_depth) |>
  mutate(marm_reads = ALT_ALLELE_DEPTH)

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
wilcox_result <- wilcox.test(mean_frac ~ Interaction_Binary, data = gene_table)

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
#review with Randy for any changes to this section

#site significance
site_test <- function(y, z) {
  binom.test(x = y, n = z, p = 0.5)$p.value
}

p_values <- mapply(site_test, newdata$marm_reads, newdata$total_depth)

newdata <- newdata |>
  mutate(p_value = p_values) |>
  mutate(p_adj = p.adjust(p_value, method = "BH")) |>
  mutate(bias = case_when(
    p_adj < 0.05 & marm_frac > 0.5 ~ "marm",
    p_adj < 0.05 & marm_frac < 0.5 ~ "sept",
    TRUE ~ "not significant"
  ))

#percentage of significant sites either direction
site_summary <- newdata |>
  count(bias) |>
  mutate(percent = 100 * n / sum(n))

#percentage of marm significant sites and sept significant sites
site_ref_summary <- newdata |>
  count(REF_GENOME, bias) |>
  group_by(REF_GENOME) |>
  mutate(percent = 100 * n / sum(n))

#plots
out_dir <- "/home/vanwper/nobackup/autodelete/dge_tesselatus/analysis/snp_tables/analytics"
dir.create(out_dir, showWarnings = FALSE)

theme_set(theme_classic(base_size = 14))
group_colors <- c("Non-interacting" = "#257de0", "Interacting" = "#f47230")

#label the interacting and non-interacting groups for the plots
plot_data <- newdata |>
  mutate(group = if_else(Interaction_Binary == 1, "Interacting", "Non-interacting"))

#histogram of marm_frac
#density instead of counts because there are far more non-interacting sites
marm_frac_plot <- ggplot(plot_data, aes(x = marm_frac, fill = group)) +
  geom_histogram(aes(y = after_stat(density)), binwidth = 0.02, boundary = 0, color = "white") +
  geom_vline(xintercept = 0.5, linetype = "dashed") +
  facet_wrap(~group, ncol = 1) +
  scale_fill_manual(values = group_colors, guide = "none") +
  labs(x = "Marm allele fraction", y = "Density", title = "Marm allele fraction per site")
ggsave(file.path(out_dir, "marm_frac_histogram.png"), marm_frac_plot, width = 7, height = 6, dpi = 300)

#tissue, one value per gene per tissue, both groups
tissue_plot_table <- plot_data |>
  group_by(GENE, Tissue, group) |>
  summarise(mean_frac = mean(marm_frac), .groups = "drop")

tissue_plot <- ggplot(tissue_plot_table, aes(x = Tissue, y = mean_frac, fill = group)) +
  geom_hline(yintercept = 0.5, linetype = "dashed") +
  geom_boxplot(outlier.size = 0.8, outlier.alpha = 0.5) +
  geom_text(data = count(tissue_plot_table, Tissue, group), aes(y = -0.05, label = paste("n =", n)),
            position = position_dodge(width = 0.75), size = 3) +
  scale_fill_manual(values = group_colors) +
  labs(x = "Tissue", y = "Mean marm allele fraction per gene", fill = NULL,
       title = "Marm allele fraction by tissue")
ggsave(file.path(out_dir, "tissue_boxplot.png"), tissue_plot, width = 7, height = 5, dpi = 300)

#interaction type, interacting genes only, each point is a gene
type_plot <- ggplot(type_table, aes(x = Interaction_Type, y = mean_frac)) +
  geom_hline(yintercept = 0.5, linetype = "dashed") +
  geom_boxplot(outlier.shape = NA, width = 0.5) +
  geom_jitter(width = 0.15, height = 0, color = "#f47230", alpha = 0.7, size = 2) +
  geom_text(data = count(ungroup(type_table), Interaction_Type), aes(y = 0.2, label = paste("n =", n))) +
  labs(x = "Interaction type", y = "Mean marm allele fraction per gene",
       title = "Interacting genes by interaction type")
ggsave(file.path(out_dir, "interaction_type_boxplot.png"), type_plot, width = 7, height = 5, dpi = 300)

#sublocalization, interacting genes only, each point is a gene
subloc_plot <- ggplot(subloc_table, aes(x = SubLocalization, y = mean_frac)) +
  geom_hline(yintercept = 0.5, linetype = "dashed") +
  geom_boxplot(outlier.shape = NA, width = 0.5) +
  geom_jitter(width = 0.15, height = 0, color = "#f47230", alpha = 0.7, size = 2) +
  geom_text(data = count(ungroup(subloc_table), SubLocalization), aes(y = 0.2, label = paste("n =", n))) +
  labs(x = "Sublocalization", y = "Mean marm allele fraction per gene",
       title = "Interacting genes by sublocalization")
ggsave(file.path(out_dir, "sublocalization_boxplot.png"), subloc_plot, width = 7, height = 5, dpi = 300)

#oxphos complex, interacting genes only, each point is a gene
oxphos_plot <- ggplot(oxphos_table, aes(x = complex, y = mean_frac)) +
  geom_hline(yintercept = 0.5, linetype = "dashed") +
  geom_boxplot(outlier.shape = NA, width = 0.5) +
  geom_jitter(width = 0.15, height = 0, color = "#f47230", alpha = 0.7, size = 2) +
  geom_text(data = count(ungroup(oxphos_table), complex), aes(y = 0.2, label = paste("n =", n))) +
  labs(x = "OXPHOS complex", y = "Mean marm allele fraction per gene",
       title = "Interacting genes by OXPHOS complex")
ggsave(file.path(out_dir, "oxphos_boxplot.png"), oxphos_plot, width = 7, height = 5, dpi = 300)

#save output to a summary file
count_text <- c(
  "Marm allele fraction summary",
  "0.5 = balanced, above 0.5 = marm biased, below 0.5 = sept biased",
  "",
  paste("Rows analyzed (depth >= 10):", nrow(newdata)),
  paste("Genes analyzed:", n_distinct(newdata$GENE)),
  paste("Overall mean marm_frac:", round(mean(newdata$marm_frac), 4)),
  paste("Overall median marm_frac:", round(median(newdata$marm_frac), 4)),
  "",
  "By reference genome:",
  capture.output(print(as.data.frame(overall_summary), row.names = FALSE, digits = 4)),
  "",
  "Interacting (1) vs non-interacting (0), one value per gene:",
  capture.output(print(as.data.frame(interacting_summary), row.names = FALSE, digits = 4)),
  paste("Wilcoxon p-value:", signif(wilcox_result$p.value, 3)),
  "",
  "Interacting genes by tissue:",
  capture.output(print(as.data.frame(tissue_summary), row.names = FALSE, digits = 4)),
  "",
  "Interacting genes by interaction type:",
  capture.output(print(as.data.frame(type_summary), row.names = FALSE, digits = 4)),
  "",
  "Interacting genes by sublocalization:",
  capture.output(print(as.data.frame(subloc_summary), row.names = FALSE, digits = 4)),
  "",
  "Interacting genes by OXPHOS complex:",
  capture.output(print(as.data.frame(oxphos_summary), row.names = FALSE, digits = 4)),
  "",
  "Significant sites (binomial test, BH adjusted p < 0.05):",
  capture.output(print(as.data.frame(site_summary), row.names = FALSE, digits = 4)),
  "",
  "Significant sites by reference genome:",
  capture.output(print(as.data.frame(site_ref_summary), row.names = FALSE, digits = 4))
)
writeLines(count_text, file.path(out_dir, "summary.txt"))