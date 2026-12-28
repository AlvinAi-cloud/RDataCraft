# RDataCraft

RDataCraft is an open-source, R-powered workspace for scientific data analysis and
publication-quality figures. It combines editable tables, linked graphs,
statistical workflows, curve fitting, PCA, multi-panel layouts and reviewed custom
R scripts with optional AI assistance.

RDataCraft provides native desktop windows for Intel Mac, Apple Silicon, Windows x64
and Ubuntu 24.04 LTS amd64. Mac and Windows bundle R and the required packages.
The Ubuntu `.deb` installs its compatible R 4.3 engine through Ubuntu’s package
manager and includes the app’s R package library; no manual R setup is needed.
Scientific calculations run locally.

**RDataCraft v0.7.2** adds spreadsheet editing to the data table. Drag over
cells, row numbers or column headers to select a range. Copy values with or
without headers to another worksheet or Excel. Insert or delete rows and
columns, or clear values in place. Undo reverses the entire edit. XY tables
keep each Y series and its replicates together.

RDataCraft includes background fitting, study recovery, model checks,
curve comparisons, mixed-effects analysis, reviewed outlier flags, interpolation
and bootstrap intervals. **Export reproducible R analysis** saves the input,
R code, settings, versions and outputs together. Review the data before sharing.
Use **Setup**, **Results**, **Summary** and **Details** to navigate the Analysis page.
Studies with matched comparisons at individual X values require v0.7 or later.

Analysis → Parameter constraints supports fixed values, bounds and
group-specific overrides. Choose independent fits or joint shared/global fitting
while keeping curves together on one graph. A three-parameter dose-response model
fixes the Hill coefficient at +1. Constraints and results use the
same standard Hill coefficient, and fixed-Hill fits can retry from the measured
dose range. The AI Assistant handles large requests, recovers from timeouts
and starts a fresh conversation when the account, provider or model changes.
Constraint dialogs and AI panels adapt to smaller windows.

The optional AI Assistant connects to your own ChatGPT account, OpenAI, Claude,
Gemini or an OpenAI-compatible service. Configure it through **AI → Accounts and
Models…**. The assistant points to this menu when disconnected. It keeps the
conversation, composer and reviewed operations in separate scrolling areas.
Toggle Figure settings and AI independently. They sit side by side in wide
windows. On smaller screens, **Settings ↓** takes you below the graph. No AI draft executes automatically, and package installation on
Mac/Windows still requires explicit approval. Ubuntu supports reviewed R scripts
with the included/available packages; in-app installation of additional packages
currently requires a Mac or Windows edition. Use SVG/PDF export for vector transfer
on Ubuntu.

**Check for Updates…** is in the Mac application menu and Windows/Ubuntu Help menu,
and in the in-app Help center. It checks the latest public release only when
requested and offers the matching installer. Close the app and install the downloaded
update; no study data or credentials are sent by the update check.

