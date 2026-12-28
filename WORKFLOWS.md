# RDataCraft workflow and validation scope

RDataCraft is an independent scientific plotting and statistics application using
original application code and open-source R components. Its application code is
GPL-3.0. Third-party notices remain in `licenses/`.

## Study workflow

1. Create or open a study. New study opens an independent desktop window
   on Mac, Windows and Ubuntu. Each study has its own data and save state.
2. Add a named worksheet with a table structure matching the experimental design.
   Copy a block of Excel cells and paste with **⌘V** or **Ctrl+V** at the top-left
   destination. Text headings above measurements are recognized at row 1.
   **First pasted row** overrides this for one paste. **Undo** restores the whole
   range, including its headings. Click study, table or column names to edit.
3. Choose an analysis compatible with the table. Review experimental units,
   matching, exclusions, assumptions and multiple-comparison correction.
4. Inspect the linked graph and diagnostics. Add linked views to compare supported
   analyses or graph types using the same working observations.
5. Save the study, export a figure or create a multi-panel layout and analysis report.

## Editing a worksheet

- Drag over cells, or click one corner and Shift-click the opposite corner.
  Use **Copy** (⌘C or Ctrl+C) for values, or **Copy with headers** for names
  and values. Paste into another worksheet or Excel at the top-left destination.
- Drag across row numbers to select whole rows. **Delete rows** moves later
  rows up. **Clear cells** or Backspace keeps the selected positions in place.
  **Insert above** and **Insert below** add as many rows as you selected.
- Select a column header or drag across several. Choose **Insert left**,
  **Insert right** or **Delete columns**. Shift-click extends the selection.
  Use the pencil beside a header to rename it. Undo restores a deleted range.
- For XY tables, select the Y series heading to edit all its replicates
  together. You can copy individual replicates. X and other required fields
  stay in place. If you delete a group used for a comparison, select a
  replacement in Analysis or choose **Undo**.
- Type to replace a value, double-click to edit it, and use Enter or Tab to move
  down or right. Escape cancels an edit. Each block edit takes one **Undo**.

## Tables and analyses

- **Column:** independent groups, paired observations, one-sample comparisons,
  ANOVA and supported nonparametric tests. Rows must reflect experimental units;
  paired tests require correctly aligned subjects.
- **XY:** numeric X values and one or more Y series, optional replicate columns,
  correlation, linear/polynomial regression and supported dose-response models.
- **Grouped:** explicit factor labels and replicate observations for two-factor
  designs. Repeated-measures designs are not treated as independent observations.
- **Contingency:** nonnegative counts for categorical comparisons.
- **Survival:** time, event status and group for survival curves and supported tests.
- **Multiple variables:** numeric measurements and optional sample/group metadata
  for distributions and PCA. PCA variables must be selected explicitly where IDs
  could be mistaken for measurements. See Help → Examples & Analysis Guide.

## Figure defaults in v0.25

New figures use 3 × 3 inches and 7-point text. The preview starts at 200%; switch
to 100% actual size or Fit to window as needed. Preview zoom does not change export
size. Existing saved studies retain their explicit dimensions and text settings.
Interface typography is 10% larger than v0.21 and is independent of figure text.
Click titles to edit and axes or data to format. SVG/PDF exports retain vector text;
the Mac clipboard supplies PDF and SVG. External design-app paste requires a check
in the destination application.

## Advanced R analysis

Analysis → Advanced R analysis supports reviewed scripts for methods beyond the
presets. The AI can draft a script through `r_analysis`, but never executes it.
Open the draft, review it, then explicitly Run. The worker receives `data` with
numeric conversion and `data_raw` with cell text. Return `result` with named tables,
a ggplot or base-plot drawing function and explanatory text. Missing CRAN packages resolve into a separate approval list with versions and required dependencies. Approved binaries install into a user-specific R/CPU library without changing the app libraries. Stop can cancel installation and roll back incomplete staged changes; the analysis still requires a separate Run click. Source builds and non-CRAN repositories are not installed. Package checks, Stop and a maximum five-minute analysis limit are provided. Results retain code, exact input,
console, R/package versions and SVG/PDF in schema 11. Loading a study never runs its
scripts. Saved results are snapshots; import a result table to graph it normally.
Custom scripts run with account permissions; a separate process is not a security
sandbox. See the inline guide and `examples/Advanced R analysis guide.html`.

