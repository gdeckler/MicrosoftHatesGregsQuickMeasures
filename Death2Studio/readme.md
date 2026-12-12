# Death2Studio 0.4.7

Death2Studio is a Windows x64 tool for writing DAX queries, exploring Power BI semantic models, inspecting results, and measuring query performance. The desktop app uses Rust and egui. Its bundled .NET companion uses ADOMD.NET and Analysis Services Management Objects.

## Install and connect

**Power BI Desktop integration.** Run the Windows x64 setup EXE with administrator privileges. It installs the app, command-line tool, companion, runtimes, Start menu shortcut, and External Tools registration. Fully close and reopen Power BI Desktop after installation. Open a report with a local semantic model, then choose **External Tools → Death2Studio**. The app connects to the model Power BI supplies and automatically looks up the report title. The local model selector shows the report and its server address and port when available. An untitled or undiscoverable report appears as a local model with its address. The connection label’s tooltip and context menu expose the underlying catalog and server.

**Portable app.** Extract the entire Windows x64 ZIP into a single folder and launch `Death2Studio.exe`. Select an open report in the local model selector and click **Connect**. Use **Refresh** if you opened another report after Death2Studio started. You can also enter the port directly. Keep the companion and the runtime files alongside the desktop app.

**Remote models.** Choose **Connect to server**, enter a tabular server, Azure Analysis Services endpoint, or Power BI XMLA endpoint, and optionally specify a catalog. Access depends on your account, endpoint configuration, and permissions. Select another catalog from the connection line when several are available.

