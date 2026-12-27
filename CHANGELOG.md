# Changelog

## [Unreleased]

### Changed

- Keep the names of lab objects that start with `CMCO-CANARY` out of the guide images. The capture leaves them out in the lab copy of the tool, and it saves no image that shows one.

### Fixed

- Never remove or change the capture lock of another owner.
- Keep the files of a running capture when the lock wait ends.
- Stop the processes of a capture that loses the lock.
- Keep app run output out of the guard tests.
- Remove test stubs correctly in Windows PowerShell 5.1.

## [2026.12.24.0056] - 2026-12-24

## 14 security and hardening fixes in Run Fix, SQL Server connections and exports

### Added

- Add a Cancel button for Run Fix. It stops the batch after the current step.
- Add the setting FixMaxScanAgeHours. Run Fix refuses a scan that is older than 24 hours.

### Changed

- Check each finding again before Run Fix deletes. A finding that is no longer true is skipped.
- Delete applications, deployments and automatic deployment rules by id, not by name.
- Validate the SQL Server certificate by default. Options has a setting for a lab certificate.
- Show an error that names the certificate problem when the SQL Server certificate fails.
- Log a warning when a saved SQL Server certificate trust is off now. Select the box again in Options.
- Delete an expired maintenance window in one step, after a check of its id.
- Check old application revisions again before Run Fix deletes them.
- Add a quote before a CSV cell that starts like a formula.
- Replace the CSV file in one step, so an interrupted export keeps the old file.

### Fixed

- Restart the tool correctly when its folder name has a space.
- Keep a lone minus or plus sign in a CSV cell without a quote.
- Show only the write error when a CSV export path has an illegal character.

## [2026.12.19.0055] - 2026-12-19

## Three new checks cover SUP services and Distribution Points

### Added

- Add UPD-06: find stopped Software Update Point services and start them.
- Add DPT-03, optional: find Distribution Points with Windows LEDBAT off.
- Add DPT-04, optional: validate all content on a Distribution Point.

### Changed

- Write check names, scan area names and labels in Title Case.
- Update the guide images.
- Update the shared library.

## [2026.12.14.0054] - 2026-12-14

## A separate account for the site database

### Added

- Add the setting Site Database Account: signed-in, another Windows account or SQL login.
- Use the account for the Client Health and Inactive Devices views.
- Store the site database password encrypted for the current Windows user.
- Refuse the site database connection when the account of the site is not known.
- Pause the timed site database read after a refused sign-in. Refresh All retries.

### Changed

- Retake the guide images with the current application.

## [2026.12.12.0053] - 2026-12-12

## 2 changes: error text in UPD-03 and the place of Export Inventory

### Fixed

- **Export Inventory** is on the first toolbar row, beside the other export buttons. It was on a second row under **Scan**. In a narrow window the export buttons go onto a second line, so none is cut off.

### Changed

- Update the shared library copy. It can give the text of an error code.
- UPD-03 shows the last error code of an automatic deployment rule as hexadecimal, with the text of the code when it is known.

## [2026.12.12.0052] - 2026-12-12

## 3 checks added: PKG-02, PKG-03 and TSQ-07

### Added

- Add check PKG-02: a package with programs that no deployment, task sequence or other program uses.
- Add check PKG-03: a program whose run-another-program-first chain is broken.
- Add check TSQ-07: a task sequence with no deployment that no other task sequence runs.
- PKG-02 and TSQ-07 do not report an object with no change date, and a task sequence outside the account's security scope still counts as use.

## [2026.12.12.0051] - 2026-12-12

## 52 tooltips reworded or added in Site Hygiene

### Changed

- Reword 12 tooltips so they use the same words as the other tools.
- Add tooltips to 40 controls that had none.
- Say "dialog" in the tips of the dialog buttons, and name ConfigMgr in the ID tip.

## [2026.12.10.0050] - 2026-12-10

## 1 CSV with every application, package, task sequence and collection reference

### Added

- Export the SMS Provider inventory of applications, packages, task sequences and collection references to one CSV.

### Changed

- Update the shared library copy to 2026.12.08.0134.

## [2026.12.07.0049] - 2026-12-07

## 0 internal references left in the lexicon copy

### Changed

- Remove internal references from the lexicon copy.
- Load the shared library under a portable PowerShell 7.

## [2026.12.07.0048] - 2026-12-07

## Drops 6 more secret names when site data is copied

### Changed

