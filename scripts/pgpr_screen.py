#!/usr/bin/env python3
"""List candidate plant growth-promoting genes from a Prokka annotation table.

This is a name/product text search. Hits are candidates only and must be
confirmed (BLAST, gene-cluster context, laboratory assays).
"""
import csv
import re
import sys

# category: (regex on gene name, regex on product)
RULES = {
    "Nitrogen fixation": (r"^nif[HDKENB]", r"nitrogenase (iron|molybdenum)"),
    "Phosphate solubilisation": (r"^(pqq[A-F]|gcd|phy[ACL]?|phoD)(_\d+)?$", r"phytase|pyrroloquinoline.quinone biosynthesis"),
    "IAA (auxin) related": (r"^(ipdC|iaaM|iaaH)(_\d+)?$", r"indole-?3-pyruvate decarboxylase|tryptophan 2-monooxygenase"),
    "ACC deaminase": (r"^acdS(_\d+)?$", r"1-aminocyclopropane-1-carboxylate deaminase"),
    "Siderophore": (r"^(ent[A-F]|dhb[A-CEF]|iuc[A-D]|pvd[A-Z])(_\d+)?$", r"siderophore (bio)?synthe|pyoverdine (bio)?synthe|bacillibactin|enterobactin synth"),
    "Volatiles (acetoin/butanediol)": (r"^(als[DS]|bud[ABC]|bdhA)(_\d+)?$", r"acetolactate decarboxylase|butanediol dehydrogenase"),
    "Chitinase / glucanase": (r"^(chi[ACD]|bglS)(_\d+)?$", r"chitinase|beta-1,3-glucanase"),
}


def main(table, out):
    with open(table, newline="") as handle:
        rows = list(csv.DictReader(handle, delimiter="\t"))
    with open(out, "w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(["category", "locus_tag", "gene", "product"])
        for category, (gene_re, product_re) in RULES.items():
            for row in rows:
                if row.get("ftype") != "CDS":
                    continue
                gene = row.get("gene") or ""
                product = row.get("product") or ""
                if re.search(gene_re, gene) or re.search(product_re, product, re.I):
                    writer.writerow([category, row["locus_tag"], gene, product])


if __name__ == "__main__":
    main(*sys.argv[1:3])
