& {

        $ErrorActionPreference = 'Stop'
        Set-StrictMode -Version 2.0
        $baseURL = 'https://cybersabil.github.io/tempclean'
        $expectedHash = '9998BBBF5FB7A986CE0D8316323643E67EECD6FA7347AD181350B86733559AC8'
        $stage = $null
        $required = @('Cleanup.ps1','RunCleanup.ps1','ShowReport.ps1','SilentReport.vbs','OpenReport.cmd','Install.ps1','INSTALL.cmd')
        $taskNames = @('Windows_Auto_Cleanup','Windows_Auto_Cleanup_Report')
        Write-Host '========================================' -ForegroundColor Cyan
        Write-Host ' CYBERSABIL TEMPCLEAN ONLINE V3.1' -ForegroundColor Cyan
        Write-Host '========================================' -ForegroundColor Cyan
        try {
            $admin = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
            if (-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
                throw 'Open Windows PowerShell as Administrator, then retry.'
            }
            $os = Get-CimInstance Win32_OperatingSystem
            if ([version]$os.Version -lt [version]'10.0') { throw 'Unsupported Windows version.' }
            if ([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess) {
                throw 'Use 64-bit Windows PowerShell.'
            }
            $root = Join-Path $env:ProgramFiles 'WindowsAutoCleanup'
            if (Test-Path -LiteralPath $root) { throw 'Existing installation folder detected. Nothing overwritten.' }
            foreach ($name in $taskNames) {
                if (Get-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction SilentlyContinue) {
                    throw "Existing scheduled task detected: $name. Nothing overwritten."
                }
            }
            Write-Host '[1/6] Pre-installation checks: PASS' -ForegroundColor Green

            $stagePath = Join-Path $env:ProgramFiles ('TempCleanSetup_' + [guid]::NewGuid().ToString('N'))
            $stage = (New-Item -Path $stagePath -ItemType Directory).FullName
            $zip = Join-Path $stage 'package-v3.0.zip'
            $extract = Join-Path $stage 'Setup'
            $oldProtocol = [Net.ServicePointManager]::SecurityProtocol
            try {
                [Net.ServicePointManager]::SecurityProtocol = $oldProtocol -bor [Net.SecurityProtocolType]::Tls12
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -Uri "$baseURL/package-v3.0.zip" -UseBasicParsing -OutFile $zip -TimeoutSec 90
            } finally {
                [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
            }
            Write-Host '[2/6] Package downloaded: PASS' -ForegroundColor Green

            if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expectedHash) {
                throw 'Package SHA-256 mismatch. Installation cancelled.'
            }
            Write-Host '[3/6] Pinned package checksum: PASS' -ForegroundColor Green
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $archive = [IO.Compression.ZipFile]::OpenRead($zip)
            try {
                if ($archive.Entries.Count -ne $required.Count) { throw 'Unexpected archive contents.' }
                foreach ($name in $required) {
                    if ($null -eq $archive.GetEntry($name)) { throw "Missing archive entry: $name" }
                }
            } finally { $archive.Dispose() }
            Expand-Archive -LiteralPath $zip -DestinationPath $extract
            foreach ($name in $required) {
                if (-not (Test-Path -LiteralPath (Join-Path $extract $name) -PathType Leaf)) {
                    throw "Missing extracted file: $name"
                }
            }
            Write-Host '[4/6] Package extraction: PASS' -ForegroundColor Green

            $psExe = "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe"
            $installer = Join-Path $extract 'Install.ps1'
            & $psExe -NoProfile -STA -NonInteractive -ExecutionPolicy Bypass -File $installer
            if ($LASTEXITCODE -ne 0) { throw "Original installer failed (exit code $LASTEXITCODE)." }
            Write-Host '[5/6] Original installer execution: PASS' -ForegroundColor Green

            foreach ($name in $required) {
                if ($name -in @('Install.ps1','INSTALL.cmd')) { continue }
                $installed = Join-Path $root $name
                $original = Join-Path $extract $name
                if (-not (Test-Path -LiteralPath $installed -PathType Leaf)) { throw "Installed file missing: $name" }
                if ((Get-FileHash -LiteralPath $installed).Hash -ne (Get-FileHash -LiteralPath $original).Hash) {
                    throw "Installed file differs from package: $name"
                }
            }
            foreach ($name in $taskNames) {
                $task = Get-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop
                if (-not $task.Settings.Enabled) { throw "Task not enabled: $name" }
            }
            Write-Host '[6/6] Installed files and tasks: PASS' -ForegroundColor Green
            Write-Host '========================================' -ForegroundColor Green
            Write-Host ' ONLINE INSTALLATION SUCCESSFUL' -ForegroundColor Green
            Write-Host '========================================' -ForegroundColor Green
            Write-Host "Program folder: $root"
            Write-Host 'First automatic cleanup: next login (restart to test).'

        } catch {
            Write-Host 'INSTALLATION STOPPED' -ForegroundColor Red
            Write-Host $_.Exception.Message -ForegroundColor Red
            throw
        } finally {
            if ($stage -and (Test-Path -LiteralPath $stage)) {
                Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
                if (Test-Path -LiteralPath $stage) { Write-Warning "Temporary staging folder retained: $stage" }
            }
        }
    
}
