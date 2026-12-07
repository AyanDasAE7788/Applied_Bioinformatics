#!/usr/bin/env Rscript

# ============================================================
# Week 14: RNA-seq visualization
# PCA, expression heatmaps, scree plot and replicate assessment
# ============================================================

suppressPackageStartupMessages({
    library(DESeq2)
    library(ggplot2)
    library(ggrepel)
    library(pheatmap)
})

args <- commandArgs(trailingOnly = TRUE)

design_file <- if (length(args) >= 1) args[1] else "data/design.csv"
count_file  <- if (length(args) >= 2) args[2] else "data/count-matrix.csv"
de_file     <- if (length(args) >= 3) args[3] else "results/baseline/edger.csv"

dir.create("images", showWarnings = FALSE)
dir.create("results", showWarnings = FALSE)

# ------------------------------------------------------------
# 1. Read and validate input data
# ------------------------------------------------------------

design <- read.csv(
    design_file,
    stringsAsFactors = FALSE,
    check.names = FALSE
)

raw <- read.csv(
    count_file,
    stringsAsFactors = FALSE,
    check.names = FALSE
)

stopifnot(
    all(c("sample", "group", "color") %in% names(design)),
    all(c("id", "name") %in% names(raw)),
    !anyDuplicated(design$sample),
    !anyDuplicated(raw$id),
    all(design$sample %in% names(raw)),
    !anyNA(design$group)
)

samples <- design$sample

counts <- as.matrix(raw[, samples, drop = FALSE])

stopifnot(
    is.numeric(counts),
    all(is.finite(counts)),
    all(counts >= 0),
    all(counts == round(counts))
)

rownames(counts) <- raw$id

storage.mode(counts) <- "integer"

metadata <- data.frame(
    group = factor(
        design$group,
        levels = unique(design$group)
    ),
    row.names = samples
)

group_colors <- setNames(
    design$color[!duplicated(design$group)],
    design$group[!duplicated(design$group)]
)

cat("Total genes:", nrow(counts), "\n")
cat("Total samples:", ncol(counts), "\n")

print(table(metadata$group))

# ------------------------------------------------------------
# 2. Library-size assessment
# ------------------------------------------------------------

library_summary <- data.frame(
    sample = samples,
    group = design$group,
    total_counts = colSums(counts)
)

write.csv(
    library_summary,
    "results/library_sizes.csv",
    row.names = FALSE
)

cat("\nLibrary sizes:\n")
print(library_summary, row.names = FALSE)

# ------------------------------------------------------------
# 3. Filter low-count genes
# ------------------------------------------------------------

min_samples <- min(table(metadata$group))

keep <- rowSums(counts >= 10) >= min_samples

filtered <- counts[keep, , drop = FALSE]

cat("\nGenes retained:", nrow(filtered), "\n")

# ------------------------------------------------------------
# 4. Variance-stabilizing transformation
# ------------------------------------------------------------

dds <- DESeqDataSetFromMatrix(
    countData = filtered,
    colData = metadata,
    design = ~ group
)

vsd <- varianceStabilizingTransformation(
    dds,
    blind = TRUE
)

vmat <- assay(vsd)

# Remove genes with zero variance
variances <- apply(vmat, 1, var)

vmat <- vmat[
    is.finite(variances) & variances > 0,
    ,
    drop = FALSE
]

# ------------------------------------------------------------
# 5. Improved PCA function
# ------------------------------------------------------------

