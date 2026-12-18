#!/bin/bash

#SBATCH --time=01:00:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=12G
#SBATCH -J "protein sequences"   # job name
#SBATCH -o logs/protein_seq_%a.out
#SBATCH -e logs/protein_seq_%a.err

#stop if any step fails
set -eo pipefail

#assign working directory
WORKDIR=$1

#load modules
module load miniforge3
eval "$(conda shell.bash hook)"
mamba activate dge_environment

#get marm sample fasta
mapfile -t SAMPLES < <(ls $WORKDIR/analysis/gene_fastas/marm/*_CDS.fasta)
sample="${SAMPLES[$SLURM_ARRAY_TASK_ID]}"
sample_name=$(basename "$sample" | cut -d "_" -f "1,2")

#convert sample sequence to protein sequence
seqkit translate "$sample" > $WORKDIR/analysis/gene_fastas/marm/"$sample_name"_protein.faa

#repeat but with sept fasta
mapfile -t SAMPLES < <(ls $WORKDIR/analysis/gene_fastas/sept/*_CDS.fasta)
sample="${SAMPLES[$SLURM_ARRAY_TASK_ID]}"
sample_name=$(basename "$sample" | cut -d "_" -f "1,2")

#convert sample sequence to protein sequence
seqkit translate "$sample" > $WORKDIR/analysis/gene_fastas/sept/"$sample_name"_protein.faa