- Drop six more secret names from the shared site file copy.

## [2026.12.05.0047] - 2026-12-05

## 9 fixes: the connection works with a site saved twice

### Fixed

- Connect when the ConfigMgr console saved one site twice.
- Keep a drive for the other form of the server name only when confirmed.
- Name the site server in the connection log line.
- Refuse a connection to another site than the one asked for.
- Reconnect when the site drive names another server than the provider.
- Write the shared site file from one process at a time.
- Report a save that could not update the shared site file.
- Retry old site data after a conflict, and keep files already copied.
- Write a warning to the log when settings are not saved completely.

## [2026.12.02.0046] - 2026-12-02

## 9 audit defects fixed

### Fixed

- Report each relationship check as skipped when the relationship read fails.
- List loops and separate chains in the relationship trees.
- Keep a failed or unauthorized query from counting as a deleted application in SUP-01.
- Skip the SUP-01 fix when a query fails or the scope is limited.
- Enable a disabled application in the SUP-03 and DEP-03 fixes and check the result.
- Rename the dependency inventory status Missing Content to No Content Reported.
- Treat the All scope as unlimited only with a role that can read applications.
- Add the Not Visible inventory status for references the account cannot see.
- Report SUP-01 and DEP-01 as Info, without a fix, for accounts with a limited scope.

## [2026.12.01.0045] - 2026-12-01

## 8 changes: Run Fix keeps the window open

### Fixed

- Keep the window open and block Options while Run Fix changes the site.
- Enter the site drive again when an earlier action left the location on another drive.
- Report an error that a site action writes without stopping, with the finished steps.
- Stop the queued items when a read-only action is cancelled.
- Reject a handoff that is too deep to check or is an array.
- Read and write a handoff file for a relative path.
- Dispose an abandoned background pipeline after it stops.

### Added

- Add tooltips for the scan area check boxes in Options.

## [2026.11.25.0044] - 2026-11-25

### Fixed

- Remove a broken supersedence rule of a retired application: the fix reinstates it, edits it, retires it again.
- Name the exact reason when a retired application with a deployment keeps its broken supersedence rule.
- Write the full failure to the log file when a fix fails: step, every exception, error id.

## [2026.11.22.0043] - 2026-11-22

### Changed

- Keep reports, history and site settings per site under the data folder.

## [2026.11.20.0042] - 2026-11-20

## 1 fix: APP-07 on retired applications

### Fixed

- Fix the APP-07 fix for a retired application.

## [2026.11.20.0041] - 2026-11-20

## 8 changes: retired and superseded application checks

### Added

- Retired and superseded applications. Check SUP-04 (supersedence target retired) and DEP-04 (dependency target retired) now have fixes with the supported cmdlets `Set-CMApplicationSupersedence -RemoveSupersedence` and `Remove-CMDeploymentTypeDependency`. Each fix also deletes the old revisions that its change makes (a revision that another object uses stays).
- New check APP-07: a retired application that still supersedes or depends on an application; the fix removes those rules. A rule to a retired target stays with SUP-04 and DEP-04, so one situation is one finding.
- New check APP-08: a superseded application with no deployment, dependency, task sequence or stale reference row qualifies for deletion; the fix removes the rule of its replacement and deletes it. A retired superseded application is left to SUP-04.
- New check TSQ-05: a task sequence with a step that installs a retired or superseded application (task sequence name and package ID, the application). No fix: a task sequence is never edited from here. The reference rows leave out a retired application, so the task sequence read now also reads the steps of each task sequence, one read each, but only when a retired or superseded application has a task sequence that names it (`NumberOfDependentTS`).
- New check TSQ-06: stale reference rows, the reference rows that the site returns for a task sequence that it does not return. They come from the query that the task sequence read already makes.
- Show Blockers: a button that lists every object that refers to the selected application (deployments, task sequences also nested, dependencies, supersedence rules, stale references). It reads nothing from the site.
- New check DPL-06: a deployment created more than 365 days ago (the age is a setting in Options). Review only; nothing is deleted. A deployment that DPL-03 already reports is left to DPL-03.