make_pca <- function(mat, prefix, title, ntop = 500) {

    stopifnot(nrow(mat) >= 2)

    vars <- apply(mat, 1, var)

    selected <- head(
        order(vars, decreasing = TRUE),
        min(ntop, nrow(mat))
    )

    pca <- prcomp(
        t(mat[selected, , drop = FALSE]),
        center = TRUE,
        scale. = FALSE
    )

    explained <- 100 * pca$sdev^2 /
        sum(pca$sdev^2)

    scores <- data.frame(
        sample = rownames(pca$x),
        group = metadata[rownames(pca$x), "group"],
        PC1 = pca$x[, 1],
        PC2 = pca$x[, 2]
    )

    plot <- ggplot(
        scores,
        aes(
            x = PC1,
            y = PC2,
            color = group,
            shape = group
        )
    ) +
        geom_hline(
            yintercept = 0,
            linetype = "dashed",
            color = "grey80"
        ) +
        geom_vline(
            xintercept = 0,
            linetype = "dashed",
            color = "grey80"
        ) +
        geom_point(size = 4) +
        geom_text_repel(
            aes(label = sample),
            size = 4,
            seed = 14,
            show.legend = FALSE,
            max.overlaps = Inf
        ) +
        scale_color_manual(values = group_colors) +
        labs(
            title = title,
            subtitle = paste(
                length(selected),
                "most variable genes"
            ),
            x = sprintf(
                "PC1 (%.1f%% variance)",
                explained[1]
            ),
            y = sprintf(
                "PC2 (%.1f%% variance)",
                explained[2]
            ),
            color = "Group",
            shape = "Group"
        ) +
        coord_equal() +
        theme_bw(base_size = 13) +
        theme(
            plot.title = element_text(face = "bold"),
            legend.position = "bottom"
        )

    ggsave(
        paste0("images/", prefix, ".png"),
        plot,
        width = 8,
        height = 6,
        dpi = 300,
        bg = "white"
    )

    write.csv(
        scores,
        paste0("results/", prefix, "_scores.csv"),
        row.names = FALSE
    )

    variance_table <- data.frame(
        PC = paste0("PC", seq_along(explained)),
        variance_percent = explained,
        cumulative_percent = cumsum(explained)
    )

    write.csv(
        variance_table,
        paste0("results/", prefix, "_variance.csv"),
        row.names = FALSE
    )

    cat("\n", title, "\n", sep = "")
    cat("Genes used:", length(selected), "\n")
    cat("PC1:", round(explained[1], 2), "%\n")
    cat("PC2:", round(explained[2], 2), "%\n")

    list(
        pca = pca,
        explained = explained,
        scores = scores
    )
}

# ------------------------------------------------------------
# 6. PCA using genes selected without DE results
# ------------------------------------------------------------

pca_full <- make_pca(
    vmat,
    "PCA_full",
    "MRSA RNA-seq: PCA of NT and NaP"
)

# ------------------------------------------------------------
# 7. Select differentially expressed genes
# ------------------------------------------------------------

de <- read.csv(
    de_file,
    stringsAsFactors = FALSE,
    check.names = FALSE
)

stopifnot(all(c("id", "FDR") %in% names(de)))

de_ids <- unique(
    de$id[!is.na(de$FDR) & de$FDR < 0.05]
)

de_ids <- intersect(
    de_ids,
    rownames(vmat)
)

de_mat <- vmat[de_ids, , drop = FALSE]

cat("\nDE genes available for plotting:", nrow(de_mat), "\n")

stopifnot(nrow(de_mat) >= 2)

# ------------------------------------------------------------
# 8. PCA using differentially expressed genes
# ------------------------------------------------------------

pca_de <- make_pca(
    de_mat,
    "PCA_DE",
    "MRSA RNA-seq: PCA of DE genes"
)

# ------------------------------------------------------------
# 9. Scree plot
# ------------------------------------------------------------

n_components <- ncol(counts) - 1

scree <- data.frame(
    PC = factor(
        paste0("PC", seq_len(n_components)),
        levels = paste0("PC", seq_len(n_components))
    ),
    variance = pca_full$explained[seq_len(n_components)]
)

scree_plot <- ggplot(
    scree,
    aes(x = PC, y = variance)
) +
    geom_col(fill = "#005B8E", width = 0.65) +
    geom_text(
        aes(label = sprintf("%.1f%%", variance)),
        vjust = -0.5
    ) +
    geom_hline(
        yintercept = 100 / n_components,
        color = "#AA4B00",
        linetype = "dashed"
    ) +
    scale_y_continuous(
        expand = expansion(mult = c(0, 0.12))
    ) +
    labs(
        title = "PCA explained variance",
        subtitle = "Dashed line: equal-variance reference (20%)",
        x = "Principal component",
        y = "Explained variance (%)"
    ) +
    theme_bw(base_size = 13)

ggsave(
    "images/scree_plot.png",
    scree_plot,
    width = 8,
    height = 5,
    dpi = 300,
    bg = "white"
)

# ------------------------------------------------------------
# 10. Heatmap settings
# ------------------------------------------------------------

annotation <- data.frame(
    Group = metadata$group,
    row.names = samples
)

annotation_colors <- list(
    Group = group_colors
)

heat_colors <- colorRampPalette(
    c("#2166AC", "white", "#B2182B")
)(100)

heat_breaks <- seq(-2, 2, length.out = 101)

gene_names <- setNames(
    raw$name,
    raw$id
)

