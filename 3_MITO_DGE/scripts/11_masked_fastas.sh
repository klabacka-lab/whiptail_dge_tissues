#!/bin/bash

#SBATCH --time=01:00:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=12G
#SBATCH -J "masked_fastas"   # job name
#SBATCH -o logs/masked_fastas_%a.out
#SBATCH -e logs/masked_fastas_%a.err

# Makes one CDS fasta per sample per reference for the MiCFiG genes.
# The sample's snps are put in (hets as IUPAC codes) and spots with no read
# coverage are filled with N. The CDS pieces are spliced together and minus
# strand genes are reverse complemented by gffread.
# Run as an array, one task per sample (each task does marm and sept):
# sbatch --array=0-26 11_masked_fastas.sh <workdir>
# Output: analysis/gene_fastas/{marm,sept}/<sample>_{marm,sept}_CDS.fasta
# Headers: ><sample>|<gene>|<transcript_id>

#stop if any step fails
set -eo pipefail

WORKDIR=$1

#scratch files go on the node's local disk (use /tmp if slurm didnt set TMPDIR)
#each task gets its own folder so tasks on the same node dont overwrite each other
TMPDIR=${TMPDIR:-/tmp}/masked_fastas_${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID}
mkdir -p $TMPDIR

#bcftools 1.19 module because the conda bcftools (1.9) has no --mask-with
#samtools, bedtools and gffread come from dge_environment
module load miniforge3
eval "$(conda shell.bash hook)"
mamba activate dge_environment
module load bcftools/1.19-7gzjaqo

mkdir -p "$WORKDIR"/analysis/gene_fastas/marm
mkdir -p "$WORKDIR"/analysis/gene_fastas/sept

#assign variables
MARM="$WORKDIR"/references/AspMarm/AspMarm.fasta
SEPT="$WORKDIR"/references/AspSept/AspSept.fasta
MARM_GFF="$WORKDIR"/references/AspMarm/AspMarm.gff
SEPT_GFF="$WORKDIR"/references/AspSept/AspSept.gff
MARM_MICFIG="$WORKDIR"/analysis/micfig_output/marm/marm_blast_merged.gff
SEPT_MICFIG="$WORKDIR"/analysis/micfig_output/sept/sept_blast_merged.gff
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

#make a table of micfig transcript id and gene name (same joining of repeat names)
awk -F'\t' '!/^#/ && NF >= 9 {
    id = ""; gene = "NA"
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        if (a[i] ~ /^ID=/) id = substr(a[i], 4)
        if (a[i] ~ /^mito_carta_id=/) gene = substr(a[i], 15)
    }
    print id"\t"gene
}' "$MARM_MICFIG" | sort -k1,1 \
    | bedtools groupby -g 1 -c 2 -o distinct > $TMPDIR/marm_ids.txt

#keep only the micfig transcripts (and their exons) from the reference gff
awk -F'\t' 'NR==FNR {keep[$1]=1; next}
    !/^#/ && NF >= 9 {
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        sub(/^(ID|Parent)=/, "", a[i])
        if (a[i] in keep) {print; break}
    }
}' $TMPDIR/marm_ids.txt "$MARM_GFF" > $TMPDIR/marm_micfig.gff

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

#pull the CDS out of the sample genome with gffread
#the marm (augustus) gff has no CDS rows, its exons are the CDS so use -w
gffread \
    -w $TMPDIR/"$sample"_marm_CDS.fasta \
    -g $TMPDIR/"$sample"_marm_consensus.fasta \
    $TMPDIR/marm_micfig.gff

#rename headers to sample|gene|transcript so samples can be told apart later
awk -v s="$sample" 'NR==FNR {gene[$1]=$2; next}
    /^>/ {id=substr($1, 2); print ">"s"|"gene[id]"|"id; next}
    {print}' \
    $TMPDIR/marm_ids.txt $TMPDIR/"$sample"_marm_CDS.fasta \
    > "$WORKDIR"/analysis/gene_fastas/marm/"$sample"_marm_CDS.fasta

#remove the big scratch genome
rm -f $TMPDIR/"$sample"_marm_consensus.fasta*
rm -f $TMPDIR/"$sample"_marm_CDS.fasta*

#----- repeat but with the sept data -----
zcat "$SEPT_BED" | sort -k1,1 -k2,2n -k3,3n \
    | bedtools groupby -g 1,2,3 -c 4 -o distinct > $TMPDIR/sept_genes.bed

awk -F'\t' '!/^#/ && NF >= 9 {
    id = ""; gene = "NA"
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        if (a[i] ~ /^ID=/) id = substr(a[i], 4)
        if (a[i] ~ /^mito_carta_id=/) gene = substr(a[i], 15)
    }
    print id"\t"gene
}' "$SEPT_MICFIG" | sort -k1,1 \
    | bedtools groupby -g 1 -c 2 -o distinct > $TMPDIR/sept_ids.txt

awk -F'\t' 'NR==FNR {keep[$1]=1; next}
    !/^#/ && NF >= 9 {
    n = split($9, a, ";")
    for (i = 1; i <= n; i++) {
        sub(/^(ID|Parent)=/, "", a[i])
        if (a[i] in keep) {print; break}
    }
}' $TMPDIR/sept_ids.txt "$SEPT_GFF" > $TMPDIR/sept_micfig.gff

bedtools genomecov -bga -split -ibam "$SEPT_BAM"/"$sample"_sept_dedup.bam \
    | awk '$4 < 1' \
    | bedtools intersect -a - -b $TMPDIR/sept_genes.bed -u > $TMPDIR/"$sample"_sept_lowcov.bed

bcftools consensus -f "$SEPT" -s "$sample" -I \
    --mask $TMPDIR/"$sample"_sept_lowcov.bed --mask-with N \
    "$SEPT_VCF" > $TMPDIR/"$sample"_sept_consensus.fasta

#the sept (transdecoder) gff has CDS rows so use -x
gffread \
    -x $TMPDIR/"$sample"_sept_CDS.fasta \
    -g $TMPDIR/"$sample"_sept_consensus.fasta \
    $TMPDIR/sept_micfig.gff

awk -v s="$sample" 'NR==FNR {gene[$1]=$2; next}
    /^>/ {id=substr($1, 2); print ">"s"|"gene[id]"|"id; next}
    {print}' \
    $TMPDIR/sept_ids.txt $TMPDIR/"$sample"_sept_CDS.fasta \
    > "$WORKDIR"/analysis/gene_fastas/sept/"$sample"_sept_CDS.fasta

rm -f $TMPDIR/"$sample"_sept_consensus.fasta*
rm -f $TMPDIR/"$sample"_sept_CDS.fasta*

#remove this task's scratch folder
rm -rf $TMPDIR