- Add Fix Supersedence for check SUP-01 (a supersedence that points at a deleted application). The window lists each application and deployment type with the reference that goes, removes the references after you select Remove References and runs the check again on the changed applications. Cancel changes nothing. The log has a line for each change with the names of the application and the deployment type, and the counts.
- The fix deletes the old revisions that its own change creates (a check box in the window, on by default), so that check APP-05 does not report them. It touches only the applications that it changed, and it keeps a revision that the site refuses to delete and says so.
- The cmdlets `Set-CMApplicationSupersedence -RemoveSupersedence` and `Remove-CMDeploymentTypeSupersedence` need the deleted application, so the fix edits the application document of the superseding application with the serializer of the console. It refuses when the serializer is not the one of the console, and it does not write when the edited document differs from the original in anything but the removed rules. It writes no file of the removed data.
- Add checks APP-07 and APP-08 for retired and superseded applications.
- Add checks TSQ-05 and TSQ-06 for task sequence steps and stale reference rows.
- Add check DPL-06 for deployments older than a configurable age.
- Add Show Blockers to list every object that refers to an application.
- Add Fix Supersedence for check SUP-01.
- Add fixes for checks SUP-04 and DEP-04.

### Changed

- Change window text, log messages and guide to use ConfigMgr terms.
- Add tooltips to 21 controls.

### Fixed

- Stop the guide capture tool from stopping processes by command-line pattern.

## [2026.11.18.0040] - 2026-11-18

## 10 changes: configured SQL timeout, per-collection skip, 1080p layout

### Changed

- Open at the 1080p work area with compact buttons, grid rows and sidebar buttons.
- Share free height between each list and its detail pane; no fixed pane heights.
- Capture the guide maximized, with one verdict for the check and capture.
- Add layout tests for density and vacant space, and a guard for produced guide images.

### Fixed

- Draw grid column headers in the case of their text (Title Case), not in capitals. A window test reads the drawn header text of every view in both themes.
- Capture tool waits for the alert toast to leave before it shoots a live view, and the produced-images list holds only guide images.
- Guard the buttons of the vendored SuiteCommon dialogs: the check no longer skips them, and the vendored SuiteCommon gives its dialogs ThemedButtonStyle.
- Vendor SuiteCommon with the atomic settings save: the settings file is written to a temp file and replaced in one step, so a failed write cannot leave it truncated.
- Capture tool lock follows D-16: the lock text is owner|pid|start, a lock is stale only after 30 minutes with no running owner process, a live owner lock is never removed, a removed lock is reported, and the holder refreshes it.
- Use a configured query timeout for the site database reads (preference SqlQueryTimeoutSeconds, default 300 s, 0 for no limit) and skip only the collection that cannot be read when it reads schedules and maintenance windows, with a note.

## [2026.11.15.0039] - 2026-11-15

## 15 disabled controls now dim

### Changed

- Treat disabled controls as exempt from 4.5:1 text contrast and require them to look dimmed.
- Dim disabled text boxes, combo boxes and detail panes, which showed no change.

## [2026.11.15.0038] - 2026-11-15

## 52 images retaken: 49 guide images and 3 README images

### Added

- Close stray windows after every window test, with a guard that checks the cleanup.
- Check the body, inputs and title bar of every dialog against the theme.
- Measure blue and neutral dialog buttons in every state, and judge pressed and hover.
- Take the exclusive lab lock in the guide capture, with a guard test.
- Map the three README images to guide images, with a sync script and a guard test.

### Changed

- Refresh the vendored SuiteCommon library with the light blue inactive title bar and button templates.
- Give the Options dialog buttons the shared templates, so pressed buttons stay blue.
- Measure the title bar contrast with the caption text of each state.

## [2026.11.14.0037] - 2026-11-14

## 49 guide images retaken with 1 px button borders

### Added

- Add the window test for the hover, focus and pressed states of the buttons in both themes.
- Add the window test for the title bar, the title text and the buttons of every dialog in both themes.
- Add the Title Case guard for the titles, headers and labels of the window and the dialogs.
- Refresh the vendored SuiteCommon library to release 2026.11.14.0086.

### Changed

- Show the Run Fix confirmation buttons with 1 px borders, not 2 px borders in the text color.
- Share one window test session across the window test files.
- Show the list entries All Kinds, All Statuses, 7 Days, 30 Days and 90 Days in Title Case.
- Retake the 49 guide images; the capture reopens list popups that fail to draw.

## [2026.11.14.0036] - 2026-11-14

## 1 px gray borders on every button in both themes

### Fixed

- Show button borders at 1 px in gray, not in the text color.
- Add guards for button styles, muted text brushes and the dialog theme call.
- Make the PowerShell sources and the files they read plain ASCII.
- Add the encoding guard.

## [2026.11.14.0035] - 2026-11-14

