#!/usr/bin/env bash
# Show what is different between two cbl files, usually two exports
# Exit code: 0 no differences, 1 differences, 2 the files could not be compared

show_help() {
	echo "Usage: coble compare <old.cbl> <new.cbl> [--all] [--output table.md]"
	echo "  --all            List the packages that are the same as well"
	echo "  --output FILE    Save the result as a markdown table"
	echo "  -h,--help        Show this help message and exit"
}

files=()
SHOW_ALL=0
OUTPUT=""
while [[ $# -gt 0 ]]; do
	case "$1" in
		--all) SHOW_ALL=1; shift ;;
		--output)
			if [[ -z "$2" ]]; then
				echo "[coble-compare] --output needs a file name" >&2
				exit 2
			fi
			OUTPUT="$2"; shift; shift ;;
		-h|--help) show_help; exit 0 ;;
		-*) echo "[coble-compare] Unknown option: $1" >&2; show_help; exit 2 ;;
		*) files+=("$1"); shift ;;
	esac
done

if [[ ${#files[@]} -ne 2 ]]; then
	echo "[coble-compare] Two cbl files are needed, ${#files[@]} given" >&2
	show_help
	exit 2
fi
OLD="${files[0]}"
NEW="${files[1]}"
for file in "$OLD" "$NEW"; do
	if [[ ! -f "$file" ]]; then
		echo "[coble-compare] File not found: $file" >&2
		exit 2
	elif ! grep -qE '^[[:space:]]*(languages|conda|r-conda|conda-r|bioc-conda|conda-bioc|r-package|package-r|bioc-package|package-bioc|r-github|github-r|r-url|r-version|pip|find|bash):' "$file"; then
		echo "[coble-compare] No packages found, is this a cbl file? $file" >&2
		exit 2
	elif [[ -n "$OUTPUT" && "$OUTPUT" -ef "$file" ]]; then
		echo "[coble-compare] --output would overwrite $file" >&2
		exit 2
	fi
done

# Writes one line for each package, setting, package listed twice or problem in an environment: type, name, source, old, new, result
rows=$(awk '
	BEGIN { OFS = "\t" }

	# R packages have the same key from conda, CRAN, Bioconductor or GitHub
	function r_key(name) {
		name = tolower(name)
		sub(/^(r-|bioconductor-)/, "", name)
		return "r:" name
	}
	function pip_key(name) {
		name = tolower(name)
		gsub(/[-_.]+/, "-", name)
		return "other:" name
	}
	function add(key, name, source, version, build, sha, channel,    id) {
		id = source SUBSEP key
		if (!((f, id) in names)) ids[f, ++count[f]] = id
		keys[id] = key
		names[f, id] = name
		sources[id] = source
		versions[f, id] = version
		builds[f, id] = build
		shas[f, id] = sha
		channels[f, id] = channel
		if (build != "") has_build[f] = 1
		if (sha != "") has_sha[f] = 1
	}
	function add_conda(entry, prefix,    name, rest, channel, sha, parts, key) {
		gsub(/["\047]/, "", entry)
		if (match(entry, /[ \t]+sha256=[0-9a-f]+/)) {
			sha = substr(entry, RSTART, RLENGTH)
			sub(/.*=/, "", sha)
			entry = substr(entry, 1, RSTART - 1)
		}
		if (match(entry, /@/)) {
			channel = substr(entry, RSTART + 1)
			entry = substr(entry, 1, RSTART - 1)
		}
		if (match(entry, /::/)) {
			channel = substr(entry, 1, RSTART - 1)
			entry = substr(entry, RSTART + 2)
		}
		gsub(/[ \t]/, "", entry)
		match(entry, /^[A-Za-z0-9_.-]+/)
		name = substr(entry, 1, RLENGTH)
		rest = substr(entry, RLENGTH + 1)
		parts[1] = rest
		if (rest ~ /^=/) {
			sub(/^=+/, "", rest)
			split(rest, parts, "=")
		}
		if (prefix != "" && index(name, prefix) != 1) name = prefix name
		# the same tool has the platform in its name, eg gcc_impl_linux-64
		key = tolower(name)
		sub(/_(linux|osx|win)-(64|aarch64|arm64|ppc64le)$/, "", key)
		key = (name ~ /^(r-|bioconductor-)/ && name != "r-base") ? r_key(key) : "other:" key
		add(key, name, "conda", parts[1], parts[2], sha, channel)
	}
	function add_r(entry, source,    name, version, place) {
		if (match(entry, /@/)) {
			place = substr(entry, RSTART + 1)
			entry = substr(entry, 1, RSTART - 1)
			if (tolower(place) ~ /^r-forge/) source = "R-Forge"
		}
		name = entry
		if (match(entry, /=/)) {
			name = substr(entry, 1, RSTART - 1)
			version = substr(entry, RSTART)
			sub(/^=+/, "", version)
		}
		add(r_key(name), name, source, version)
	}
	function add_github(entry,    version, parts, n) {
		if (match(entry, /@/)) {
			version = substr(entry, RSTART + 1)
			entry = substr(entry, 1, RSTART - 1)
			# only a full commit hash is a version, anything else is a subfolder
			if (length(version) != 40 || version ~ /[^0-9a-f]/) {
				entry = entry "/" version
				version = ""
			}
		}
		n = split(entry, parts, "/")
		if (n == 2) add(r_key(parts[2]), entry, "GitHub", version)
		else add("r:" tolower(entry), entry, "GitHub", version)
	}
	function add_url(entry, source,    name, version, parts, n) {
		sub(/[@ ].*/, "", entry)
		n = split(entry, parts, "/")
		name = parts[n]
		sub(/\.(tar\.gz|tar\.bz2|tgz|zip)$/, "", name)
		if (entry ~ /github\.com\/.*\/archive\//) {
			version = name
			name = parts[5]
		} else if (match(name, /_[0-9]/)) {
			version = substr(name, RSTART + 1)
			name = substr(name, 1, RSTART - 1)
		}
		add(r_key(name), name, source, version)
	}
	function add_pip(entry,    name, version, parts, n) {
		gsub(/["\047]/, "", entry)
		if (entry ~ /^[A-Za-z0-9_.-]+(\[[^]]*\])? *@ /) {
			name = entry
			sub(/[ \[@].*/, "", name)
			sub(/^[^@]*@ */, "", entry)
		}
		sub(/ .*/, "", entry)
		if (entry ~ /^(git\+|https?:)/) {
			sub(/#.*/, "", entry)
			if (entry ~ /^git\+/) {
				n = split(entry, parts, "/")
				version = parts[n]
				if (sub(/^[^@]*@/, "", version)) entry = substr(entry, 1, length(entry) - length(version) - 1)
				else version = ""
				# a branch can have a slash in its name
				if (match(entry, /\.git@/)) {
					version = substr(entry, RSTART + 5) (version == "" ? "" : "@" version)
					entry = substr(entry, 1, RSTART + 3)
				}
			}
			n = split(entry, parts, "/")
			if (name == "") name = parts[n]
			sub(/\.git$/, "", name)
			if (entry ~ /\.(whl|tar\.gz|zip)$/) {
				version = parts[n]
				sub(/\.(whl|tar\.gz|zip)$/, "", version)
				if (match(version, /-[0-9]/)) {
					if (name == parts[n]) name = substr(version, 1, RSTART - 1)
					version = substr(version, RSTART + 1)
					if (entry ~ /\.whl$/) sub(/-.*/, "", version)
				}
			}
		} else {
			match(entry, /^[A-Za-z0-9_.-]+/)
			name = substr(entry, 1, RLENGTH)
			version = substr(entry, RLENGTH + 1)
			sub(/^\[[^]]*\]/, "", version)
			sub(/^==+/, "", version)
		}
		add(pip_key(name), name, "pip", version)
	}
	function short(version) {
		return (length(version) == 40 && version !~ /[^0-9a-f]/) ? substr(version, 1, 7) : version
	}
	function join(a, b) { return a == "" ? b : a ", " b }
	function show(version, build) { return (version == "" ? "any" : short(version)) (build == "" ? "" : " " build) }

	function compare(a, b,    result, source, old_version, new_version, old_build, new_build, channel_changed) {
		old_version = versions[1, a]
		new_version = versions[2, b]
		# conda writes the R version 1.2-3 as 1.2_3
		if (keys[a] ~ /^r:/) { gsub(/_/, "-", old_version); gsub(/_/, "-", new_version) }
		if (old_version != new_version) {
			if (old_version == "") result = "no version in old"
			else if (new_version == "") result = "no version in new"
			else result = "version changed"
		} else if (use_builds && a == b && builds[1, a] != "" && builds[2, b] != "") {
			if (builds[1, a] != builds[2, b]) {
				result = "build changed"
				old_build = builds[1, a]
				new_build = builds[2, b]
			} else if (shas[1, a] != "" && shas[2, b] != "" && shas[1, a] != shas[2, b]) result = "sha256 changed"
		}
		source = sources[a]
		channel_changed = (channels[1, a] != "" && channels[2, b] != "" && channels[1, a] != channels[2, b])
		if (sources[a] != sources[b]) {
			source = sources[a] " -> " sources[b]
			result = join(result, "source changed")
		} else if (channel_changed) {
			source = channels[1, a] " -> " channels[2, b]
			result = join(result, "channel changed")
		}
		print "package", names[2, b], source, show(versions[1, a], old_build), show(versions[2, b], new_build), (result == "" ? "same" : result)
	}

	# packages with the same name from two sources, eg conda and pip
	function find_twice(f,    i, id, key) {
		for (i = 1; i <= count[f]; i++) {
			id = ids[f, i]
			key = keys[id]
			if (key ~ /^other:/) key = pip_key(substr(key, 7))
			if (index(seen_from[f, key], "|" sources[id] "|")) continue
			seen_from[f, key] = seen_from[f, key] "|" sources[id] "|"
			listed[f, key] = join(listed[f, key], sources[id] " " show(versions[f, id]))
			if (++times[f, key] == 2) { twice[f, ++twices[f]] = key; twice_name[f, key] = names[f, id] }
		}
	}

	FNR == 1 { f++; section = ""; in_check = 0 }
	{ sub(/\r$/, "") }
	/^# Platform: / { platform[f] = $3 }
	{ sub(/^[ \t]+/, ""); sub(/[ \t]+$/, "") }
	# the export lists the problems found by pip check and conda doctor as comments
	/^# (pip check|conda doctor), (no )?problems found/ { tool = /^# pip/ ? "pip check" : "conda doctor"; checked[f, tool] = in_check = 1; next }
	in_check && /^#  - / { line = tool OFS substr($0, 6); problem[f, ++problems[f]] = line; has_problem[f, line] = found[tool] = 1; next }
	{ in_check = 0 }
	$0 == "" || /^#/ { next }
	/^[a-z-]+:([ \t]*#.*)?$/ { section = $0; sub(/:.*/, "", section); next }
	section == "" || section == "coble" || section == "comments" { next }
	{ sub(/^-[ \t]*/, "") }
	section == "bash" || section == "validate" { setting[f, ++settings[f]] = section SUBSEP $0; next }
	{ sub(/[ \t]+#.*$/, "") }
	section == "channels" { channel_list[f] = join(channel_list[f], $0); next }
	section == "flags" || section == "find" { gsub(/"/, ""); setting[f, ++settings[f]] = section SUBSEP $0; next }
	section == "languages" || section == "conda" { add_conda($0, ""); next }
	section == "r-conda" || section == "conda-r" { add_conda($0, "r-"); next }
	section == "bioc-conda" || section == "conda-bioc" { add_conda($0, "bioconductor-"); next }
	section == "r-package" || section == "package-r" || section == "r-version" { add_r($0, "CRAN"); next }
	section == "bioc-package" || section == "package-bioc" { add_r($0, "Bioconductor"); next }
	section == "r-github" || section == "github-r" { add_github($0); next }
	section == "r-url" { add_url($0, "url"); next }
	section == "pip" { add_pip($0); next }

	END {
		use_builds = has_build[1] && has_build[2] && platform[1] == platform[2]
		if (platform[1] != "" && platform[2] != "" && platform[1] != platform[2])
			print "note", "Builds and sha256 were not compared, as the files are for " platform[1] " and " platform[2]
		else if (!use_builds && (has_build[1] || has_build[2]))
			print "note", "Builds and sha256 were not compared, as only the " (has_build[1] ? "old" : "new") " file has them"
		else if (use_builds && has_sha[1] != has_sha[2])
			print "note", "sha256 was not compared, as only the " (has_sha[1] ? "old" : "new") " file has it"

		# first the packages from the same source, then the ones that moved to another source
		for (i = 1; i <= count[1]; i++) {
			id = ids[1, i]
			if ((2, id) in names) { compare(id, id); done1[id] = done2[id] = 1 }
		}
		for (i = 1; i <= count[2]; i++) {
			id = ids[2, i]
			if (!(id in done2)) waiting[keys[id]] = id
		}
		for (i = 1; i <= count[1]; i++) {
			id = ids[1, i]
			if (id in done1) continue
			if (keys[id] in waiting) {
				compare(id, waiting[keys[id]])
				done2[waiting[keys[id]]] = 1
				delete waiting[keys[id]]
			} else print "package", names[1, id], sources[id], show(versions[1, id]), "-", "only in old"
		}
		for (i = 1; i <= count[2]; i++) {
			id = ids[2, i]
			if (!(id in done2)) print "package", names[2, id], sources[id], "-", show(versions[2, id]), "only in new"
		}

		find_twice(1)
		find_twice(2)
		for (i = 1; i <= twices[1]; i++) {
			key = twice[1, i]
			print "twice", twice_name[1, key], listed[1, key], (listed[1, key] == listed[2, key] ? "old and new" : "old")
		}
		for (i = 1; i <= twices[2]; i++) {
			key = twice[2, i]
			if (listed[1, key] != listed[2, key]) print "twice", twice_name[2, key], listed[2, key], "new"
		}

		for (i = 1; i <= problems[1]; i++) print "check", problem[1, i], ((2, problem[1, i]) in has_problem ? "old and new" : "old")
		for (i = 1; i <= problems[2]; i++) if (!((1, problem[2, i]) in has_problem)) print "check", problem[2, i], "new"
		for (tool in found) if (checked[1, tool] != checked[2, tool])
			print "note", "Only the " (checked[1, tool] ? "old" : "new") " file has a " tool " result, so its problems may be in both"

		if (channel_list[1] != channel_list[2]) {
			print "setting", "channels", channel_list[1], "only in old"
			print "setting", "channels", channel_list[2], "only in new"
		}
		for (i = 1; i <= settings[1]; i++) in1[setting[1, i]] = 1
		for (i = 1; i <= settings[2]; i++) in2[setting[2, i]] = 1
		for (i = 1; i <= settings[1]; i++) if (!(setting[1, i] in in2)) { split(setting[1, i], p, SUBSEP); print "setting", p[1], p[2], "only in old" }
		for (i = 1; i <= settings[2]; i++) if (!(setting[2, i] in in1)) { split(setting[2, i], p, SUBSEP); print "setting", p[1], p[2], "only in new" }
	}
' "$OLD" "$NEW") || exit 2

notes=$(awk -F'\t' '$1 == "note" { print $2 }' <<< "$rows")
settings=$(awk -F'\t' -v OFS='\t' '$1 == "setting" { print $2, $3, $4 }' <<< "$rows")
twice=$(awk -F'\t' -v OFS='\t' '$1 == "twice" { print $2, $3, $4 }' <<< "$rows" | LC_ALL=C sort -f)
checks=$(awk -F'\t' -v OFS='\t' '$1 == "check" { print $2, $3, $4 }' <<< "$rows" | LC_ALL=C sort -f)
packages=$(awk -F'\t' -v OFS='\t' '$1 == "package" { print $2, $3, $4, $5, $6 }' <<< "$rows" | LC_ALL=C sort -f)
counts=$(awk -F'\t' '
	$5 == "same" { same++; next }
	$5 == "only in old" { old++; next }
	$5 == "only in new" { new++; next }
	$5 != "" { changed++ }
	END { printf "Same: %d   Changed: %d   Only in old: %d   Only in new: %d", same, changed, old, new }
' <<< "$packages")
if [[ $SHOW_ALL -eq 0 ]]; then
	packages=$(awk -F'\t' '$5 != "same"' <<< "$packages")
fi
differences=$(awk -F'\t' '$5 != "same" && $5 != ""' <<< "$packages")

# columns lined up for the screen
print_table() {
	awk -F'\t' '
		{ for (i = 1; i <= NF; i++) { cell[NR, i] = $i; if (length($i) > width[i]) width[i] = length($i) } n = NF }
		END { for (r = 1; r <= NR; r++) { line = ""; for (i = 1; i < n; i++) line = line sprintf("%-" width[i] "s  ", cell[r, i]); print line cell[r, n] } }
	'
}

markdown_table() {
	awk -F'\t' '
		{ n = NF; gsub(/\|/, "\\|"); gsub(/\t/, " | "); print "| " $0 " |" }
		NR == 1 { line = "|"; for (i = 1; i <= n; i++) line = line "---|"; print line }
	'
}

package_header=$(printf 'Package\tSource\tOld\tNew\tResult')
twice_header=$(printf 'Listed twice\tSources\tFile')
check_header=$(printf 'Found by\tProblem\tFile')
setting_header=$(printf 'Section\tLine\tResult')

echo ""
echo "Old: $OLD"
echo "New: $NEW"
echo ""
echo "$counts"
[[ -n "$notes" ]] && echo "$notes"
if [[ -n "$packages" ]]; then
	echo ""
	printf '%s\n%s\n' "$package_header" "$packages" | print_table
fi
if [[ -n "$twice" ]]; then
	echo ""
	echo "Listed twice in the same file, usually only one of them can be used:"
	printf '%s\n%s\n' "$twice_header" "$twice" | print_table
fi
if [[ -n "$checks" ]]; then
	echo ""
	echo "Problems inside the environments, such as missing packages:"
	printf '%s\n%s\n' "$check_header" "$checks" | print_table
fi
if [[ -n "$settings" ]]; then
	echo ""
	echo "Other lines that are different:"
	awk -F'\t' '{ print "  " ($3 == "only in old" ? "- old " : "+ new ") $1 ": " $2 }' <<< "$settings"
fi
if [[ -z "$differences$settings" ]]; then
	echo ""
	echo "No differences found"
fi

if [[ -n "$OUTPUT" ]]; then
	{
		echo "**Old:** \`$(basename "$OLD")\`  "
		echo "**New:** \`$(basename "$NEW")\`"
		echo ""
		echo "$counts"
		[[ -n "$notes" ]] && printf '\n%s\n' "$notes"
		if [[ -n "$packages" ]]; then
			echo ""
			printf '%s\n%s\n' "$package_header" "$packages" | markdown_table
		fi
		if [[ -n "$twice" ]]; then
			echo ""
			printf '%s\n%s\n' "$twice_header" "$twice" | markdown_table
		fi
		if [[ -n "$checks" ]]; then
			echo ""
			printf '%s\n%s\n' "$check_header" "$checks" | markdown_table
		fi
		if [[ -n "$settings" ]]; then
			echo ""
			printf '%s\n%s\n' "$setting_header" "$settings" | markdown_table
		fi
		if [[ -z "$differences$settings" ]]; then
			printf '\nNo differences found\n'
		fi
	} > "$OUTPUT" || exit 2
	echo ""
	echo "[coble-compare] Table saved to $OUTPUT" >&2
fi

[[ -z "$differences$settings" ]]