make_heatmap <- function(
    mat,
    output,
    title,
    show_names = FALSE,
    height = 8
) {

    # Row-wise Z-score transformation
    z <- t(scale(t(mat)))

    stopifnot(all(is.finite(z)))

    if (show_names) {

        labels <- gene_names[rownames(z)]

        missing <- is.na(labels) | labels == ""

        labels[missing] <- rownames(z)[missing]

        rownames(z) <- make.unique(labels)
    }

    pheatmap(
        z,
        color = heat_colors,
        breaks = heat_breaks,
        annotation_col = annotation,
        annotation_colors = annotation_colors,
        clustering_distance_rows = "euclidean",
        clustering_distance_cols = "euclidean",
        clustering_method = "complete",
        show_rownames = show_names,
        show_colnames = TRUE,
        border_color = NA,
        fontsize = 11,
        fontsize_row = 8,
        main = title,
        filename = output,
        width = 8,
        height = height
    )
}

# ------------------------------------------------------------
# 11. Heatmap of all eligible DE genes
# ------------------------------------------------------------

make_heatmap(
    de_mat,
    "images/heatmap_DE.png",
    paste("Differentially expressed genes:", nrow(de_mat))
)

# ------------------------------------------------------------
# 12. Heatmap of top 50 variable genes
# ------------------------------------------------------------

vars <- apply(vmat, 1, var)

top50 <- head(
    order(vars, decreasing = TRUE),
    50
)

top50_mat <- vmat[top50, , drop = FALSE]

make_heatmap(
    top50_mat,
    "images/heatmap_top50.png",
    "Top 50 most variable genes",
    show_names = TRUE,
    height = 11
)

write.csv(
    data.frame(
        id = rownames(top50_mat),
        name = gene_names[rownames(top50_mat)],
        variance = vars[top50]
    ),
    "results/top50_variable_genes.csv",
    row.names = FALSE
)

# ------------------------------------------------------------
# 13. Sample-to-sample correlation heatmap
# ------------------------------------------------------------

cor_matrix <- cor(
    vmat,
    method = "pearson"
)

write.csv(
    cor_matrix,
    "results/sample_correlations.csv"
)

pheatmap(
    cor_matrix,
    annotation_col = annotation,
    annotation_row = annotation,
    annotation_colors = annotation_colors,
    color = colorRampPalette(
        c("#F7FBFF", "#08306B")
    )(100),
    breaks = seq(
        min(cor_matrix),
        1,
        length.out = 101
    ),
    display_numbers = TRUE,
    number_format = "%.3f",
    clustering_distance_rows = as.dist(1 - cor_matrix),
    clustering_distance_cols = as.dist(1 - cor_matrix),
    border_color = "white",
    main = "Sample-to-sample Pearson correlations",
    filename = "images/sample_correlation_heatmap.png",
    width = 8,
    height = 7
)

# ------------------------------------------------------------
# 14. Quantitative assessment of replicate consistency
# ------------------------------------------------------------

pairs <- combn(samples, 2)

pairwise <- data.frame(
    sample1 = pairs[1, ],
    sample2 = pairs[2, ],
    group1 = design$group[
        match(pairs[1, ], samples)
    ],
    group2 = design$group[
        match(pairs[2, ], samples)
    ],
    correlation = apply(
        pairs,
        2,
        function(x) cor_matrix[x[1], x[2]]
    )
)

pairwise$type <- ifelse(
    pairwise$group1 == pairwise$group2,
    paste0("Within_", pairwise$group1),
    "Between_groups"
)

cor_summary <- do.call(
    rbind,
    lapply(
        split(pairwise$correlation, pairwise$type),
        function(x) {
            data.frame(
                mean = mean(x),
                minimum = min(x),
                maximum = max(x)
            )
        }
    )
)

cor_summary$type <- rownames(cor_summary)

rownames(cor_summary) <- NULL

write.csv(
    pairwise,
    "results/pairwise_correlations.csv",
    row.names = FALSE
)

write.csv(
    cor_summary,
    "results/correlation_summary.csv",
    row.names = FALSE
)

cat("\nSample correlation matrix:\n")
print(round(cor_matrix, 4))

cat("\nReplicate consistency summary:\n")
print(cor_summary, row.names = FALSE)

# ------------------------------------------------------------
# 15. Record software versions
# ------------------------------------------------------------

capture.output(
    sessionInfo(),
    file = "results/session_info.txt"
)

cat("\nAll improved plots generated successfully.\n")

