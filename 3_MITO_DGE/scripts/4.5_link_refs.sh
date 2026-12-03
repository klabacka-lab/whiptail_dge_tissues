#!/bin/bash

#SBATCH --time=12:00:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=16
#SBATCH --mem=96G
#SBATCH -J "link_refs"   # job name
#SBATCH -o logs/link_refs.out
#SBATCH -e logs/link_refs.err

#stop if any step fails
set -eo pipefail

#load relevent modules
module load miniforge3
mamba activate dge_environment

#setup variables
WORKDIR=$1
MARM=$WORKDIR/references/AspMarm/AspMarm.fasta
SEPT=$WORKDIR/references/AspSept/AspSept.fasta
SEPT_VCF=$WORKDIR/variants/sept/merged_output.vcf.gz
mkdir -p $WORKDIR/references/ref_link

#transanno wants NEW fasta first, then ORIGINAL, so this chain maps sept -> marm
#-K 2g loads all the sept scaffolds in one batch so every thread gets one to align
#(default 500M only held 3 scaffolds at a time, so most cpus sat idle)
minimap2 -cx asm5 --cs -t $SLURM_CPUS_PER_TASK -K 2g \
    -o $WORKDIR/references/ref_link/sept_to_marm.paf \
    $MARM \
    $SEPT

transanno minimap2chain \
    $WORKDIR/references/ref_link/sept_to_marm.paf \
    --output $WORKDIR/references/ref_link/sept_to_marm.chain

mamba activate crossmap
#lift the merged sept snps onto marm positions
#--ref-consistent keeps only sites where marm has the same ref base as sept, so the
#genotypes still mean the same thing. the rest go to sept_in_marm.vcf.unmap
CrossMap vcf --ref-consistent \
    $WORKDIR/references/ref_link/sept_to_marm.chain \
    $SEPT_VCF \
    $MARM \
    $WORKDIR/references/ref_link/sept_in_marm.vcf

#sort, compress and index the lifted vcf
mamba activate bcftools
bcftools sort -Oz -o $WORKDIR/references/ref_link/sept_in_marm.vcf.gz \
    $WORKDIR/references/ref_link/sept_in_marm.vcf
bcftools index -f -t $WORKDIR/references/ref_link/sept_in_marm.vcf.gz
rm -f $WORKDIR/references/ref_link/sept_in_marm.vcf