## 4.5:1 or more contrast on the inactive title bar in both themes

### Fixed

- Show the inactive title bar text at 4.5:1 contrast or more in both themes.
- Show text boxes, combo boxes and grid headers with the shared border and disabled-text styles.
- Let the window tests show their windows at 80,80 when SUITE_VISIBLE_WINDOWS is 1.
- Refresh the vendored SuiteCommon library to release 2026.11.13.0083.

## [2026.11.13.0034] - 2026-11-13

## 1 footer style for the status text and the site text

### Added

- Show the site code and the SMS Provider in the footer as one text, for example `Site MCM`, a middle dot, and `cm01.contoso.com`. The footer shows `Site not set` while a value is empty. Select the text to open Options.
- Add a guard test for the footer: one status element, no font setting on it, the footer calls, and no editable site field outside Options.

### Changed

- Replace the bold SMS Provider and Site Code boxes in the footer with the one footer style of SuiteCommon. The status text no longer sets its own font size.
- Refresh the vendored SuiteCommon library to release 2026.11.13.0082.
- Retake the user guide images and the README screenshots.

### Fixed

- Show page headers, status and About text in the normal weight, not bold.
- Add a guard test that fails when text other than a field title is bold.

## [2026.11.12.0033] - 2026-11-12

## Buttons and field titles readable in both themes

### Fixed

- Show white text on blue buttons in the light theme.
- Raise the dark theme button border contrast to 3:1.
- Remove raw exception text from the window. The log file keeps it.

### Changed

- Use one shared themed style for every button.
- Show field titles in bold 14 pt and field values in normal weight.
- Retake the guide images.

### Added

- Add guard tests for the button style, the contrast pairs and the exception text.

## [2026.11.07.0032] - 2026-11-07

## Window tests need 1 opt-in and no host check

### Changed

- Run window tests only when the SUITE_ALLOW_WINDOW_TESTS opt-in is set.
- Print one skip line when the opt-in is not set.

## [2026.11.07.0031] - 2026-11-07

## 11 fixes and a test suite

### Fixed

- The window opens at 1024 pixels wide. The minimum width was 1100. The action bar of the Live views fits at that width; Copy Summary ran off the window and the filter box could shrink to nothing.
- The hint text in the Options dialog meets the 4.5:1 contrast in the light theme.
- CSV and HTML export of the Live views and of Relationships works. It failed with a binding error.
- Suppressed findings stay suppressed after a restart. The suppression file was never read. The fix is in the shared SuiteCommon (2026.11.07.0075); the app needs no change to its file. Earlier versions wrote the suppressions as `Keys` in `SiteHygiene.suppressions.json`, and the app reads the same name, so no migration is needed.
- The HTML export of the Live tables encodes markup in names.
- Fix scripts keep a name with a curly apostrophe inside one literal. A name could end the quoted text.
- Fix scripts select an object by its exact name. The characters `[ ] * ?` in a name no longer act as a pattern.
- COL-10 Run Fix removes the maintenance window by its exact name. A window named with a pattern character could remove a second window.
- Run Fix runs a script one statement at a time and stops at the first error, also when a command says `-ErrorAction Continue`. No later statement runs.
- CSV export of an empty table keeps the column names.
- Fix guidance stays on one line when a name holds a line break. A name could add a runnable line.
- MNT-01 Run Fix enables the cleanup task with `Set-CMSiteMaintenanceTask -Name` on the connected site. The old script held the placeholder `-SiteCode '<site>'` and could not run.
- MNT-02 and REL-01 show guidance only. The backup task needs a backup destination, and the manufacturer name is not in the site data. Their scripts held placeholders (`<site>`, `<manufacturer>`) that Run Fix would have sent to the site. The finding text says why.
- COL-03 guidance names `-CollectionId`. The cmdlet has no `-Id`.
- An unknown collection reference type shows as `type<n>`. It showed `type0`.

### Changed

- Refresh the vendored SuiteCommon to 2026.11.07.0075.

### Added

- `Invoke-Checks.ps1`, the CI workflow, and a Pester suite for the module, the window, the script logic and the lab write path (`Tests/TESTPLAN.md`).
- `Invoke-HygieneFix` supports `-WhatIf`.

## [2026.11.07.0030] - 2026-11-07

## 1 fix and a user guide

### Fixed

- Show the Inventory and Tree tab headers of the Relationships view in the theme text color. They were dim and hard to read.

