# Power BI Script Visual Inventory — V3

Inventory native Python and R visuals in Power BI reports using local PBIX/ZIP archives or tenant-wide downloads. The script uses only Power BI REST APIs for online operations; it does not use the Fabric REST API or execute embedded scripts.

## Requirements

- Windows PowerShell 5.1 or PowerShell 7 (local scanning uses .NET ZIP and JSON support).
- For tenant mode only: `Install-Module MicrosoftPowerBIMgmt -Scope CurrentUser`.
- For tenant discovery: a Fabric administrator account with the required Power BI admin API permissions. Export also requires appropriate report/workspace/model permissions and download settings. Admin access alone does not grant export rights.

## Quick start

Run from the directory containing the script. Local mode does not authenticate or require the Power BI module. All files in a local batch share one output directory and two consolidated CSVs.

```powershell
# One file
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp\Test.pbix'

# Wildcards
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp\*.pbix'
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp\*.zip'

# Folder (both PBIX and ZIP)
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp'

# Folder and subfolders
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp' -Recurse

# Recursive wildcard (wildcards in filename)
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp\*.pbix' -Recurse

# Multiple inputs, mixed paths and patterns
.\Inventory-PowerBIScriptVisuals-v3.ps1 -LocalArchive 'C:\Temp\*.pbix','D:\Reports\*.zip','E:\Archive' -Recurse -OutputDirectory 'C:\Inventory'

# Entire tenant
.\Inventory-PowerBIScriptVisuals-v3.ps1

# Single tenant report (replace with your report GUID)
.\Inventory-PowerBIScriptVisuals-v3.ps1 -ReportId 'c758a303-4801-4333-b81d-fa627e7a5c26' -KeepZipFiles

# Reuse authenticated Power BI session
Connect-PowerBIServiceAccount
.\Inventory-PowerBIScriptVisuals-v3.ps1 -UseExistingSession -KeepZipFiles
```

## Parameters

| Parameter | Type / default | Usage |
|---|---|---|
| `-LocalArchive` | String array; none | Selects local mode. Accepts files, folders and wildcard patterns. Only `.pbix` and `.zip` files are scanned. Overlapping paths are deduplicated case-insensitively by full path. |
| `-Recurse` | Switch; off | Local only. Includes subfolders for folder inputs and filename wildcard patterns. Use a concrete parent directory for recursive wildcard searches. |
| `-OutputDirectory` | String; `.\PowerBI-ScriptVisualInventory` | Parent directory for a unique `Run-<GUID>` folder. Applies to both modes. |
| `-KeepZipFiles` | Switch; off | Tenant mode: retain downloaded ZIP archives. Local files are always retained regardless of this switch. |
| `-IncludeModelFirst` | Switch; off | Tenant mode: attempt explicit IncludeModel export first, then default export and LiveConnect. Without the switch, order is default export, LiveConnect, IncludeModel. Default export uses the official `Export-PowerBIReport` cmdlet. |
| `-ReportId` | GUID; none | Tenant only. Scan one report after tenant discovery. |
| `-UseExistingSession` | Switch; off | Tenant only. Reuse an authenticated Power BI PowerShell session. Otherwise the script calls `Connect-PowerBIServiceAccount`. |
| `-BatchSize` | Integer 1–5000; 500 | Tenant discovery page size. |
| `-MaxRetries` | Integer 0–10; 5 | Additional retries for transient HTTP failures and throttling on direct REST GET requests. Does not control the SDK export cmdlet. |

Do not combine `-LocalArchive` with tenant-only `-ReportId` or `-UseExistingSession`. Download and API tuning switches have no effect in local mode.

## Detection

- Enhanced PBIR: `Report/definition/pages/.../visuals/.../visual.json`, property `visual.visualType`.
- Legacy: `Report/Layout` (often UTF-16 LE without BOM); parse the layout and then each visual container's nested `config` JSON; inspect `singleVisual.visualType`.
- Native visual identifiers: `pythonVisual` (Python), `scriptVisual` and `rVisual` (R). For recognized visual types, the script reads literal provider values from `objects.script[].properties.provider.expr.Literal.Value` where present.
- Provider values are recorded without the surrounding single quotes. A single recognized provider takes precedence over the type mapping if they disagree. Unknown or conflicting providers are flagged and the type mapping is retained.
- This does not inventory Python/R Power Query transformations, arbitrary custom visuals, or embedded script text. It never executes scripts or exports their source code.

## Output

`ScriptVisuals.csv`: one row per detected native script visual. Columns: WorkspaceId, ReportId, ReportName, ReportUrl, PageId, PageName, VisualId, VisualType, Language, Provider, DetectionStatus, Format, ArchiveEntry, SourceFilePath.

DetectionStatus values: `Verified` (type and provider agree), `TypeOnly` (provider missing), `ProviderOverride` (recognized provider disagrees with type), `UnknownProvider` (unrecognized provider), `ProviderConflict` (multiple distinct providers). Review the last three statuses when auditing language classifications.

`ReportAudit.csv`: one row per attempted archive or tenant report, plus any failed local input discovery. Columns: WorkspaceId, ReportId, ReportName, Status, DownloadMode, Format, PythonCount, RCount, Error, ArchivePath, SourceFilePath.

| Status | Meaning |
|---|---|
| ScriptVisualsFound | Scan completed and detected native script visuals. |
| NoScriptVisuals | Scan completed without detecting native script visuals. |
| InspectFailed | Archive could not be completely inspected; do not treat as zero visuals. |
| DownloadFailed | Tenant download failed. |
| SkippedNonPBIX | Non-PBIX report skipped. |
| LocalDiscoveryFailed | Input path or enumeration failed. |

Counts are blank for failed or skipped reports. `SourceFilePath` identifies the original local file; tenant rows leave it blank. `ArchivePath` points to the original local archive or retained tenant ZIP. Tenant workspace/report IDs and URLs are unavailable for local inputs and left blank. Output is appended during the scan. Local files are read directly without renaming, extracting to disk, or modifying them.

## Troubleshooting and limitations

- Test local mode before attempting tenant downloads. ZIP files without recognizable report definitions are reported as inspection failures.
- If tenant downloads return HTTP 403, verify account/tenant, export scopes, workspace and model permissions, and tenant download settings. Try `Export-PowerBIReport` independently and inspect `Resolve-PowerBIError -Last`. V3 preserves the V2 export approach; it does not guarantee that prior tenant authorization failures are resolved.
- Some reports cannot be exported using the Power BI APIs. Review the audit CSV to establish coverage; an inaccessible report is not a negative finding.
- Tenant mode downloads report data to disk temporarily. Use a secured output directory; retained archives and CSV paths can contain sensitive information.
- The supplied sample archives were inspected separately: `TestPython.zip` contains one enhanced-format Python visual and `R_matrix_bubble_chart_example.pbix` contains one legacy R visual. PowerShell execution and live tenant testing were not available in the authoring environment.

## Microsoft documentation

- [Get Reports As Admin](https://learn.microsoft.com/en-us/rest/api/power-bi/admin/reports-get-reports-as-admin)
- [Export Report In Group](https://learn.microsoft.com/en-us/rest/api/power-bi/reports/export-report-in-group)
- [Export-PowerBIReport](https://learn.microsoft.com/en-us/powershell/module/microsoftpowerbimgmt.reports/export-powerbireport)
- [Download a report from the Power BI service](https://learn.microsoft.com/en-us/power-bi/create-reports/service-export-to-pbix)
