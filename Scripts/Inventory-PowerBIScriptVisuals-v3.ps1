#requires -Version 5.1
[CmdletBinding(DefaultParameterSetName='Tenant')]
param(
    [string]$OutputDirectory = '.\PowerBI-ScriptVisualInventory',
    [switch]$KeepZipFiles,
    [switch]$IncludeModelFirst,
    [Parameter(ParameterSetName='Tenant')][guid]$ReportId,
    [Parameter(ParameterSetName='Tenant')][switch]$UseExistingSession,
    [Parameter(ParameterSetName='Local',Mandatory=$true)]
    [string[]]$LocalArchive,
    [Parameter(ParameterSetName='Local')][switch]$Recurse,
    [ValidateRange(1,5000)][int]$BatchSize = 500,
    [ValidateRange(0,10)][int]$MaxRetries = 5
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = (New-Item -ItemType Directory -Force -Path $OutputDirectory).FullName
$run = New-Item -ItemType Directory -Path (Join-Path $root ('Run-' + [guid]::NewGuid().ToString('N')))
$inventory = Join-Path $run.FullName 'ScriptVisuals.csv'
$audit = Join-Path $run.FullName 'ReportAudit.csv'
$visualFields = 'WorkspaceId','ReportId','ReportName','ReportUrl','PageId','PageName','VisualId','VisualType','Language','Provider','DetectionStatus','Format','ArchiveEntry','SourceFilePath'
$auditFields = 'WorkspaceId','ReportId','ReportName','Status','DownloadMode','Format','PythonCount','RCount','Error','ArchivePath','SourceFilePath'
function Initialize-Csv($Path,$Fields) {
    ($Fields -join ',') | Set-Content -LiteralPath $Path -Encoding UTF8
}
function Add-Csv($Path,$Row,$Fields) {
    $Row | Select-Object -Property $Fields | Export-Csv -LiteralPath $Path -Append -NoTypeInformation -Encoding UTF8
}
Initialize-Csv $inventory $visualFields
Initialize-Csv $audit $auditFields
function Invoke-PbiGet([string]$Uri,[string]$OutFile) {
    for ($attempt=0; ; $attempt++) {
        try {
            $headers = Get-PowerBIAccessToken
            if ($OutFile) {
                Invoke-WebRequest -Uri $Uri -Headers $headers -Method Get -UseBasicParsing -OutFile $OutFile -TimeoutSec 1800
                return
            }
            return Invoke-RestMethod -Uri $Uri -Headers $headers -Method Get -TimeoutSec 180
        } catch {
            $response = $_.Exception.Response
            $status = 0
            if ($response) { $status = [int]$response.StatusCode }
            if ($attempt -ge $MaxRetries -or $status -notin @(429,500,502,503,504)) { throw }
            $delay = [math]::Min(120, [math]::Pow(2,$attempt+1))
            try {
                $retry = @($response.Headers['Retry-After'])[0]
                $seconds = 0
                if ([int]::TryParse([string]$retry,[ref]$seconds)) { $delay = [math]::Max($delay,$seconds) }
                elseif ($retry) { $delay = [math]::Max($delay,([datetimeoffset]::Parse($retry)-[datetimeoffset]::UtcNow).TotalSeconds) }
            } catch { }
            Start-Sleep -Seconds ([int][math]::Ceiling($delay))
        }
    }
}
function Read-EntryJson($Entry) {
    $stream = $Entry.Open()
    $memory = New-Object System.IO.MemoryStream
    try {
        $stream.CopyTo($memory)
        $bytes = $memory.ToArray()
        # Legacy Layout may be UTF-16 LE without a byte order mark.
        if ($bytes.Length -ge 2 -and $bytes[1] -eq 0) { $encoding = [Text.Encoding]::Unicode }
        elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0) { $encoding = [Text.Encoding]::BigEndianUnicode }
        elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 255 -and $bytes[1] -eq 254) { $encoding = [Text.Encoding]::Unicode }
        elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 254 -and $bytes[1] -eq 255) { $encoding = [Text.Encoding]::BigEndianUnicode }
        else { $encoding = [Text.Encoding]::UTF8 }
        return ($encoding.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json)
    } finally { $stream.Dispose(); $memory.Dispose() }
}
function Get-Language([string]$VisualType) {
    switch ($VisualType) { 'pythonVisual' { 'Python' } 'scriptVisual' { 'R' } 'rVisual' { 'R' } }
}
function New-VisualRow($Report,$PageId,$PageName,$VisualId,$Visual,$Format,$Entry) {
    $visualType = $Visual.visualType
    $language = Get-Language $visualType
    if (!$language) { return }
    $providers = @($Visual.objects.script | ForEach-Object {
        $value = $_.properties.provider.expr.Literal.Value
        if ($value) { ([string]$value).Trim("' ") }
    } | Sort-Object -Unique)
    $provider = $providers -join '; '
    $detection = 'TypeOnly'
    if ($providers.Count -gt 1) { $detection = 'ProviderConflict' }
    elseif ($providers.Count -eq 1) {
        if ($provider -in @('Python','R')) {
            if ($provider -eq $language) { $detection = 'Verified' }
            else { $detection = 'ProviderOverride' }
            $language = if ($provider -eq 'Python') {'Python'} else {'R'}
        } else { $detection = 'UnknownProvider' }
    }
    [pscustomobject]@{WorkspaceId=$Report.workspaceId;ReportId=$Report.id;ReportName=$Report.name;ReportUrl=$Report.webUrl;PageId=$PageId;PageName=$PageName;VisualId=$VisualId;VisualType=$visualType;Language=$language;Provider=$provider;DetectionStatus=$detection;Format=$Format;ArchiveEntry=$Entry;SourceFilePath=$Report.sourceFilePath}
}
function Read-ReportArchive($Path,$Report) {
    $zip = [IO.Compression.ZipFile]::OpenRead($Path)
    try {
        $rows = New-Object 'System.Collections.Generic.List[object]'
        $entries = @{}
        foreach ($entry in $zip.Entries) { $entries[$entry.FullName.Replace('\','/')] = $entry }
        if ($entries.ContainsKey('Report/definition/report.json')) {
            $format = 'PBIR'
            $null = Read-EntryJson $entries['Report/definition/report.json']
            $pages = @{}
            foreach ($key in $entries.Keys) {
                if ($key -match '^Report/definition/pages/([^/]+)/page\.json$') {
                    $pageId = $Matches[1]; $pages[$pageId] = Read-EntryJson $entries[$key]
                }
            }
            if ($pages.Count -eq 0) { throw 'No PBIR page definitions found.' }
            foreach ($key in $entries.Keys) {
                if ($key -match '^Report/definition/pages/([^/]+)/visuals/([^/]+)/visual\.json$') {
                    $pageId = $Matches[1]; $visualId = $Matches[2]
                    if (!$pages.ContainsKey($pageId)) { throw "Missing page definition: $pageId" }
                    $v = Read-EntryJson $entries[$key]
                    if (!$v.visual.visualType -and !$v.visualGroup) { throw "Unrecognized visual definition: $key" }
                    $row = New-VisualRow $Report $pageId $pages[$pageId].displayName $visualId $v.visual $format $key
                    if ($row) { $rows.Add($row) }
                }
            }
        } elseif ($entries.ContainsKey('Report/Layout')) {
            $format = 'Legacy'
            $layout = Read-EntryJson $entries['Report/Layout']
            if ($null -eq $layout.sections) { throw 'Legacy layout has no sections.' }
            foreach ($page in $layout.sections) {
                foreach ($container in $page.visualContainers) {
                    if (!$container.config) { throw 'Legacy visual container has no config.' }
                    $config = $container.config
                    if ($config -is [string]) { $config = $config | ConvertFrom-Json }
                    if (!$config.singleVisual.visualType -and !$config.singleVisualGroup) { throw 'Unrecognized legacy visual configuration.' }
                    $row = New-VisualRow $Report $page.name $page.displayName $config.name $config.singleVisual $format 'Report/Layout'
                    if ($row) { $rows.Add($row) }
                }
            }
        } else { throw 'No recognized report definition. Archive may be protected, incomplete or a download pointer.' }
        [pscustomobject]@{Format=$format;Rows=$rows.ToArray()}
    } finally { $zip.Dispose() }
}
if ($PSCmdlet.ParameterSetName -eq 'Local') {
    $localFiles = New-Object 'System.Collections.Generic.List[object]'
    $seenPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($spec in $LocalArchive) {
        try {
            # With -Recurse, a wildcard in the leaf also matches subfolders.
            if ($Recurse -and [System.Management.Automation.WildcardPattern]::ContainsWildcardCharacters((Split-Path -Leaf $spec))) {
                $parent = Split-Path -Parent $spec
                if (!$parent) { $parent = '.' }
                $leaf = Split-Path -Leaf $spec
                $items = @(Get-ChildItem -Path $parent -Filter $leaf -File -Recurse -ErrorAction Stop)
            } else {
                $items = @(Get-Item -Path $spec -ErrorAction Stop)
            }
            if (!$items.Count) { throw "No items match $spec" }
            foreach ($item in $items) {
                $files = if ($item.PSIsContainer) {
                    Get-ChildItem -LiteralPath $item.FullName -File -Recurse:$Recurse -ErrorAction Stop
                } else { $item }
                foreach ($file in $files) {
                    if ($file.Extension -notin @('.pbix','.zip')) { continue }
                    if ($seenPaths.Add($file.FullName)) {
                        $localFiles.Add([pscustomobject]@{id='';name=$file.Name;workspaceId='';webUrl='';sourceFilePath=$file.FullName})
                    }
                }
            }
        } catch {
            Write-Warning "Local input '$spec': $($_.Exception.Message)"
            Add-Csv $audit ([pscustomobject]@{ReportName=$spec;Status='LocalDiscoveryFailed';DownloadMode='Local';Error=$_.Exception.Message;SourceFilePath=$spec}) $auditFields
        }
    }
    $reports = $localFiles.ToArray()
    if (!$reports.Count) { Write-Warning 'No matching PBIX or ZIP files found.' }
    Write-Host "Discovered $($reports.Count) local archives..."
} else {
    Import-Module MicrosoftPowerBIMgmt.Profile
    Import-Module MicrosoftPowerBIMgmt.Reports
    if (!$UseExistingSession) { Connect-PowerBIServiceAccount | Out-Null }
    # Display only non-secret JWT claims, never the bearer token.
    try {
        $token = (Get-PowerBIAccessToken -AsString) -replace '^Bearer\s+',''
        $payload = $token.Split('.')[1].Replace('-','+').Replace('_','/')
        $payload += '=' * ((4 - $payload.Length % 4) % 4)
        $claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload)) | ConvertFrom-Json
        Write-Host "Tenant: $($claims.tid); Account: $($claims.preferred_username) $($claims.upn)"
        Write-Host "Delegated scopes: $($claims.scp)"
        $scopes = $claims.scp -split ' '
        if ($claims.scp -and ('Report.ReadWrite.All' -notin $scopes) -and !('Report.Read.All' -in $scopes -and 'Dataset.Read.All' -in $scopes)) {
            Write-Warning 'Token lacks documented PBIX export scopes. Downloads may fail.'
        }
    } catch { Write-Warning 'Could not decode token claims.' }
    finally { Remove-Variable token,payload,claims -ErrorAction SilentlyContinue }

    $base = 'https://api.powerbi.com/v1.0/myorg'
    $all = New-Object 'System.Collections.Generic.List[object]'
    $seen = @{}
    $skip = 0
    do {
        if ($skip -gt 0) { Start-Sleep -Seconds 13 }
        $uri = "$base/admin/reports?`$top=$BatchSize&`$skip=$skip"
        $result = Invoke-PbiGet $uri
        if ($null -eq $result.value) { throw 'Admin reports response did not contain a report list.' }
        $batch = @($result.value)
        foreach ($r in $batch) {
            if (!$seen.ContainsKey($r.id)) { $all.Add($r); $seen[$r.id]=$true }
        }
        $skip += $batch.Count
        Write-Host "Discovered $($all.Count) reports..."
    } while ($batch.Count -eq $BatchSize)
    $reports = $all.ToArray()
    if ($ReportId) {
        $reports = @($reports | Where-Object { $_.id -eq $ReportId.ToString() })
        if (!$reports.Count) { throw 'Requested report not found in tenant discovery.' }
    }
    # Identify personal-workspace reports through the user-scoped API.
    $myIds = @{}
    try {
        $mine = Invoke-PbiGet "$base/reports"
        foreach ($item in $mine.value) { $myIds[$item.id] = $true }
    } catch { Write-Warning "Could not list My workspace reports: $($_.Exception.Message)" }

}
$i=0
foreach ($report in $reports) {
    $i++
    Write-Progress -Activity 'Scanning Power BI reports' -Status "$i / $($reports.Count): $($report.name)" -PercentComplete (100*$i/[math]::Max(1,$reports.Count))
    $status='Failed'; $mode=''; $format=''; $python=$null; $rCount=$null; $errorText=''; $archive=''; $pbix=''; $stage='Download'
    try {
        if ($report.reportType -and $report.reportType -ne 'PowerBIReport') { $status='SkippedNonPBIX'; continue }
        if ($PSCmdlet.ParameterSetName -eq 'Local') { $stage='Inspect'; $archive=$report.sourceFilePath; $mode='Local' }
        else {
            if (!$report.workspaceId -and !$myIds.ContainsKey($report.id)) { throw 'Missing workspace ID; cannot export using workspace endpoint.' }
            $pbix=Join-Path $run.FullName ($report.id+'.pbix')
            $archive=Join-Path $run.FullName ($report.id+'.zip')
            $modes=@('Default','LiveConnect','IncludeModel')
            if ($IncludeModelFirst) { $modes=@('IncludeModel','Default','LiveConnect') }
            $errors=@(); $downloaded=$false
            $routes=@()
            if ($report.workspaceId) { $routes += "$base/groups/$($report.workspaceId)/reports/$($report.id)/Export" }
            if ($myIds.ContainsKey($report.id)) { $routes += "$base/reports/$($report.id)/Export" }
            foreach ($route in $routes) {
                foreach ($candidate in $modes) {
                    try {
                        if ($candidate -eq 'Default') {
                            # Official cmdlet uses the Power BI REST API without custom routing parameters.
                            $params = @{Id=[guid]$report.id;OutFile=$pbix;ErrorAction='Stop'}
                            if ($route -match '/groups/') { $params.WorkspaceId=[guid]$report.workspaceId }
                            Export-PowerBIReport @params | Out-Null
                        } else {
                            $url="${route}?downloadType=$candidate"
                            Invoke-PbiGet $url $pbix
                        }
                        $probe=[IO.Compression.ZipFile]::OpenRead($pbix); $probe.Dispose()
                        $mode=$candidate; $downloaded=$true; break
                    } catch {
                        $detail = $_.ErrorDetails.Message
                        $message = $_.Exception.Message
                        if ($detail) { $message += " | Body: $detail" }
                        if ($candidate -eq 'Default') {
                            try { $diagnostic = Resolve-PowerBIError -Last | Out-String; if ($diagnostic) { $message += " | SDK: $diagnostic" } } catch { }
                        }
                        # Avoid recording bearer tokens or sensitive temporary download URLs.
                        $message = $message -replace '(?i)Bearer\s+[A-Za-z0-9._-]+','Bearer [redacted]' -replace 'https?://[^\s"<>]+','[URL redacted]'
                        $errors += "$candidate : $message"
                        Remove-Item -LiteralPath $pbix -Force -ErrorAction SilentlyContinue
                    }
                }
                if ($downloaded) { break }
            }
            if (!$downloaded) { throw ($errors -join ' | ') }
            Move-Item -LiteralPath $pbix -Destination $archive
        }
        $stage='Inspect'
        $scan=Read-ReportArchive $archive $report
        $format=$scan.Format
        $python=@($scan.Rows | Where-Object Language -eq 'Python').Count
        $rCount=@($scan.Rows | Where-Object Language -eq 'R').Count
        foreach ($row in $scan.Rows) { Add-Csv $inventory $row $visualFields }
        $status=if ($python+$rCount -gt 0) {'ScriptVisualsFound'} else {'NoScriptVisuals'}
    } catch { $status="${stage}Failed"; $errorText=$_.Exception.Message; Write-Warning "$($report.name): $errorText" }
    finally {
        if ($PSCmdlet.ParameterSetName -ne 'Local') {
            if ($pbix -and (Test-Path -LiteralPath $pbix)) { Remove-Item -LiteralPath $pbix -Force -ErrorAction SilentlyContinue }
            if (!$KeepZipFiles -and $archive -and (Test-Path -LiteralPath $archive)) { Remove-Item -LiteralPath $archive -Force -ErrorAction SilentlyContinue }
        }
        $saved=if ($archive -and (Test-Path -LiteralPath $archive)) {$archive} else {''}
        $row=[pscustomobject]@{WorkspaceId=$report.workspaceId;ReportId=$report.id;ReportName=$report.name;Status=$status;DownloadMode=$mode;Format=$format;PythonCount=$python;RCount=$rCount;Error=$errorText;ArchivePath=$saved;SourceFilePath=$report.sourceFilePath}
        Add-Csv $audit $row $auditFields
    }
}
Write-Progress -Activity 'Scanning Power BI reports' -Completed
Write-Host "Visual inventory: $inventory"
Write-Host "Report audit: $audit"