P-value graph labels can use four-significant-digit numeric values (P < 10⁻⁶ below
one millionth) or ns/*/**/***/**** at the usual 0.05/0.01/0.001/0.0001 thresholds.

## Prism file interoperability

The importer reads supported `.prism` and `.pzfx` source tables using stable IDs.
Multiple input sheets stay separate; importing sheets does not infer a cross-sheet
calculation. Empty trailing replicate slots can be compacted, and wide replicate
inputs can use long rows without averaging observations. Supported analysis
metadata can create an editable R analysis, with conversion limits in the report.

Saved mean/SEM and numeric result tables are labelled snapshots. They do not
recompute upstream baseline or estimation transformations. Unresolved exclusions
remain labelled unreviewed and block automatic inferential conversion. Binary
graph appearance and unsupported analyses are not reproduced. Optional original
Prism attachments preserve the source file separately from editable working tables.
Save the import history and review its warnings before interpreting results.

## Validation and releases

`scripts/test.py` runs numerical, table, analysis, graph, project persistence,
import, assistant and JavaScript checks. Desktop integration tests exercise the
application's own disposable windows and files, including multiple study windows,
save/cancel handling, figure editing, PCA, export and read-only app execution.
Synthetic test fixtures and examples are supplied; private workbooks are excluded.

`scripts/build_desktop.py` creates matching Intel or Apple Silicon apps. The Windows
portable builder audits matching Windows R/packages; `scripts/package_installers.py`
creates disk images or per-user Windows setup. Cross-building and inspecting
installer payloads do not establish execution on another platform. Consult each
release’s validation report and checksums. See [RELEASE.md](RELEASE.md) for
current packaging checks and `licenses/REDISTRIBUTION.md` for earlier source reviews.

`scripts/prepare_github.py` prepares source for a GitHub repository without uploading
or publishing anything. Large installers belong in release assets. The source
upload excludes runtimes, generated builds, caches and private studies.

## XY fitted curves

Choose a regression model in Analysis. Choose **Independent fits**, then select
**Fit series → All Y series** or click **Fit every Y series** under
**Figure settings → XY lines & fitted curves**. Each series gets its own parameters.
Scatter, mean/error and shaded-band views can display the fitted curves.
Use **No connecting lines** to hide observation/mean connections while retaining the fitted curves.
The curve and fitted-mean confidence-band checkboxes are independent of SD/SEM observation intervals.
Replicate fitting and weighting remain controlled by Analysis.

## v0.33 power planning and data entry

The top toolbar places Power analysis and Advanced R beside Figure layout. Power
planning retains manual input and offers a read-only active-table pilot snapshot.
Review estimates, select groups/outcomes where offered, then explicitly fill and
edit planning inputs. Column mean/paired/one-way ANOVA and two-category count
models can prefill compatible designs; other table types provide summaries and
explain model-specific limitations. Paired estimates use complete matched rows.
Zero effects, undefined SD and boundary proportions are not invented or regularized.
CSV retains pilot context and final planning assumptions; results are not stored
as study analyses. Use scientifically meaningful future effects and sensitivity
checks rather than treating observed power as evidence about a completed study.

XY transformations preserve X by default, with explicit X/both/selected targets.
Grouped labels and unselected metadata are retained; multiple-variable tables
require measurement selection. Derived axes reset to valid automatic limits.
Whole-table replacement validates before committing and is one undoable action.

As of v0.34, GitHub no longer runs the recent extended paste/layout and pilot-planning
UI checks. Numerical, data, source, installation and core native checks remain required.


## Analysis navigation

Advanced R is the last option in Analysis method for every table type and is also
available in the top toolbar. The redundant lower-left navigation entry is removed.
Choosing Advanced R opens the editor without changing the table's preset analysis,
clearing a draft or running code. Return to Analysis to resume the preset.

XY already supports descriptive statistics, Pearson/Spearman correlation,
regression and AUC. The Analysis page explains those choices. A treatment comparison
across X/time must respect the experimental unit, matching and repeated measures;
use a suitable reviewed Advanced R model rather than treating every Y value as an
independent observation.


## v0.4 results and study files

Method & assumptions precedes Analysis results. Regression tables place each fitted
curve in a column; scroll horizontally while parameter labels remain fixed.
Results CSV exports numerical estimates, SEs and separate confidence limits. EC50
uses the entered X scale. Its SE uses the delta method. The Hill coefficient,
its standard error and its confidence limits use the standard Hill scale.

For fitting, Summary & diagnostics contains residual degrees of freedom, SSE,
weighted SSE and AIC when supplied by the engine. Source observation summaries
are expandable and pool each series across X. Compare AIC only for the same
observations, response scale and weights. For other analyses the summary follows
the actual result: group descriptions, factorial cells, counts, AUC, normality,
survival or selected PCA variables. Summary CSV follows the displayed main table.

Comparisons remain one row per comparison, with adjusted and unadjusted P values
identified. Factor effects, expected counts and numbers at risk appear only when
the analysis supplies them. Complete fitted coefficients include SEs and intervals
in an expandable table. Residual observations have a scrollable table and a CSV
containing every fitted observation/mean. Analysis JSON and Analysis report retain
the full analysis records.

New study filenames default to `.rdcraft`. `.rdatacraft` remains readable, and
Save preserves an existing filename. Save As suggests `.rdcraft`. Desktop packages
include document icons and associations for both formats; Windows respects any
protected default-app choice already selected by the user.

## XY comparisons at each X

Open Graph → Figure settings → X-value comparisons and enable the calculation.
Choose two different Y series. Independent, two-sided Welch t tests use raw
replicates at identical numeric X values, with at least two observations per
series per X. Repeated X rows and replicate subcolumns are supported. Holm is
the default correction across all entered X values; Bonferroni and no correction
are explicit alternatives. Missing/non-estimable tests have no P value, remain
in the correction family and are documented in the results.

Appearance controls numeric or star labels. Only significant X values are
labeled by default; turn that option off to include nonsignificant labels.
Fitted-curve display and these comparisons are independent. Comparisons & model
details and Time-point CSV retain raw/adjusted P values, counts, mean differences
and individual 95% confidence intervals. The tests do not compare fitted curves
or estimate treatment-by-time interactions. Choose Matched for a paired test on a common row and replicate number. For longitudinal measurements use Analysis → More analyses → Longitudinal mixed-effects model. Verify subject identities first.

Independent comparisons require schema 13 or later. Matched comparisons use schema 16 and require v0.7 or later. The nine
palette presets use the same colors in Figure settings and direct formatting.
Comparison-P controls are hidden when no finite comparison P values exist.

## AI and Advanced R in v0.42

The assistant keeps the conversation visible above the composer and reviewed
operations below it. Each area scrolls independently. Send (or Cmd/Ctrl+Enter)
submits the current message and sharing choice together. Values stay local unless
**Include table values and results** is checked. Opening another
study cancels pending replies, clears session history and turns value sharing off.

For custom methods, ask for an R draft, then choose **Open in Advanced R**.
The editor selects a snapshot of the table used to draft the script. Its input
summary identifies the table and dimensions. Uncheck **Use the loaded draft /
analysis input snapshot** to run against the active table instead. Historical
results remain snapshots; they are not silently recomputed when data change.

**Check script** checks R syntax and required-package availability without execution.
It does not validate the scientific method or establish that code is safe. Check /
install packages presents the exact missing-package proposal for approval; installing
never runs the script. **Run reviewed script** executes locally, with live elapsed
time/console and Stop. Templates and saved scripts cannot replace an editor draft
while its R process is running.

**Ask AI for help** opens a message containing the editor script and, when relevant,
a bounded excerpt of the selected failed result. Review it before pressing Send.
The assistant context still describes the active table; a message warns if the
editor is using a saved snapshot that may differ. No account connection or model
inference is required to use templates, script checks or R execution.

## Updates and independent panels in v0.5

AI account/model settings live in **AI → Accounts and Models…**. A disconnected
assistant explains that path. Opening AI Assistant keeps Figure settings visible,
tiled to its left in wide windows. In smaller windows, use **Settings ↓** to
reach the controls below the graph. Each panel has its own toolbar button.

**Check for Updates…** queries the latest stable public GitHub release only on
request, compares it with the installed version and offers the matching installer.
It sends no observations, AI credentials or file paths and installs nothing by
itself. Download, close the app and install the update. Legacy version-named apps
may need a one-time manual removal after verifying the new stable-name app.

### Fixed and bounded fitting parameters

In Analysis, select an XY regression model and choose **Parameter constraints…**. Leave fields blank to estimate freely, enter a fixed number to hold a parameter constant, or enter lower/upper bounds. Apply commits the dialog; Cancel leaves the fit unchanged. Clear all fields to restore unrestricted fitting. These settings belong to the current model and view; in Independent fits mode, fitting all series applies them independently to each series.

For dose-response fitting, Bottom and Top are response values and EC50 uses the original X scale. Enter the Hill coefficient on the same scale as Analysis results. Positive scale parameters require positive values. Fixed parameters have no estimated SE or CI. Degrees of freedom count only free parameters. Uncertainty is conditional on the fixed values, and intervals at active bounds are omitted.

The AI can propose these settings, for example “Fix Bottom at 0 and Top at 100; limit EC50 to 1–20”. It creates a reviewable analysis preview; Apply creates a new table copy. Advanced R remains available for custom equations and fitting designs beyond the independent and shared/global presets. Studies using constraints require v0.6 or later.

### Different constraints by group and shared/global fitting (v0.6)

In **Analysis → Parameter constraints…**, select **Defaults (all groups)** or a named data group. Defaults apply unless a group enables **Override** for a parameter. An enabled override with blank fields estimates that parameter freely, even if the default fixes it. Edits are retained while switching groups; Apply commits all edits and Cancel discards them. All fitted curves remain on the same graph.

**Fitting design → Shared / global fit** is a separate choice. This design uses all Y series. Select parameters to share in the constraint dialog. The engine performs one joint least-squares fit with shared coefficients counted once and other coefficients estimated separately for each curve. Bounds for a shared coefficient are intersected across groups. Conflicting fixed values or disjoint bounds reject the fit. Joint uncertainty uses the full joint covariance and residual degrees of freedom; it is conditional on any fixed coefficients. Global fitting does not automatically test group differences or account for repeated measures.

**Three-parameter dose-response (Hill=1)** fixes the Hill coefficient at +1 for an increasing response. The equation is `Y = Bottom + (Top-Bottom)*X/(EC50+X)`. The four-parameter model with the Hill coefficient fixed at +1 gives the same curve. Bottom, Top and EC50 may be estimated, fixed, bounded or shared. Enter nonnegative X values with at least one positive dose. EC50 uses the entered concentration units. Zero-dose controls enter the fit at the limiting plateau. On a logarithmic X axis, those controls are omitted from the display and retained in the fit. For a decreasing dose-response curve, use four-parameter fitting with a negative Hill coefficient.

Nonlinear dose response, power, exponential, one-phase kinetics, Michaelis–Menten and Gaussian fits use 95% profile-likelihood intervals for fitted coefficients. RDataCraft refits the other free coefficients with the original weights and bounds. A limit is unavailable if the profile cannot resolve a crossing. Shared nonlinear fits use a joint profile up to 12 free parameters and Wald intervals above that size. Ordinary linear, polynomial and logarithmic regression use t intervals.

On smaller displays, constraint fields scroll horizontally within the dialog and long dialog content scrolls vertically. With AI open, Figure settings remain available below the plot at narrower widths rather than disappearing; both panels retain independent visibility controls. Conversation, composer and operation results retain their own scrolling regions.
