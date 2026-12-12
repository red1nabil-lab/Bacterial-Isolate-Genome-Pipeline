#!/usr/bin/env python3
"""List candidate plant growth-promoting genes from a Bakta annotation table (<sample>.tsv).

This is a name/product text search. Hits are candidates only and must be
confirmed (BLAST, gene-cluster context, laboratory assays).
"""
import csv
import re
import sys

# category: (regex on gene name, regex on product, regex on product that EXCLUDES a hit)
# Exporters, importers, receptors and esterases of a pathway are not its synthesis genes.
NOT_SYNTHESIS = r"export|transport|permease|receptor|uptake|esterase|binding protein|efflux|regulator|repressor"
RULES = {
    "Nitrogen fixation": (r"^nif[HDKENB]$", r"nitrogenase (iron|molybdenum)", NOT_SYNTHESIS),
    # pqqD alone is also found in lasso-peptide clusters, so it is not counted
    "Phosphate solubilisation": (r"^(pqq[BCEF]|gcd|phy[ACL]?|phoD)$",
                                 r"phytase|pyrroloquinoline.quinone (biosynthesis|synthase)|PqqC|PqqE|"
                                 r"quinoprotein glucose dehydrogenase|alkaline phosphatase D",
                                 NOT_SYNTHESIS),
    "IAA (auxin) related": (r"^(ipdC|iaaM|iaaH)$",
                            r"indole-?3-pyruvate decarboxylase|tryptophan 2-monooxygenase", NOT_SYNTHESIS),
    "ACC deaminase": (r"^acdS$", r"1-aminocyclopropane-1-carboxylate deaminase", NOT_SYNTHESIS),
    # menF (vitamin K2) and pncA (NAD recycling) also carry "isochorismate" names, so only
    # genes and products that are named for a siderophore pathway are counted
    "Siderophore": (r"^(ent[A-F]|dhb[A-CEF]|iuc[A-D]|asb[A-F]|pvd[A-Z]|sbn[A-I]|vib[A-F])$",
                    r"(siderophore|bacillibactin|enterobactin|aerobactin|pyoverdine|achromobactin|"
                    r"staphyloferrin|vibrioferrin|petrobactin).*(synth|ligase|biosynthesis)|"
                    r"\bDhb[A-F]\b|2,3-dihydroxybenzoate[- ](adenylase|AMP ligase)",
                    NOT_SYNTHESIS + r"|pvdR|pvdT|ymfD"),
    # bdhA alone is not used: the same symbol is given to D-beta-hydroxybutyrate dehydrogenase
    "Volatiles (acetoin/butanediol)": (r"^(alsS|alsD|bud[ABC])$",
                                       r"acetolactate decarboxylase|butanediol dehydrogenase|diacetyl reductase",
                                       NOT_SYNTHESIS + r"|hydroxybutyrate"),
    "Chitinase / glucanase": (r"^(chi[ACD]|bglS)$", r"chitinase|beta-1,3-glucanase", NOT_SYNTHESIS),
}


def read_bakta(table):
    """Bakta tables start with comment lines; the column names are on the '#Sequence Id' line."""
    header, rows = None, []
    with open(table, newline="") as handle:
        for line in handle:
            fields = line.rstrip("\n").split("\t")
            if line.startswith("#Sequence Id"):
                header = [f.lstrip("#") for f in fields]
            elif not line.startswith("#") and header:
                rows.append(dict(zip(header, fields)))
    if header is None:
        raise SystemExit(f"not a Bakta table (no '#Sequence Id' line): {table}")
    return rows


def main(table, out):
    rows = read_bakta(table)
    with open(out, "w", newline="") as handle:
        writer = csv.writer(handle, delimiter="\t", lineterminator="\n")
        writer.writerow(["category", "locus_tag", "gene", "product"])
        for category, (gene_re, product_re, exclude_re) in RULES.items():
            for row in rows:
                if row.get("Type") != "cds":
                    continue
                gene = row.get("Gene") or ""
                product = row.get("Product") or ""
                if re.search(exclude_re, product, re.I) or re.search(exclude_re, gene):
                    continue
                if re.search(gene_re, gene) or re.search(product_re, product, re.I):
                    writer.writerow([category, row["Locus Tag"], gene, product])


if __name__ == "__main__":
    main(*sys.argv[1:3])