### Added

- Add the user guide (docs/index.md) with images of the running window.
- Add tools/guide-capture, one command that regenerates every image of the guide on a lab computer.

## [2026.10.12.0029] - 2026-10-12

## 1 fix

### Fixed

- Various bug fixes.

## [2026.10.12.0028] - 2026-10-12

## 1 PowerShell 7 fix

### Fixed

- Keep the PowerShell 7 module roots when the tool runs under PowerShell 7.

## [2026.10.11.0027] - 2026-10-11

## 1 window fix

### Fixed

- Double-click the title bar to maximize or restore the window.

## [2026.10.11.0026] - 2026-10-11

## 1 suite update notice

### Added

- Show a notice when a newer suite release is available; the launcher installs it.

All notable changes to Site Hygiene are documented in this file.

## [2026.10.07.0025] - 2026-10-07

### Changed

- Sync the shared SuiteCommon module to 2026.10.07.0049.

## [2026.10.03.0024] - 2026-10-03

## Relationships: 1 of 1 broken supersedence detected on a live site, 0 before

### Fixes

- Find supersedence and dependency relationships; earlier scans found none on a real site.

### Changed

- Update the shared SuiteCommon module to 2026.10.02.0045.

## [2026.09.29.0023] - 2026-09-29

## Live views: 0 false zero counts when a read fails

### Fixes

- Keep a failed Live read out of the counts, history, and alerts.
- List clients that have no contact on record as inactive.
- Keep Trends open when the history holds a value that is not a number.
- Recover the history file when it exists but is empty.
- Match distribution point status when the provider returns a bare server name.

### Features

- Connect to a SQL Server with an untrusted certificate; on by default, set in Options.

## [2026.09.29.0022] - 2026-09-29

## Live views: 0 clipped headers or detail lines in either theme

### Fixes

- Show the full Targeted and In Progress headers on Deployments.
- Show every detail line on the Live views without scrolling.
- Hide the filter box on Summary and Trends instead of showing it disabled.
- Draw the Trends chart in the theme accent color.

## [2026.09.28.0021] - 2026-09-28

## Live views: 0 crashes on view switch, 5 fewer WinRM sessions per refresh

### Fixes

- Stop the Live views from closing the app before the first refresh.
- Stop a view with exactly one row from closing the app.
- Count a single failed deployment, critical DP, or critical site item.
- Raise the alert when exactly one site item or DP is critical.
- Refresh a site that has no deployments.

### Changed

- Read Live WMI data over the scan's provider connection; WinRM is not needed.
- Show elapsed time for each refresh step.
- Update the shared SuiteCommon module to 2026.09.27.0037.

## [2026.09.25.0020] - 2026-09-25

## Two suite tools fold into this one: 10 new views

### Features

- Add a Live group: deployments, content, distribution points, client health, inactive devices, site health, trends.
- Refresh the Live views on demand or on a timer; pause and resume the timer.
- Raise a local alert when a live metric crosses a threshold.
- Keep 180 days of live metric history and chart it per metric.
- Add a Relationships inventory list with every supersedence and dependency, healthy rows included.
- Filter the relationship list by kind, status, and text; export it to CSV and HTML.
- Import settings and history from a ConfigMgr Health Dashboard install found beside the tool.
- Add an optional pause between provider calls during a scan.

### Changed

- Update the shared SuiteCommon module to 2026.09.25.0033.
- Read task sequence install settings from the relationship pass instead of extra provider reads.
- Export the active view from every view, not only Findings.
- Add SQL Server, refresh, and alert settings to Options.

## [2026.09.21.0019] - 2026-09-21

### Added

- Flag applications that hold old revisions, with a fix that deletes them (APP-05).
- Flag applications in a task sequence without the task sequence install setting (TSQ-03).
- Flag applications in a task sequence with content on no distribution point (TSQ-04).

### Fixed

- Keep the New flag, the resolved list, and suppressions correct after an application edit.

### Changed

- Update the shared SuiteCommon module to 2026.09.21.0032.

## [2026.09.21.0018] - 2026-09-21

### Fixed

- Use the site code and provider from the suite launcher when the tool has none saved.

### Changed

- Update the README screenshot.

## [2026.09.21.0017] - 2026-09-21

### Changed

- Describe the tool by what it does in the README and the script synopsis.
- Update the shared SuiteCommon module to 2026.09.21.0031.

## [2026.09.20.0016] - 2026-09-20

