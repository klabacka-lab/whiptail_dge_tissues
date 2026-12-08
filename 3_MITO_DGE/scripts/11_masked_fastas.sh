#!/bin/bash

#SBATCH --time=01:00:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=12G
#SBATCH -J "masked_fastas"   # job name
#SBATCH -o logs/masked_fastas_%a.out
#SBATCH -e logs/masked_fastas_%a.err

# Makes one fasta per sample per reference with only the MiCFiG gene regions.
# The sample's snps are put in (hets as IUPAC codes) and spots with no read
# coverage are filled with N.
# Run as an array, one task per sample (each task does marm and sept):
# sbatch --array=0-26 11_masked_fastas.sh <workdir>
# Output: analysis/gene_fastas/{marm,sept}/<sample>_{marm,sept}_genes.fasta
# Headers: ><sample>|<gene>|<chr>:<start>-<end>

#stop if any step fails
set -eo pipefail

WORKDIR=$1

#scratch files go on the node's local disk (use /tmp if slurm didnt set TMPDIR)
TMPDIR=${TMPDIR:-/tmp}

#bcftools 1.19 module because the conda bcftools (1.9) has no --mask-with
#samtools and bedtools come from dge_environment
module load miniforge3
eval "$(conda shell.bash hook)"
mamba activate dge_environment
module load bcftools/1.19-7gzjaqo

mkdir -p "$WORKDIR"/analysis/gene_fastas/marm
mkdir -p "$WORKDIR"/analysis/gene_fastas/sept

#assign variables
MARM="$WORKDIR"/references/AspMarm/AspMarm.fasta
SEPT="$WORKDIR"/references/AspSept/AspSept.fasta
MARM_VCF="$WORKDIR"/variants/marm/filtered/protein_sites.vcf.gz
SEPT_VCF="$WORKDIR"/variants/sept/filtered/protein_sites.vcf.gz
MARM_BED="$WORKDIR"/variants/marm/filtered/protein_sites.bed.gz
SEPT_BED="$WORKDIR"/variants/sept/filtered/protein_sites.bed.gz
MARM_BAM="$WORKDIR"/haplotype/Marm/mito_dge
SEPT_BAM="$WORKDIR"/haplotype/Sept/mito_dge

#pick this task's sample from the vcf
mapfile -t SAMPLES < <(bcftools query -l "$MARM_VCF")
sample="${SAMPLES[$SLURM_ARRAY_TASK_ID]}"
echo "sample: $sample"

#----- marm -----
#collapse repeat rows of the same gene region into one row, joining the gene names
#(micfig lists a transcript once per mitocarta name, e.g. COX7A1,COX7A2,COX7A2L)
zcat "$MARM_BED" | sort -k1,1 -k2,2n -k3,3n \
    | bedtools groupby -g 1,2,3 -c 4 -o distinct > $TMPDIR/marm_genes.bed

#turn the bed into regions samtools can read (bed is 0 based so add 1 to start)
awk '{print $1":"$2+1"-"$3}' $TMPDIR/marm_genes.bed > $TMPDIR/marm_regions.txt

#find the spots inside genes with no coverage to fill with N
#-split so spliced rna reads dont count as covering the introns
bedtools genomecov -bga -split -ibam "$MARM_BAM"/"$sample"_marm_dedup.bam \
    | awk '$4 < 1' \
    | bedtools intersect -a - -b $TMPDIR/marm_genes.bed -u > $TMPDIR/"$sample"_marm_lowcov.bed

#put the sample snps into the whole genome first (in scratch) and fill low cov with N
#doing the whole genome makes sure overlapping genes all get their snps
bcftools consensus -f "$MARM" -s "$sample" -I \
    --mask $TMPDIR/"$sample"_marm_lowcov.bed --mask-with N \
    "$MARM_VCF" > $TMPDIR/"$sample"_marm_consensus.fasta

#cut each gene out of the sample genome (vcf is snps only so positions dont shift)
samtools faidx $TMPDIR/"$sample"_marm_consensus.fasta -r $TMPDIR/marm_regions.txt \
    > $TMPDIR/"$sample"_marm_genes.fasta

#rename headers to sample|gene|region so samples can be told apart later
awk -v s="$sample" 'NR==FNR {gene[NR]=$4; next}
    /^>/ {n++; print ">"s"|"gene[n]"|"substr($0, 2); next}
    {print}' \
    $TMPDIR/marm_genes.bed $TMPDIR/"$sample"_marm_genes.fasta \
    > "$WORKDIR"/analysis/gene_fastas/marm/"$sample"_marm_genes.fasta

#remove the big scratch genome
rm -f $TMPDIR/"$sample"_marm_consensus.fasta*

#----- repeat but with the sept data -----
zcat "$SEPT_BED" | sort -k1,1 -k2,2n -k3,3n \
    | bedtools groupby -g 1,2,3 -c 4 -o distinct > $TMPDIR/sept_genes.bed

awk '{print $1":"$2+1"-"$3}' $TMPDIR/sept_genes.bed > $TMPDIR/sept_regions.txt

bedtools genomecov -bga -split -ibam "$SEPT_BAM"/"$sample"_sept_dedup.bam \
    | awk '$4 < 1' \
    | bedtools intersect -a - -b $TMPDIR/sept_genes.bed -u > $TMPDIR/"$sample"_sept_lowcov.bed

bcftools consensus -f "$SEPT" -s "$sample" -I \
    --mask $TMPDIR/"$sample"_sept_lowcov.bed --mask-with N \
    "$SEPT_VCF" > $TMPDIR/"$sample"_sept_consensus.fasta

samtools faidx $TMPDIR/"$sample"_sept_consensus.fasta -r $TMPDIR/sept_regions.txt \
    > $TMPDIR/"$sample"_sept_genes.fasta

awk -v s="$sample" 'NR==FNR {gene[NR]=$4; next}
    /^>/ {n++; print ">"s"|"gene[n]"|"substr($0, 2); next}
    {print}' \
    $TMPDIR/sept_genes.bed $TMPDIR/"$sample"_sept_genes.fasta \
    > "$WORKDIR"/analysis/gene_fastas/sept/"$sample"_sept_genes.fasta

rm -f $TMPDIR/"$sample"_sept_consensus.fasta*