**Upgrade or uninstall.** Run a newer setup over the installed version. For removal, uninstall Death2Studio from **Windows Settings → Apps → Installed apps**. Setup removes its Power BI registration during uninstall. Reopen Power BI Desktop to reload the ribbon. [Microsoft’s External Tools registration documentation](https://learn.microsoft.com/en-us/power-bi/transform-model/desktop-external-tools-register)

## Run and edit a DAX query

Try this query to verify a connection without relying on any table or measure in the model.

```dax
EVALUATE
ROW ( "Status", "Connected" )
```

Click **Home → Run** or press **Ctrl+Enter**, then open **Results**. The result grid previews the first 1,000 rows of each result set. Select a result set before exporting the full rows.

- Double-click or drag the divider immediately above **Results** to reset or change the editor height.
- Use the toolbar beside **Query** for Cut, Copy, Paste, Undo, Redo, case conversion, line comments, and comma placement. **Debug commas** switches between leading and trailing commas for the selection or whole query. Comment and Uncomment act on the current line or selected lines.
- Type in the editor or press **Ctrl+Space** to see suggested model fields, variables, and common DAX functions. Use the arrow keys to select and **Enter** or **Tab** to insert. **Esc** dismisses the list. The editor shows signatures for common functions and flags unresolved qualified fields on known model tables in queries without a `DEFINE` block.
- **Format query** sends selected DAX, or the whole query when there is no selection, to SQLBI’s online formatter. It needs internet access. [SQLBI DAX Formatter](https://www.daxformatter.com/)
- **Home → Find / Replace** or **Ctrl+F** opens case-sensitive search and replacement. **Home → Query builder** lets you select model fields and measures to generate a query you can inspect and edit.
- The theme button near the upper-left switches between light and dark. Death2Studio remembers this preference locally.

## Tabs, workspaces, and Query Library

| Action | Shortcut |
| --- | --- |
| New query tab | Ctrl+N |
| New query with the current connection | Ctrl+Shift+N |
| Open a DAX file in its own tab | Ctrl+O |
| Save the current DAX file | Ctrl+S |
| Close the current tab | Ctrl+W |

Each tab has its own model session, results, and traces. **File → Save workspace** saves the open query tabs, their text, and layout to a `.d2workspace` file. **Open workspace** adds the saved tabs to your current window. Choose the model you want to use with a restored tab. When launched from Power BI, Death2Studio connects the active tab to the model Power BI supplied.

**File → Restore tabs on startup** is on by default. It recovers the most recent saved session, including unsaved DAX, the active tab, and editor layout. Turn it off to start with a fresh tab and stop recording recovery snapshots. You can still open saved DAX files and named workspaces. Save anything you want to keep before closing a window with recovery disabled.

### Save and reuse a query

1. Put the DAX you want to reuse in the active editor tab. The library saves the entire query.
2. Click **Home → Query library**. The same command is available under **File**.
3. Enter a **Title**, such as `Sales by month`. Optionally add **Tags**, such as `sales, monthly`, and click **Save to library**.
4. Under **Saved queries**, search by title, tags, or DAX text. Use **Preview DAX** to inspect the query.
5. Click **Open in new tab**. The new tab inherits the current model connection when available. Edit or run the new copy as needed.

Saved library queries are stored locally under `%LOCALAPPDATA%\Death2Studio\snippets`. Editing a reopened query changes that tab. To keep a revised copy in the library, save it from the revised tab. **History** is a separate list of recent query executions, including outcomes, elapsed times, and row counts.

## Explore the model and DMVs

Expand a table in **Model** to see its fields and measures. Measures appear in the model’s display folders, including nested folders. Type in the filter to find tables, fields, or folders. Turn on **Show hidden items** to show hidden objects in muted italic text.

- Hover over a model item to see its metadata. Column cards also request distinct count, minimum, and maximum. The count includes a stored blank, if there is one, and extrema skip blanks. Column statistics are cached for the tab until the model is reconnected or refreshed.
- Click a model item to insert its DAX reference. Right-click for previews, references, and definition commands. Definitions are inserted into the query’s `DEFINE` block. Preview and reference commands run separately from the editor text.
- Right-click a measure and choose **Explore Measure Dependencies**. The **Dependencies** pane shows its expression, upstream objects and downstream dependents, and distinguishes direct from transitive dependencies. Click a related measure to follow it. The view uses the engine’s reported calculation dependencies.
- Right-click the connected report name to copy the database name, database ID when available, or server address.

Open **DMVs** below the editor or through **Advanced → DMVs**. Death2Studio discovers the connected engine’s rowsets through `DISCOVER_SCHEMA_ROWSETS`, so the list can vary by model and server. Without a discovered list, the pane offers common rowsets. Search by rowset name or by purpose for common entries. Click a rowset to load its `SELECT` statement into the editor, then run it with **Ctrl+Enter**. Use **Undo** to restore the previous editor text, or right-click the rowset and copy the statement. Some rowsets require restrictions or permissions beyond those needed to list them. [Microsoft’s DMV syntax and permissions reference](https://learn.microsoft.com/analysis-services/instances/use-dynamic-management-views-dmvs-to-monitor-analysis-services)

## Profile and compare queries

### Server timings, plans, and live traces

Enable **Server timings**, **Query plans**, or **EvaluateAndLog** under **Home**, then run the query again. Open the matching pane below the editor. EvaluateAndLog requires a query that invokes the DAX function.

- **Server timings** shows server duration, storage requests, cache matches, and captured event text. Filter by event or xmSQL, or hide internal scans. **SE** is the wall time covered by the union of captured storage intervals. **FE** estimates the remaining server elapsed time. CPU is separate. The engine split requires complete timing data.
- **Query plans** shows available logical and physical plan events in an expandable tree. Switch to **Raw plan text** or copy the plan when sharing a diagnostic.
- **All queries** captures observable queries issued by Power BI visuals or other clients. Start capture before reproducing the operation, then stop capture and inspect or load the DAX. The app retains up to 200 events per tab and limits a trace to 30 minutes.

### Cache controls, benchmarks, and comparison

**Home → Clear cache** sends an XMLA ClearCache command for the connected model. **Clear on run** does this immediately before each normal editor run, outside the timed trace. Cache operations require permission and can affect other queries on that model.

Use **Benchmark** for repeated client elapsed time measurements on one query. Set warm and cold run counts. Warm runs include one unmeasured warm-up. Cold runs clear the model cache before each measurement.

Use **Compare** for before-and-after testing:

1. Paste the original DAX under **Baseline** and the revised version under **Candidate**. **Use editor query** copies the active query into either side.
2. Choose warm and optional cold run counts, then click **Run comparison**.
3. Check **Results match** first. Equality compares column names, types, nulls, and all rows in returned order. Add an explicit `ORDER BY` when order may vary. The pane previews up to 20 rows per result set.
4. Review median client, server, FE, and SE timings. Expand the cold or warm plan section to see the first captured plan for each side. Cold runs require cache-clear permission. Traced comparisons use the model’s default role.

### Performance Analyzer and model metrics

- **Advanced → Performance Analyzer** opens JSON exported by Power BI Desktop’s Performance Analyzer. Filter the imported items, copy their DAX, or load a query into the editor. Durations are derived from recorded timestamps when available.
- **Advanced → Model metrics** shows live storage metrics and opens VPAX snapshots for offline inspection. Export VPAX to keep a snapshot or export an obfuscated VPAX for sharing. Keep the accompanying `.dict` private because it maps obfuscated names to their originals.
- **Advanced → Test role** runs queries in a separate session using the selected model role. The connection label identifies the role and the base connection supplies metadata. Per-query traces, comparisons, and benchmarks use the default role. Effective-user impersonation is outside the app’s current role-testing support.

## Export results and use the CLI

Use **Export results** on the Results pane or under File. CSV and TSV export model blanks as empty fields. JSON keeps column metadata and represents blanks as JSON null. XLSX writes normal numbers and booleans as native cells and keeps precision-sensitive values as text.

Run `Death2Studio-cli.exe` from the install or portable folder. Use `-` to select a catalog automatically.

```powershell
.\Death2Studio-cli.exe list
.\Death2Studio-cli.exe query localhost:12345 - Query.dax Results.xlsx
.\Death2Studio-cli.exe vpax localhost:12345 - Model.ovpax
.\Death2Studio-cli.exe inspect Model.ovpax Tables.tsv
```

`query` exports one result set per invocation. `inspect` exports table metrics from an existing snapshot without opening a model connection. Both accept `.csv`, `.tsv`, `.json`, and `.xlsx`. For `vpax`, choose `.vpax` for a standard snapshot or `.ovpax` for an obfuscated copy.

## Troubleshooting and local data

| Symptom | What to check |
| --- | --- |
| Death2Studio is missing from External Tools | Install using the setup EXE and fully restart Power BI Desktop. |
| Power BI says the executable is missing | Run setup again to repair the registration and restart Power BI Desktop. |
| Local report name or port is missing | Check that the report is open with a local semantic model. **Refresh** rescans after a report opens or restarts. |
| A DMV is listed but returns an error | Check whether it requires a restriction or a different permission. Try a common rowset such as `TMSCHEMA_TABLES` to verify the connection. |
| No query plan or no FE/SE split | Enable tracing before running, check permissions, and inspect trace status. Some endpoints or statements do not return all trace events. |
| Reopening a query has old text | Check **File → Restore tabs on startup**. Saved DAX files reflect what was last saved to disk. Recovery and named workspaces preserve separate snapshots. |

Preferences, library snippets, query history, and recovery files are stored under `%LOCALAPPDATA%\Death2Studio`. Query history keeps up to 200 entries. Named workspaces and DAX exports are stored where you save them. Results may contain model data, and the app stages them in temporary files while the result sets are in use.

## Build from source

Use Windows x64 with stable Rust for the MSVC target, Visual Studio C++ Build Tools and Windows SDK, and the .NET 10 SDK or later.

```powershell
cargo build --release --locked
cargo test --release --locked
dotnet publish companion -c Release -r win-x64 --self-contained true -o dist
Copy-Item target/release/death2studio.exe dist/Death2Studio.exe
Copy-Item target/release/death2studio-cli.exe dist/Death2Studio-cli.exe
Copy-Item README.md dist
```

For the installer, copy the x64 MSVC redistributable CRT DLLs from Visual Studio’s `VC\Redist\MSVC\<version>\x64\Microsoft.VC*.CRT` directory into `dist`. Compile setup with Inno Setup 6.3 or later.

```powershell
.\installer\Build-Installer.ps1 -Payload dist -OutputDirectory installer-output -Compiler 'C:\path\to\ISCC.exe'
```

The Rust app communicates with the .NET companion through newline-delimited JSON. DAX Studio 3.6.2 supplied the behavioral reference. [DAX Studio source](https://github.com/DaxStudio/DaxStudio/tree/v3.6.2)