Download tested installers from [Releases](https://github.com/AlvinAi-cloud/RDataCraft/releases).
GitHub Actions builds each installer on its target platform and publishes only after
all required checks pass. Mac builds are ad-hoc signed and not notarized; Windows
setup is unsigned.

Installer filenames remain stable across releases: `RDataCraft-macos-x86_64.dmg`,
`RDataCraft-macos-arm64.dmg`, `RDataCraft-windows-x64-setup.exe` and
`RDataCraft-ubuntu-amd64.deb`. The Mac app is `RDataCraft.app`. Version information
remains inside the app and release reports. Legacy version-named installations are
separate; remove the older app after verifying the new one and your saved studies.

Advanced R includes input snapshots for AI drafts, a nonexecuting script check,
live progress and an explicit AI-help draft. Model access depends on provider
eligibility and consent; no Codex installation is required.

## See the desktop app

Actual screenshots of the Mac desktop app using synthetic teaching data; the
Windows edition shares the scientific workspace inside its own native window.
Click an image to view it at full resolution. Screenshots illustrate workflows,
not experimental findings.

**Editable worksheets.** Paste into cells, retain replicate subcolumns and keep
linked analyses and graphs with the study.

![RDataCraft desktop worksheet with editable observations and linked study navigation](docs/screenshots/worksheet.jpg)

**Curve fitting and figures.** Fit multiple Y series, show observations and
uncertainty, and export editable vector figures.

![RDataCraft desktop graph with independently fitted concentration-response curves](docs/screenshots/curve-fitting.jpg)

**Compact analysis results.** Compare curve parameters in columns, review
assumptions and diagnostics, and export numerical tables as CSV.

**Fixed, bounded and shared fitting parameters:** edit defaults or specific groups,
then choose independent curves or a joint global fit.

![RDataCraft v0.6 parameter constraints dialog at a 1024 by 700 desktop window](docs/screenshots/constraints.png)

![RDataCraft analysis page with fitted-curve parameter tables and CSV export](docs/screenshots/analysis-results.jpg)

**Comparisons at each X.** Opt in to observed-replicate tests with corrected
P-value labels, independently of fitted curves.

![RDataCraft XY graph with significant X values marked and pointwise comparison settings](docs/screenshots/xy-comparisons.jpg)

## Start a study

1. Choose **Create… → Data table**, then choose a table type. Copy a range
   in Excel, click the first destination cell and press **⌘V** or **Ctrl+V**.
   The grid expands and highlights the pasted range. Row 1 recognizes clear text
   headings above numeric data. For a one-time override, choose **First pasted
   row → Data** or **Column names**. Use **Column names** for headings in
   Multiple variables tables, where automatic mode keeps all rows as data.
   Drag to select cells, then use **Copy** or **Copy with headers** to paste
   into Excel or another worksheet. Select row numbers or column headers to
   insert or delete whole rows or columns. Use the pencil beside a header
   to rename it. **Clear cells** leaves the rest of the table in place.
2. Click the study title or table name to rename it. Choose **Analyze** and select
   a method appropriate for the study design.
3. Review estimates, intervals, assumptions and diagnostics. Format the linked
   graph, arrange panels if needed, and export SVG, PDF or PNG.
4. Save a **.rdcraft** study to retain data, graph settings, layouts and saved
   results. Exporting a figure alone does not save the study.

**Help** opens searchable, offline instructions. **Examples & analysis guide**
adds original teaching tables, including a PCA walkthrough. Existing observations
are retained. See [WORKFLOWS.md](WORKFLOWS.md) for the workflow reference.

## Data and analysis

- **Column:** independent groups, paired data, descriptive statistics, t tests,
  ANOVA and supported nonparametric comparisons.
- **XY:** numeric X and Y series with optional replicate subcolumns; correlation,
  regression and supported nonlinear / concentration-response models; optional
  independent or paired comparisons at each X value. The longitudinal model
  supports multiple subjects followed within each treatment group.
- **Grouped:** two factor labels with replicate measurements and ordinary
  two-way ANOVA. For a subject-level random intercept, use XY replicate
  subcolumns or a Multiple variables table with a subject identifier.
- **Contingency:** observed integer counts and supported categorical tests.
- **Survival:** time, event/censoring status and group; Kaplan–Meier and log-rank.
- **Multiple variables:** measurements plus sample/group metadata; distributions
  and PCA with explicit variable, scaling and missing-value choices. Longitudinal
  models take subject, group, time and response columns.

Blank measurements are missing values; a measured zero must be entered as 0.
RDataCraft supports up to 10,000 rows and 50 columns per table. Check experimental
units, pairing, exclusions and model assumptions before interpreting an analysis.

New figures default to **3 × 3 inches, 7-point text and 200% display**. Screen zoom
and Fit window do not change export dimensions. Existing saved figure settings
are retained. Titles and axis labels are editable in the graph; axis and series
formatting are available through direct interaction and the toolbar. The Mac and Windows
apps also supply a PDF/SVG vector clipboard. Clipboard support varies by receiving
application; SVG/PDF file export is the reliable fallback. Test editing and fonts
in your destination design application.

P labels offer numeric values with four significant digits, displaying
**P < 10⁻⁶** below one millionth, or <code>ns / * / ** / *** / ****</code> using the
0.05 / 0.01 / 0.001 / 0.0001 cutoffs. Display formatting does not alter statistics.

For XY graphs, open **Figure settings → X-value comparisons**. Independent,
two-sided Welch tests use observed replicates at matching X values and require at
least two observations in each selected series per X. Holm correction is the
default; Bonferroni and unadjusted values are optional. Untestable X values have
no P value and remain in the correction family. Label significant X values only,
or include nonsignificant labels. Full results, individual 95% difference intervals
and raw/adjusted P values are available in **Comparisons & model details** and
**Time-point CSV**. These tests do not compare fitted curves or model a
treatment-by-time interaction. Select **Matched** for two-sided paired tests by row and replicate number. Open paired studies with v0.7 or later.
For longitudinal data use **Analysis → More analyses** and identify repeated measurements by subject.

Use **Figure settings → XY lines & fitted curves** to hide observation connections
or fitted curves independently. New studies save as `.rdcraft`; existing
`.rdatacraft` files remain compatible. Results and diagnostics provide compact,
horizontally scrollable tables and CSV exports.

## Power planning and transformations

**Power analysis** and **Advanced R** are on the top toolbar beside Figure layout.
Power planning supports required N or power at a chosen N for common mean tests,
balanced one-way ANOVA and two independent proportions. Enter assumptions manually,
or choose **Use active table as pilot data**, review estimates and explicitly fill
editable planning inputs. Column and two-category count tables support compatible
automatic prefills. XY, grouped, survival and multiple-variable tables supply
appropriate summaries and model-specific guidance; they are not silently converted
to another power test. Observed pilot effects are uncertain, not proof of adequate
power in a completed study. Export CSV to retain final assumptions and pilot context;
planning results are separate from the saved study.

Transform observations creates a new worksheet. XY defaults to Y only, preserving
X; X only, X and Y, or selected measurement columns are explicit options. Grouped
factor columns and unselected metadata are preserved. Multiple-variable tables
require explicit selection of measurements. Whole-table text replacement supports
CSV, tabs and semicolons, reports errors inline and supports Undo. Dropdown menus
float outside section boundaries. Help includes these workflows.

## Advanced R and the AI Assistant

**Analysis → Advanced R analysis** supports methods beyond the presets. Write a
script, load a template, or review an AI draft, then choose **Run reviewed script**.
**Check script** validates syntax and package availability without executing code.
AI drafts retain their original input snapshot; the editor clearly identifies it
and offers the active table instead. **Ask AI for help** opens a message for review
before sending.
The worker receives `data` (a copied table with numeric conversion) and `data_raw`
(original cell text). Return results using:

```r
result <- list(
  tables = list(Summary = data.frame(N = nrow(data))),
  text = "Describe the method, assumptions and limitations."
)
```

A `plot` entry may contain a ggplot or a function drawing a base R plot. Results
retain the exact input snapshot, code, console, R/package versions and vector
figures. Saved scripts never execute when a study is opened. Results are historical
snapshots; import a returned table to use normal graph and analysis tools.

Missing packages use a separate **Check / install packages… → Approve & install**
workflow. Review exact versions, required dependencies, repository and destination.
Compatible CRAN binaries install into a personal library separated by R version
and platform. Bundled app libraries stay unchanged. Source builds and non-CRAN
repositories are excluded. Stop cancels incomplete staging with rollback; recorded
interrupted transactions can recover after their owner has ended. Installation
does not run the script automatically.

Custom R and downloaded packages run with your account permissions. A separate
process handles ordinary errors and time limits; it is not an OS security sandbox.
Review code before running it. See the in-app Advanced R guide and
[the original teaching example](examples/Advanced%20R%20teaching%20example.rdatacraft).

The connected assistant sends your message, column names, graph settings and
recent conversation to your selected model service. Table values and computed results are
included only when **Include table values and results** is checked.
Local assistant tools and the main analysis workflows work offline. Model changes
require review; Advanced R proposals remain drafts until explicitly run.

## Prism interoperability

Import supported **.prism** and **.pzfx** files with a preview and conversion
report. Source sheets become separate tables; supported multi-input operations
produce separate working tables for their inputs. Review imported exclusions,
analysis settings, group direction and diagnostics against the original.

Saved result / summary tables are labelled snapshots and do not recompute upstream
calculations. Binary graph formatting and unsupported analyses are not reproduced.
Legacy **.pzf** files must first be saved as .pzfx or .prism in Prism. The optional
original-file attachment preserves bytes for later recovery; it does not make all
original content editable. Import is not a complete migration of every Prism
feature. RDataCraft is an independent project and is not affiliated with GraphPad.

## Build and verify

Python 3 and Node.js are build/test tools; end users of packaged apps do not need
them. On a matching Intel or Apple Silicon Mac:

```sh
python3 scripts/bootstrap.py
python3 scripts/test.py --require-node
python3 scripts/build_desktop.py --zip
```

On Windows x64, install R 4.6.1 and the .NET 10 SDK, make Rscript available, then:

```text
Rscript --vanilla scripts/install.R
python scripts/test.py --require-node
python scripts/build_windows.py
python scripts/package_portable.py --native-host artifacts/windows-host
```

The dependency lock files describe the audited runtime versions. The development
installer resolves available CRAN dependencies; it is not an immutable restore
of an old package repository. Re-run validation and collect the resulting exact
sources when dependencies change. Architecture checks reject mismatched runtimes.
See [PLATFORM_SUPPORT.md](PLATFORM_SUPPORT.md) for build flags and platform limits.

A push to the single `main` branch runs the pinned GitHub Actions workflow. It
builds Intel Mac, Apple Silicon, Windows and Ubuntu installers on matching runners, runs
required source/installed-app checks, and collects dependency sources and notices.
The recent extended paste/layout and pilot-planning UI checks do not run in
GitHub. Numerical, source, installer and core installed-app checks remain required.
After all required jobs pass, Actions
assembles the reviewed version with four installer downloads, checksums and matching source
material, verifies the uploaded asset hashes and publishes the release. Mac builds
are ad-hoc signed and not notarized; Windows setup is unsigned.
See [RELEASE.md](RELEASE.md) for the release checks, installer names and signing status.

Prepare an upload without publishing:

```sh
python3 scripts/prepare_github.py
python3 scripts/preflight.py --source dist/RDataCraft-0.7.2-GitHub
```

Use the generated **source folder contents**, rather than the entire development
workspace. Runtime binaries, installers, private studies, caches and local logs
are excluded. Existing output folders are not overwritten. Source collection:

```sh
python3 scripts/fetch_sources.py
```

Repeat `--lock PATH` to include other target-platform inventories. Matching R and
package archives are validated against pinned hashes where recorded. Native
library source coverage is tracked separately. See
[licenses/REDISTRIBUTION.md](licenses/REDISTRIBUTION.md) before a public binary
release. Local preparation does not upload anything. After an authorized push to
main, the current workflow builds and tests the installers, verifies the release
assets and publishes automatically only when all required jobs pass.

## Contributing and credits

See [CONTRIBUTING.md](CONTRIBUTING.md) for reporting bugs, submitting changes and
testing statistical workflows, and our [Code of Conduct](CODE_OF_CONDUCT.md).

Created and maintained by **[Huiwang Ai / AlvinAi-cloud](https://github.com/AlvinAi-cloud)**,
with **ChatGPT Codex (OpenAI) as an AI co-contributor** for implementation, testing
and documentation under human direction and review. See
[CONTRIBUTORS.md](CONTRIBUTORS.md) and the third-party notices in [licenses](licenses).

## License

Application code is **GNU GPL version 3**. R and third-party components retain
their licenses and notices; see [LICENSE](LICENSE), [licenses](licenses) and the
dependency manifests. ggprism is not used or included in current builds. The UI
adaptation retains the original MIT attribution in
[licenses/PlasmidCraft-LICENSE](licenses/PlasmidCraft-LICENSE).

### AI accounts

Use **AI → Accounts and Models…** or the matching button in the AI panel. **Continue with ChatGPT** opens the official sign-in and consent page in your system browser and returns to RDataCraft. Saved accounts remain separate; choose **Use saved account** to switch, or **Sign in again / grant plan access** to renew authorization. Only account-provided models are offered. Identity sign-in alone does not guarantee plan inference; eligibility is controlled by OpenAI.

For an API service, select a provider, enter your own key and refresh the model list. Compatible/local services accept an HTTPS base URL, or HTTP on localhost. Choose a model and **Save and connect**. **Test connection** makes a small request without study data and may consume quota or incur provider charges. Provider website subscriptions do not automatically supply API access.

Remembered keys and ChatGPT tokens are stored in the RDataCraft local configuration folder, outside studies and exports, with Unix file/folder permissions restricted to the current user. They are not stored in browser storage or borrowed from Codex or another application. **Disconnect for now** retains the saved connection; **Forget saved API connection** removes it. Signing out a ChatGPT account removes its local tokens and attempts remote revocation, reporting if revocation cannot be confirmed.

Building from source also requires Rust (end users need only the installer). Run `python3 scripts/build_ai.py --test` to exercise the native connection service. Its adapters are adapted from MIT-licensed PlasmidCraft code; the attribution is included in `licenses/PlasmidCraft-AI-MIT.txt`. RDataCraft remains GPL-3.0.
