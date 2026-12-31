#!/bin/bash

#SBATCH --time=01:00:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=8G
#SBATCH -J "nonmito_snps"   # job name
#SBATCH -o logs/nonmito_snps.out
#SBATCH -e logs/nonmito_snps.err

# Agent policy: see BYU_ORC_AGENTS.md at the repository root.
#
# Makes a SNP table for genes that are NOT mitochondrial, with the same columns
# and filters as all_mito_snps_annotated.csv. SNPs between genes are left out.
# GENE is the gene symbol, or the gene ID if the annotation has no symbol.
# marm symbols are UniProt entry names (ACADV), sept are gene symbols (ACADVL).
# If genes overlap, the SNP is labelled with only one of them.
#
# Usage (from 3_MITO_DGE/scripts/): sbatch 13_nonmito_snp_table.sh <WORKDIR>
# Output: $WORKDIR/analysis/snp_tables/all_nonmito_snps.csv.gz

#stop if any step fails
set -eo pipefail

#setup variables
WORKDIR=${1%/}
if [[ -z "$WORKDIR" ]]; then
    echo "Usage: $0 <WORKDIR>" >&2
    exit 1
fi
MITOCARTA=../../Human.MitoCarta3.0.csv
SAMPLE_INFO=../../sample_info/SampleInfo.csv
MARM_GFF=$WORKDIR/references/AspMarm/AspMarm.gff
SEPT_GFF=$WORKDIR/references/AspSept/AspSept.gff3
MARM=$WORKDIR/variants/marm/filtered
SEPT=$WORKDIR/variants/sept/filtered
OUT=$WORKDIR/analysis/snp_tables/all_nonmito_snps.csv.gz

#load modules
module load miniforge3
eval "$(conda shell.bash hook)"
mamba activate bcftools

#list the MitoCarta UniProt accessions and gene symbols
python3 -c "
import csv, sys
for row in csv.DictReader(open(sys.argv[1], encoding='utf-8-sig')):
    for name in (row['UniProt'], row['Symbol']):
        if name:
            print(name.upper())
" $MITOCARTA > $WORKDIR/variants/mitocarta_names.txt

#the sept annotation uses old symbols for two mito genes (now MTARC2 and ATP5MC1)
echo "MARC2" >> $WORKDIR/variants/mitocarta_names.txt
echo "ATP5G1" >> $WORKDIR/variants/mitocarta_names.txt

echo '##INFO=<ID=GENE,Number=1,Type=String,Description="Gene overlapping the SNP">' > $WORKDIR/variants/gene_header.txt

##### marm #####

#make a bed of every gene: chrom, start, end, name, UniProt accession
awk -F'\t' -v OFS='\t' '$3 == "gene" {
    name = ""; acc = "NA"
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        if (a[i] ~ /^ID=/) id = substr(a[i], 4)
        if (a[i] ~ /^blast_id="sp\|/) { split(a[i], b, "|"); acc = b[2]; name = b[3]; sub(/_HUMAN.*/, "", name) }
    }
    if (name == "") name = id
    print $1, $4-1, $5, name, acc
}' $MARM_GFF | sort -k1,1 -k2,2n > $MARM/all_genes.bed

#mito genes by accession (catches any that MiCFiG missed)
awk -F'\t' 'NR == FNR { mito[$1]; next } toupper($5) in mito' \
    $WORKDIR/variants/mitocarta_names.txt $MARM/all_genes.bed > $MARM/mitocarta_genes.bed

cut -f1-4 $MARM/all_genes.bed | bgzip -c > $MARM/all_genes.bed.gz
tabix -f -p bed $MARM/all_genes.bed.gz

#drop SNPs in mito genes, then drop SNPs that are not in a gene
bedtools intersect -v -header -a $MARM/filtered_HFStep5.vcf.gz -b $MARM/protein_sites.bed.gz > $MARM/nonmito_1.vcf
bedtools intersect -v -header -a $MARM/nonmito_1.vcf -b $MARM/mitocarta_genes.bed > $MARM/nonmito_2.vcf
bedtools intersect -u -header -a $MARM/nonmito_2.vcf -b $MARM/all_genes.bed.gz | bgzip -c > $MARM/nonmito_3.vcf.gz

#label each SNP with its gene
bcftools annotate -a $MARM/all_genes.bed.gz -c CHROM,FROM,TO,INFO/GENE -h $WORKDIR/variants/gene_header.txt \
    -Oz -o $MARM/nonmito_sites.vcf.gz $MARM/nonmito_3.vcf.gz
bcftools index -f -t $MARM/nonmito_sites.vcf.gz

echo "marm SNPs, all filtered:            $(bcftools view -H $MARM/filtered_HFStep5.vcf.gz | wc -l)"
echo "marm SNPs, outside MiCFiG genes:    $(bcftools view -H $MARM/nonmito_1.vcf | wc -l)"
echo "marm SNPs, outside MitoCarta genes: $(bcftools view -H $MARM/nonmito_2.vcf | wc -l)"
echo "marm SNPs, in a non-mito gene:      $(bcftools view -H $MARM/nonmito_sites.vcf.gz | wc -l)"

##### sept #####

