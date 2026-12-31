**COBLE** is a tool to build and manage mixed conda environments from multiple package managers, developed by the Breast Cancer Data Science Group and the Scientific Computing Group, at the ICR.

<img src="coble.png" alt="COBLE logo" width="200" style="float: right; margin-right: 20px; margin-bottom: 10px;" />

COBLE combines intent and outcome as the paradigm for reproducible computational environments. There is an input recipe, and an output recipe, with the environment built in between. The input recipe is a simple `cbl` file that describes the desired environment in terms of mixed package managers and versions, channel priorities, bash installs, environment variables etc... The output recipe is a frozen version of the environment, with the version of every package. A second one, for the platform it was built on, also has the exact conda builds and checksums, to recreate it as closely as possible on the same platform. The intent describes what is important and intentional about the environment and is the preferred method for recreation, but the frozen recipes are there if you need the same versions again.

The recipe definition of your environment can be composed of 4 main package managers:
- R package installation
- Bioconductor package installation
- Conda package installation
- Pip package installation
Archive installation and github installation can also be included, along with raw bash commands for anything bespoke. There are flags to include the most common build tools and environment variables automatically to simplify the setup.

