#!/bin/bash

#SBATCH --time=00:30:00   # walltime
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --cpus-per-task=1
#SBATCH --mem=4G
#SBATCH -J "gene_beds"   # job name
#SBATCH -o logs/gene_beds.out
#SBATCH -e logs/gene_beds.err

WORKDIR=$1

module load miniforge3

mkdir -p $WORKDIR/references/AspMarm/gene_beds
mkdir -p $WORKDIR/references/AspSept/gene_beds