### Changed

- Use the product name Configuration Manager in the application, the README, and the changelog.

## [2026.09.20.0015] - 2026-09-20

### Changed

- State in the README and the About pane that Run Fix runs a script after confirmation.
- State the rights that Run Fix needs in the README requirements.
- Update the shared SuiteCommon module to 2026.09.18.0030.

## [2026.09.18.0014] - 2026-09-18

### Changed

- Read six device columns with one query instead of every device column.
- Read task sequence references with one query instead of one read per task sequence.

## [2026.09.18.0013] - 2026-09-18

### Added

- Flag required deployments that target a built-in all-resources collection (DPL-04).
- Flag deployments of a disabled task sequence or program (DPL-05).
- Flag update groups over the 1000-update deployment limit (UPD-04).
- Flag deployment packages that hold content for expired updates (UPD-05).
- Flag distribution points in no boundary group (DPT-01).
- Flag distribution point groups with no members (DPT-02).
- Flag configuration baselines deployed nowhere (CFG-01).
- Flag configuration items in no baseline (CFG-02).
- Flag custom client settings deployed to no collection (CFG-03).
- Flag drivers in no driver package or boot image (DRV-01).
- Flag administrative users whose directory account is deleted (SEC-01).
- Flag one-time maintenance windows that ended in the past (COL-10).
- Add six scan areas and four category filters for the new checks.

### Changed

- Change the version number to the release date plus a build number.
- Update the shared SuiteCommon module to 0.5.5.

## [0.9.3] - 2026-09-18

### Added

- Flag collections whose last full or incremental evaluation ran longer than five seconds (COL-04).

## [0.9.2] - 2026-09-18

### Added

- Flag content that failed on one or more distribution points (CNT-01).
- Flag content still distributing more than two days after its last update (CNT-02).
- Flag deployed applications and packages whose content is on no distribution point (CNT-03).
- Add a Content distribution area to the scan scope and a Content category filter.
- Add a screenshot to the README.

## [0.9.1] - 2026-09-18

### Fixed

- Run collection settings, dependency, and collection reference queries without remote WMI rights.
- Show one timestamp on warning lines in the log pane.

## [0.9.0] - 2026-09-18

### Added

- Choose which site areas a scan covers under Options > Scan scope.
- Cancel a running scan from the progress overlay.
- Show each dataset's row count and duration in the log pane, console, and log file.
- Show elapsed time and per-object progress on the progress overlay.

### Changed

- Read collections with one query instead of one read per collection.
- Read application deployments with one query instead of one read per deployment.
- Read collection schedules only for custom collections that have a full-update schedule.
- Skip the application definition read unless the relationships area is selected.
- Count collection dependency references when deciding whether an empty collection is unused.
- Leave the rescan-delta baseline unchanged after a scoped scan.

## [0.8.1] - 2026-09-04

### Changed

- **Vendored `SuiteCommon` 0.4.3.** The module repairs the process
  PSModulePath at import: a Windows PowerShell process launched from
  PowerShell 7 inherits the 7.x module directories, and the background
  runspace opened later autoloaded a Microsoft.PowerShell.Utility without
  Get-FileHash or ConvertFrom-Json, so background operations failed with
  an unrelated "term not recognized". A background runspace whose module
  import fails is disposed and the original error thrown instead of being
  returned as an opened but unusable worker.

## [0.8.0] - 2026-08-27

### Added

- **Collection evaluation deep-dive** (five new checks, per the Learn
  collection best-practices and collection-evaluation docs):
  - `COL-05` incremental collection with a sub-daily full evaluation
    schedule - the full update is only a backup; executable fix drops
    the collection to incremental-only (`-RefreshType Continuous`).
  - `COL-06` direct-rule-only collection with a scheduled evaluation
    and a non-incremental limiting collection - the schedule re-computes
    an identical result; executable fix sets `-RefreshType Manual`.
  - `COL-07` include/exclude reference chain deeper than the threshold
    (default 3), with the measured depth as evidence and the WQL
    subselect rewrite as guidance.
  - `COL-08` circular collection reference across limiting, include,
    and exclude edges (Error) - evaluation loops that hammer the site
    database.
  - `COL-09` full-update start-hour hot spots (default 10 collections
    sharing a start hour).
  The collection dataset now carries rule composition and full-update
  schedule fields; the reference graph builds from data already loaded,
  with zero extra provider round-trips. Built-in SMS collections are
  exempt. New thresholds `ColRefDepthMax` and `ColFullEvalHotSpotCount`.

