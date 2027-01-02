# Compares the versions-only exports from the 4 platforms, used by .github/workflows/multi_build.yml
# Fails if a package in the recipe is missing, or is not the version the recipe asked for
import csv
import os
import re
import sys

PLATFORMS = ["linux-64", "linux-aarch64", "osx-64", "osx-arm64"]
SOURCES = {"r-package": "CRAN", "package-r": "CRAN", "bioc-package": "Bioconductor", "package-bioc": "Bioconductor", "r-github": "GitHub", "pip": "pip"}
CONDA_PREFIXES = {"r-conda": "r-", "conda-r": "r-", "bioc-conda": "bioconductor-", "conda-bioc": "bioconductor-"}


def main(recipe, exports, out):
    wanted = read_cbl(recipe)
    found = {}
    for p in PLATFORMS:
        path = exports.replace("PLATFORM", p)
        found[p] = read_cbl(path) if os.path.exists(path) else {}
    no_export = [p for p in PLATFORMS if not found[p]]
    if no_export:
        stop_early(no_export, exports, out)

    recipe_rows = []
    for key, version in wanted.items():
        got = [found[p].get(key, "") for p in PLATFORMS]
        recipe_rows.append(list(key) + [version or "any"] + got + [recipe_result(version, got)])

    other_rows = []
    for key in sorted(set(k for p in PLATFORMS for k in found[p]) - set(wanted)):
        got = [found[p].get(key, "") for p in PLATFORMS]
        other_rows.append(list(key) + [""] + got + [other_result(got)])

    failed = [r for r in recipe_rows if r[-1].startswith("FAILED")]
    header = ["Source", "Package", "Recipe"] + PLATFORMS + ["Result"]
    write_markdown(out + ".md", header, recipe_rows, other_rows)
    write_csv(out + ".csv", header, recipe_rows + other_rows)
    print(open(out + ".md").read())
    if failed:
        print("FAILED: recipe packages wrong:", [r[1] for r in failed])
        sys.exit(1)


# without every export there is nothing to compare, so only say which builds to look at
def stop_early(no_export, exports, out):
    with open(out + ".md", "w") as f:
        f.write("## One recipe on four platforms\n\n**FAILED: the versions were not compared**\n\n")
        for p in no_export:
            # a build that started always saves its folder, even if it failed
            if os.path.isdir(os.path.dirname(exports.replace("PLATFORM", p))):
                f.write("- " + p + ": the build made no export, see the log of its conda job\n")
            else:
                f.write("- " + p + ": the build did not run or was stopped, so re-run the failed jobs\n")
    print(open(out + ".md").read())
    sys.exit(1)


def read_cbl(path):
    packages = {}
    section = ""
    for line in open(path):
        line = line.split("#")[0].strip()
        if line.endswith(":") and not line.startswith("-"):
            section = line[:-1]
        elif line.startswith("-") and section not in ["coble", "channels", "flags", "bash", "validate", "comments"]:
            entry = line[1:].strip()
            if section == "r-github":
                # owner/repo@commit, the commit is compared as the version
                name, _, version = entry.partition("@")
            else:
                name, _, version = entry.split("@")[0].partition("=")
            # the same tool has the platform in its name, eg gcc_impl_linux-64
            name = re.sub("_(" + "|".join(PLATFORMS) + ")$", "", name.split("/")[-1])
            name = CONDA_PREFIXES.get(section, "") + name
            packages[(SOURCES.get(section, "conda"), name)] = version.lstrip("=")
    return packages


def recipe_result(version, got):
    if "" in got:
        return "FAILED: missing"
    if version and not all(g == version or g.startswith(version + ".") for g in got):
        return "FAILED: not the recipe version"
    return "same" if len(set(got)) == 1 else "matches recipe, versions differ"


def other_result(got):
    if "" in got:
        return "not on every platform"
    return "same" if len(set(got)) == 1 else "versions differ"


def write_markdown(path, header, recipe_rows, other_rows):
    same = [r for r in other_rows if r[-1] == "same"]
    differ = [r for r in other_rows if r[-1] == "versions differ"]
    partial = [r for r in other_rows if r[-1] == "not on every platform"]
    with open(path, "w") as f:
        f.write("## One recipe on four platforms\n\n")
        f.write("### Packages in the recipe\n\n" + table(header, recipe_rows))
        f.write("\n### Packages brought in as dependencies\n\n")
        f.write(table(["", "Packages"], [
            ["Same version on every platform", str(len(same))],
            ["On every platform, versions differ", str(len(differ))],
            ["Not needed on every platform", str(len(partial))]]))
        for title, rows in [["Versions differ", differ], ["Not needed on every platform", partial], ["Same version", same]]:
            if rows:
                f.write("\n<details><summary>" + title + "</summary>\n\n" + table(header, rows) + "\n</details>\n")


def table(header, rows):
    lines = [header, ["---"] * len(header)] + rows
    return "".join("| " + " | ".join(short(c) or "-" for c in line) + " |\n" for line in lines)


# the first 7 characters of a commit, the csv has all of it
def short(text):
    return text[:7] if re.fullmatch("[0-9a-f]{40}", text) else text


def write_csv(path, header, rows):
    with open(path, "w", newline="") as f:
        csv.writer(f).writerows([header] + rows)


############################################################
# Command line
# python3 compare_platforms.py RECIPE EXPORTS OUT
# EXPORTS is the path to an export, with PLATFORM in place of the platform
############################################################
if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
