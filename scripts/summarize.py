#!/usr/bin/env python3
"""Collect the main results of every sample into one table (summary.tsv)."""
import csv
import json
import os
import sys


def tsv_rows(path):
    if not os.path.isfile(path):
        return None
    with open(path, newline="") as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def summarize(root, sample):
    base = os.path.join(root, sample)
    path = lambda *parts: os.path.join(base, *parts)
    done = lambda name: os.path.isfile(path(".done", name))
    row = {"sample": sample}

    if done("trim"):
        with open(path("1_reads", "fastp.json")) as handle:
            summary = json.load(handle)["summary"]
        row["raw_reads"] = summary["before_filtering"]["total_reads"]
        row["clean_reads"] = summary["after_filtering"]["total_reads"]
        row["clean_Q30_pct"] = round(100 * summary["after_filtering"]["q30_rate"], 2)

    if done("quast"):
        with open(path("3_quality", "quast", "report.tsv")) as handle:
            quast = dict(line.rstrip("\n").split("\t")[:2] for line in handle)
        row["contigs"] = quast.get("# contigs")
        row["genome_size_bp"] = quast.get("Total length")
        row["largest_contig_bp"] = quast.get("Largest contig")
        row["N50_bp"] = quast.get("N50")
        row["GC_pct"] = quast.get("GC (%)")

    if done("coverage"):
        contigs = tsv_rows(path("3_quality", "coverage.tsv"))
        length = sum(int(c["endpos"]) for c in contigs)
        depth = sum(int(c["endpos"]) * float(c["meandepth"]) for c in contigs)
        row["mean_depth_x"] = round(depth / length, 1) if length else None

    if done("checkm2"):
        report = tsv_rows(path("3_quality", "checkm2", "quality_report.tsv"))
        if report:
            row["completeness_pct"] = report[0]["Completeness"]
            row["contamination_pct"] = report[0]["Contamination"]

    if done("annotation"):
        with open(path("4_annotation", sample + ".txt")) as handle:
            stats = dict(line.rstrip("\n").split(": ", 1) for line in handle if ": " in line)
        # Bakta writes the plural names: CDSs, rRNAs, tRNAs
        for key in ("CDS", "rRNA", "tRNA"):
            row[key] = stats.get(key + "s", 0)

    if done("rrna"):
        with open(path("5_identification", "16S.fasta")) as handle:
            row["16S_sequences"] = sum(line.startswith(">") for line in handle)

    if done("screening"):
        for db, column in (("card", "AMR_genes_CARD"), ("vfdb", "virulence_genes_VFDB"),
                           ("plasmidfinder", "plasmid_replicons")):
            hits = tsv_rows(path("6_screening", db + ".tsv")) or []
            row[column] = ";".join(sorted({h["GENE"] for h in hits})) or "none"
        with open(path("6_screening", "mlst.tsv")) as handle:
            fields = handle.readline().rstrip("\n").split("\t")
        if len(fields) >= 3:
            row["MLST_scheme"], row["ST"] = fields[1], fields[2]

    if done("pgpr"):
        hits = tsv_rows(path("6_screening", "pgpr_candidates.tsv")) or []
        row["PGPR_candidate_categories"] = ";".join(sorted({h["category"] for h in hits})) or "none"

    flags = []
    if not done("pgpr"):
        flags.append("INCOMPLETE_RUN")
    if row.get("mean_depth_x") is not None and row["mean_depth_x"] < 30:
        flags.append("LOW_DEPTH")
    if row.get("completeness_pct") and float(row["completeness_pct"]) < 90:
        flags.append("LOW_COMPLETENESS")
    if row.get("contamination_pct") and float(row["contamination_pct"]) > 5:
        flags.append("CONTAMINATION")
    row["warnings"] = ";".join(flags) or "none"
    return row


COLUMNS = [
    "sample", "warnings", "raw_reads", "clean_reads", "clean_Q30_pct", "mean_depth_x",
    "contigs", "genome_size_bp", "largest_contig_bp", "N50_bp", "GC_pct",
    "completeness_pct", "contamination_pct", "CDS", "rRNA", "tRNA", "16S_sequences",
    "MLST_scheme", "ST", "AMR_genes_CARD", "virulence_genes_VFDB", "plasmid_replicons",
    "PGPR_candidate_categories",
]


def main(root, samples):
    with open(os.path.join(root, "summary.tsv"), "w", newline="") as handle:
        writer = csv.DictWriter(handle, COLUMNS, delimiter="\t", restval="NA", lineterminator="\n")
        writer.writeheader()
        for sample in samples:
            row = summarize(root, sample)
            writer.writerow({k: v for k, v in row.items() if v is not None})


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