## [0.7.0] - 2026-08-26

### Added

- **Bulk fixes.** Run Fix now accepts a multi-row selection: one
  confirmation dialog lists every script it will run, execution proceeds
  sequentially on the background runspace, and each row is marked Fixed
  or Failed individually. Display-only and already-fixed rows are
  excluded from the runnable set automatically.
- **Rescan deltas.** Each scan saves its findings to
  `SiteHygiene.lastscan.json` and diffs against the previous file:
  first-seen findings are flagged in a New column, resolved findings are
  logged by check and object, and a missing or malformed previous file
  degrades to "baseline recorded" instead of failing the scan.
  `SiteHygieneCommon` 0.7.0 adds `Save-HygieneScanResult`,
  `Read-HygieneScanResult`, and `Get-HygieneScanDelta`.

## [0.6.0] - 2026-08-26

### Added

- **Per-finding fix execution.** A Run Fix button executes the selected
  finding's fix script against the connected site after a confirmation
  dialog that shows the exact script. Execution runs on the background
  runspace from the CM site drive; the script is logged before execution
  and the outcome after, and the grid marks the finding Fixed or Failed.
  Display-only fix guidance (comment-only scripts) never enables the
  button. `SiteHygieneCommon` 0.6.0 adds `Test-HygieneFixExecutable`
  and `Invoke-HygieneFix`.

## [0.5.1] - 2026-08-17

### Fixed

- Completed dataset-failure gating for task-sequence references,
  dependency targets, package programs, collection settings, and device
  cleanup-task state; incomplete input can no longer produce cleanup
  findings from those checks.
- `TSQ-01` now validates the task sequence's separately stored
  `BootImageID`, not only its `References` collection.
- `DEP-05` is now an informational inventory signal that explicitly
  recognizes valid contentless script deployment types and offers no
  automatic remediation.
- Failed background-runspace bootstrap now disposes the unusable runspace
  and throws the original initialization error instead of returning an
  opened but broken worker.
- Timed-out `APP-04` probe pipelines are retained and reaped after their
  asynchronous stop completes.

## [0.5.0] - 2026-08-16

### Changed

- **Provider contracts corrected against the documented WMI classes.**
  `DPL-01` now keys on `ExpirationTime` alone (`SMS_ApplicationAssignment`
  has no enable flag, so the old gate silently disabled the check).
  `UPD-01` computes its ratio from the documented expired count only;
  superseded presence is a boolean on the provider and now colors the
  evidence instead of inflating the percentage. `TSQ-01` learns OS images
  and OS upgrade packages, so `ImagePackageID`/`InstallPackageID`
  references stop reading as deleted content. `DEP-05` claims what
  `HasContent` actually means - the dependency target carries no
  content - at Warning, instead of asserting distribution state it never
  queried.
- **`UPD-02` is removed** (23 core-register checks; 33 total including
  the ten relationship checks). It joined update packages
  against `SMS_DeploymentSummary.PackageID`, which the provider documents
  as the 2007-era program identifier; the check would have reported
  modern update packages as unused and offered a deletion script.
- **A failed dataset now skips its checks instead of feeding them.**
  Every collection failure lands in `FailedDatasets`, and the scan
  replaces each dependent check with a visible skip finding - a lost
  deployment query can no longer make applications, packages, and
  collections read as unreferenced with deletion scripts attached.
- **`APP-04` probes with a real timeout and an Unknown verdict.** A
  content source that does not answer is reported as unknown-from-this-
  workstation at Info rather than missing, and a stalled SMB path can no
  longer hang the scan; verdict wording is scoped to the workstation
  since the site server may have rights this session lacks.
- **Fix scripts use real cmdlets** (`Invoke-CMSoftwareUpdateAutoDeploymentRule`,
  `Resume-CMApplication`).
- **Version metadata is single-sourced** from the module manifest: the
  title-bar version and About pane render from it, and a test fails the
  build when the manifest, changelog headline, and script header
  disagree.
- Pester suite is now tracked in the repository (fixtures are synthetic;
  packaging continues to exclude tests from release zips).

## [0.4.0] - 2026-08-16

### Changed

- **Window chrome, theming, dialog theming, window-state persistence,
  and the background-runspace lifecycle now come from the vendored
  `SuiteCommon` module** (0.3.0); this tool's non-blocking teardown
  pattern (BeginStop into a reaped graveyard, CloseAsync at exit) is now
  the shared implementation every suite tool uses. Behavior gains from
  the shared chrome: hook state no longer leaks on window close, and a
  maximized close persists the pre-maximize geometry.