#make a bed of every gene: chrom, start, end, name
#Name="ORF type..." is not a gene name, so it is skipped
awk -F'\t' -v OFS='\t' '$3 == "gene" {
    name = ""
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        if (a[i] ~ /^ID=/) { id = substr(a[i], 4); sub(/\^.*/, "", id) }
        if (a[i] ~ /^Name=[^"]/ && name == "") name = substr(a[i], 6)
    }
    if (name == "") name = id
    print $1, $4-1, $5, name
}' $SEPT_GFF | sort -k1,1 -k2,2n > $SEPT/all_genes.bed

#mito genes by symbol (catches any that MiCFiG missed)
awk -F'\t' 'NR == FNR { mito[$1]; next } toupper($4) in mito' \
    $WORKDIR/variants/mitocarta_names.txt $SEPT/all_genes.bed > $SEPT/mitocarta_genes.bed

bgzip -c $SEPT/all_genes.bed > $SEPT/all_genes.bed.gz
tabix -f -p bed $SEPT/all_genes.bed.gz

#drop SNPs in mito genes, then drop SNPs that are not in a gene
bedtools intersect -v -header -a $SEPT/filtered_HFStep5.vcf.gz -b $SEPT/protein_sites.bed.gz > $SEPT/nonmito_1.vcf
bedtools intersect -v -header -a $SEPT/nonmito_1.vcf -b $SEPT/mitocarta_genes.bed > $SEPT/nonmito_2.vcf
bedtools intersect -u -header -a $SEPT/nonmito_2.vcf -b $SEPT/all_genes.bed.gz | bgzip -c > $SEPT/nonmito_3.vcf.gz

#label each SNP with its gene
bcftools annotate -a $SEPT/all_genes.bed.gz -c CHROM,FROM,TO,INFO/GENE -h $WORKDIR/variants/gene_header.txt \
    -Oz -o $SEPT/nonmito_sites.vcf.gz $SEPT/nonmito_3.vcf.gz
bcftools index -f -t $SEPT/nonmito_sites.vcf.gz

echo "sept SNPs, all filtered:            $(bcftools view -H $SEPT/filtered_HFStep5.vcf.gz | wc -l)"
echo "sept SNPs, outside MiCFiG genes:    $(bcftools view -H $SEPT/nonmito_1.vcf | wc -l)"
echo "sept SNPs, outside MitoCarta genes: $(bcftools view -H $SEPT/nonmito_2.vcf | wc -l)"
echo "sept SNPs, in a non-mito gene:      $(bcftools view -H $SEPT/nonmito_sites.vcf.gz | wc -l)"

##### make the table #####

#one row per individual x SNP where the genotype has the alt allele (same as 06_snp_table.sh)
{
    bcftools query -f '[marm\t%SAMPLE\t%CHROM\t%POS\t%REF\t%ALT\t%GT\t%AD\t%INFO/GENE\n]' $MARM/nonmito_sites.vcf.gz
    bcftools query -f '[sept\t%SAMPLE\t%CHROM\t%POS\t%REF\t%ALT\t%GT\t%AD\t%INFO/GENE\n]' $SEPT/nonmito_sites.vcf.gz
} | awk '
    BEGIN {
        OFS = ","
        print "Tissue,County,IND_ID,REF_GENOME,CHROM,START,END,REF_ALLELE,ALT_ALLELE,GENE,REF_ALLELE_DEPTH,ALT_ALLELE_DEPTH,Delta,FieldTag,GeneType,Official_Symbol,Interaction_Binary,Interaction_Gene,Interaction_Type,SubLocalization"
    }
    # First file: SampleInfo.csv (SampleID,SAMPLE,TISSUE,Location,County)
    NR == FNR {
        sub(/\r$/, "")
        split($0, f, ",")
        fieldtag[f[1]] = f[2]; tissue[f[1]] = f[3]; county[f[1]] = f[5]
        next
    }
    # Second stream: bcftools query output
    {
        split($0, v, "\t")
        if (v[7] !~ /1/) next      # keep only genotypes carrying the alt allele
        s = v[2]
        t = (s in tissue) ? tissue[s] : "NA"
        c = (s in county) ? county[s] : "NA"
        ft = (s in fieldtag) ? fieldtag[s] : "NA"
        if (split(v[8], ad, ",") == 2 && ad[1] != "." && ad[2] != ".") {
            ref_dp = ad[1]; alt_dp = ad[2]; delta = ad[1] - ad[2]
        } else {
            ref_dp = "NA"; alt_dp = "NA"; delta = "NA"
        }
        print t, c, s, v[1], v[3], v[4] - 1, v[4] - 1 + length(v[5]), v[5], v[6], v[9], ref_dp, alt_dp, delta, ft, "NONMITO", v[9], 0, "NA", "", "NA"
    }
' $SAMPLE_INFO - | gzip > $OUT

echo "Wrote $OUT with $(($(zcat $OUT | wc -l) - 1)) rows"

#remove the in-between files
rm -f $MARM/nonmito_1.vcf $MARM/nonmito_2.vcf $MARM/nonmito_3.vcf.gz $MARM/all_genes.bed
rm -f $SEPT/nonmito_1.vcf $SEPT/nonmito_2.vcf $SEPT/nonmito_3.vcf.gz $SEPT/all_genes.bed
rm -f $WORKDIR/variants/gene_header.txt $WORKDIR/variants/mitocarta_names.txt
