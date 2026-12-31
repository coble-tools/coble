# COBLE Workflow Overview

This page describes the basic workflow for using the COBLE environment creation tool.

## Workflow-chart

```mermaid
flowchart LR
	subgraph "Recipe Creation"
	    INP[recipe.cbl]
		REC[Make recipe]
		DLT[Find recipe delta]
	end
	subgraph "Environment creation"
        CRE[Create conda environment]		
		FRE[Freeze environment libs and versions]	
	end
	INP --> REC
	REC --> UPD_BLD{update or build?}
	UPD_BLD -- Update --> DLT
	UPD_BLD -- Build --> CRE
	DLT --> CRE	
	CRE --> ERR{Error free?}
	ERR -- No --> INP
	ERR -- Yes --> FRE
```

---  

## Workflow Steps

1. **Find Block Resolution**
   - The tool first processes any packages listed in the `find:` block of your CBL file.
   - You will be prompted to review and confirm these packages before proceeding.
   - The CBL file is updated in place based on your input.

2. **Recipe Generation**
   - After confirmation (or if no find required), COBLE generates a recipe file (a bash script) from your CBL in the outdir.

3. **Recipe Execution**
    - No further prompting, the tool then executes the generated recipe script to create the environment.
    - By default, the process will exit immediately if any errors are encountered, allowing you to correct issues and re-run as needed.
    - You can override this behavior and continue on errors by passing the `--skip-errors` flag.

---

## Building a large environment

A large environment can take hours, and some packages will probably fail the first time. This sequence gets most of it installed unattended, then fixes the rest one problem at a time.

### 1. First pass: skip errors
Run it as a job on the HPC, in a new environment, with `--skip-errors`. It installs everything it can and carries on past anything that fails.
```bash
sbatch -o pass1.out -e pass1.err --time 12:00:00 -c 8 --wrap \
"coble build --recipe my-recipe.cbl --env my-env --skip-errors"
```
To start an existing environment again, add `--rebuild`. **This deletes the environment first**, so use a new name if anyone else is using it.

When it finishes, list what failed:
```bash
grep "Skipping failed command" pass1.err
```

### 2. Fix the errors: interactively
Run the same command without `--skip-errors` or `--rebuild`:
```bash
coble build --recipe my-recipe.cbl --env my-env
```
Commands that have already worked are not run again, so it goes straight to the first problem and stops there. Fix the recipe and run it again, until it completes.

If you change a command that has already worked, the new version is run too, but the old one is not undone.

### 3. Final check: a clean build
Build the finished recipe under a new name, without `--skip-errors`:
```bash
sbatch -o final.out -e final.err --time 12:00:00 -c 8 --wrap \
"coble build --recipe my-recipe.cbl --env my-env-check"
```
This matters because the packages fixed in step 2 were installed after everything else, not in the order of the recipe. The environment may work even though the recipe would not build it from the start. When this build completes, you know the recipe is reproducible.

### Before you start
- Check there is enough space and that you are not near a limit on the number of files, as conda environments have a lot of small files. `df -h` and `df -i` show the disk, but your own quota may be lower.
- Use an up-to-date version of `COBLE`, as `--skip-errors` did not work properly before 0.2.9.

---

## log and output files

**Inputs**  
- **basic.cbl** - The input definition of the environment  
**Interim**  
- **basic.sh** - the cbl transformed into a pure bash script that could be run instead  
- **basic.delta** - the change in bash that will be run (for updates and resume)  
- **basic_my-env.done** - each bash line that has successfully completed in the environment, one file per environment  
- **basic.sh.bak** - backed up when new recipe created  
**Logs and tracking**  
- **basic.log** - each bash line cleans the log file so you can track the current stdout  
- **basic.err** - each bash line cleans the err file so you can track the current stderr  
- **basic_summary.txt** - after each install the logs are parsed for important info eg errors or dependencies. This is output along with the timings  
**Exported environment**  
- **basic_export.cbl** - The environment is exported, all packages and libs and versions, for reproducibility this could be used to recreate the environment  
- **basic_export_linux-64.cbl** - The same with the exact conda builds and sha256 checksums, named after the platform it was built on, to recreate the environment with the same conda packages on the same platform  