## [0.3.0] - 2026-08-14

### Added

- **The remaining five check families, completing the 24-check register.**
  Devices: `DEV-01` inactive clients beyond threshold (severity depends
  on whether discovery cleanup tasks would purge them), `DEV-02`
  duplicate records by name and by cross-name SMBIOS GUID collision,
  `DEV-03` clients behind the newest client version. Boundaries:
  `BND-01` boundaries in no group, `BND-02` groups with no site systems,
  `BND-03` overlapping IP-range boundaries. Task sequences: `TSQ-01`
  references to deleted content, `TSQ-02` custom boot images and driver
  packages nothing references (default boot images excluded). Updates:
  `UPD-01` update groups over the expired/superseded ratio threshold,
  `UPD-02` update deployment packages no deployment references, `UPD-03`
  ADRs erroring (Error), disabled (Info), or enabled-but-stale
  (Warning). Site: `MNT-01` recommended cleanup tasks disabled, `MNT-02`
  the Backup Site Server task disabled. New thresholds:
  `InactiveDeviceDays` (90), `SugExpiredPctThreshold` (30),
  `AdrStaleDays` (45).
- **Category filter** gains Devices, Boundaries, Task Sequences,
  Updates, and Site.

## [0.2.0] - 2026-08-14

### Added

- **Relationship checks, absorbed from the supersedence-auditor tool.**
  A second bulk application pass parses each app's `SDMPackageXML`
  in-memory - one provider call for the whole site, no per-app
  round-trips - and eleven new checks run over the result: `SUP-01..04`
  (orphaned, circular, disabled-source, retired-target supersedence),
  `DEP-01..05` (orphaned, circular, disabled, retired, and
  content-less dependency targets), `REL-01` (relationship participants
  without manufacturer metadata), and `APP-04` (deployment-type content
  source folders missing or unreachable). This reaches full parity with
  the standalone auditor's Broken Rules coverage. Supersedence and
  dependency rules have no removal cmdlet, so those fix scripts are
  console guidance.
- **Suppression list.** Suppress and Unsuppress buttons on the Findings
  view hide accepted findings from future scans (multi-select
  supported); a "Show suppressed" toggle brings them back. Keys persist
  in `SiteHygiene.suppressions.json` beside the tool.
- **Relationships view.** Supersedence chains and dependency trees
  rendered as a tree with per-node health glyphs (missing or retired
  targets, disabled or content-less applications, circular references
  annotated in place). Selecting a node shows the application's
  relationship standing. This completes the absorption of the standalone
  supersedence-auditor tool's surface.

### Changed

- Scan flow gains the relationship collection step; if it fails, the
  relationship checks are skipped with a Summary-view note instead of
  failing the scan.
- Findings grid allows multi-select for bulk suppression.

## [0.1.0] - 2026-08-14

First release: a read-only Configuration Manager hygiene scanner.

### Features

- **Ten checks with stable IDs** across four families: applications
  (APP-01 unused, APP-02 retired-but-deployed, APP-03
  superseded-but-deployed), packages (PKG-01 unused), collections
  (COL-01 dead, COL-02 deployment-to-empty, COL-03 incremental ceiling),
  deployments (DPL-01 expired, DPL-02 past-deadline failures, DPL-03
  available with no takers). Thresholds (age windows, ceiling, failure
  percentage) are tunable with sensible defaults.
- **One-pass prefetch, pure checks.** A single collection pass pulls the
  bulk `Get-CM*` datasets plus two read-only CIM queries; every check
  runs as a pure function over that data. A dataset that fails to load
  degrades to an empty set with a Summary-view note naming the check it
  affects instead of killing the scan.
- **Evidence-first findings.** Every finding carries severity, the
  object, the evidence sentence that produced it, a recommendation, and
  the exact PowerShell a fix would take - displayed, never executed.
- **Findings and Summary views** with text / category / severity
  filtering, severity glyphs, and a detail pane.
- **CSV and HTML export** of the filtered findings; the HTML report
  color-codes severity and HTML-encodes all site-derived text.
- **Shared core.** Logging, CM connection management, and settings
  persistence come from the vendored `SuiteCommon` module
  (`Lib\SuiteCommon`), shared across the tool suite.
