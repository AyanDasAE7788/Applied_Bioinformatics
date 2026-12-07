SHELL := /bin/bash
.SHELLFLAGS := -eu -o pipefail -c
.RECIPEPREFIX := >
.DELETE_ON_ERROR:
.DEFAULT_GOAL := all

RSCRIPT := Rscript
BASE_URL := https://data.biostarhandbook.com

DESIGN := data/design.csv
COUNTS := data/count-matrix.csv

BASELINE := results/baseline
PDF_DIR := $(BASELINE)/pdf
DE := $(BASELINE)/edger.csv

.PHONY: all download check-tools baseline improved clean

all: check-tools baseline improved

check-tools:
> @command -v curl >/dev/null
> @command -v $(RSCRIPT) >/dev/null
> @$(RSCRIPT) -e 'p <- c("edgeR","DESeq2","ggplot2","ggrepel","pheatmap","ComplexHeatmap","optparse"); stopifnot(all(vapply(p, requireNamespace, logical(1), quietly=TRUE))); cat("All required packages available.\n")'

download: $(DESIGN) $(COUNTS) \
          src/instructor/pca.r \
          src/instructor/heatmap.r \
          src/instructor/edger.r

$(DESIGN):
> mkdir -p $(@D)
> curl -fsSL --retry 3 $(BASE_URL)/data/design.mrsa.2026.csv -o $@.tmp
> mv $@.tmp $@

$(COUNTS):
> mkdir -p $(@D)
> curl -fsSL --retry 3 $(BASE_URL)/data/gene_counts.mrsa.2026.csv -o $@.tmp
> mv $@.tmp $@

src/instructor/%.r:
> mkdir -p $(@D)
> curl -fsSL --retry 3 $(BASE_URL)/rscript/$*.2026.r -o $@.tmp
> mv $@.tmp $@

$(DE): $(DESIGN) $(COUNTS) src/instructor/edger.r
> mkdir -p $(@D)
> $(RSCRIPT) src/instructor/edger.r -d $(DESIGN) -c $(COUNTS) -o $@
> test -s $@

$(PDF_DIR)/pca_full.pdf: $(DESIGN) $(COUNTS) src/instructor/pca.r
> mkdir -p $(@D)
> $(RSCRIPT) src/instructor/pca.r -d $(DESIGN) -c $(COUNTS) -o $@
> test -s $@

$(PDF_DIR)/pca_DE.pdf: $(DESIGN) $(DE) src/instructor/pca.r
> mkdir -p $(@D)
> $(RSCRIPT) src/instructor/pca.r -d $(DESIGN) -c $(DE) -f 0.05 -o $@
> test -s $@

$(PDF_DIR)/heatmap.pdf: $(DESIGN) $(DE) src/instructor/heatmap.r
> mkdir -p $(@D)
> $(RSCRIPT) src/instructor/heatmap.r -d $(DESIGN) -c $(DE) -f 0.05 -o $@
> test -s $@

baseline: $(PDF_DIR)/pca_full.pdf \
          $(PDF_DIR)/pca_DE.pdf \
          $(PDF_DIR)/heatmap.pdf

improved: $(DESIGN) $(COUNTS) $(DE)
> mkdir -p images results
> $(RSCRIPT) src/generate_plots.R $(DESIGN) $(COUNTS) $(DE)

clean:
> rm -rf images results
