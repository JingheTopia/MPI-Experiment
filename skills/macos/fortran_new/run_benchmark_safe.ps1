param(
  [int[]]$NValues = @(64, 96, 128, 160, 192, 224, 256, 320, 384, 448, 512, 640, 768),
  [int]$Threads = 4,
  [int]$MpiProcs = 4,
  [int]$Repeats = 5,
  [int]$Warmup = 1,
  [int]$SafeMaxN = 800,
  [string]$OutputRoot = "."
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Get-Median {
  param([double[]]$Values)
  if (-not $Values -or $Values.Count -eq 0) {
    return [double]::NaN
  }
  $sorted = $Values | Sort-Object
  $count = $sorted.Count
  if ($count % 2 -eq 1) {
    return [double]$sorted[[int]($count / 2)]
  }
  $hi = [int]($count / 2)
  $lo = $hi - 1
  return ([double]$sorted[$lo] + [double]$sorted[$hi]) / 2.0
}

function Parse-Result {
  param([string]$Text)

  $timeMatch = [regex]::Match($Text, 'Wall time:\s*([0-9]+(?:\.[0-9]+)?)')
  $checksumMatch = [regex]::Match($Text, 'Checksum:\s*([+\-]?[0-9]+(?:\.[0-9]+)?(?:[Ee][+\-]?[0-9]+)?)')

  $timeVal = $null
  $checksumVal = $null

  if ($timeMatch.Success) {
    $timeVal = [double]::Parse($timeMatch.Groups[1].Value, [System.Globalization.CultureInfo]::InvariantCulture)
  }
  if ($checksumMatch.Success) {
    $checksumVal = $checksumMatch.Groups[1].Value
  }

  [pscustomobject]@{
    Time = $timeVal
    Checksum = $checksumVal
    HasTime = ($null -ne $timeVal)
    HasChecksum = ($null -ne $checksumVal)
  }
}

function Run-Captured {
  param(
    [string]$Command,
    [string[]]$Args
  )

  $output = & $Command @Args 2>&1
  $exitCode = $LASTEXITCODE
  [pscustomobject]@{
    Output = ($output -join [Environment]::NewLine)
    ExitCode = $exitCode
  }
}

function Resolve-Executable {
  param([string]$BaseName)

  $candidate1 = Join-Path -Path (Get-Location) -ChildPath $BaseName
  $candidate2 = Join-Path -Path (Get-Location) -ChildPath ($BaseName + ".exe")

  if (Test-Path $candidate1) { return $candidate1 }
  if (Test-Path $candidate2) { return $candidate2 }

  return $null
}

$gfortran = Get-Command gfortran -ErrorAction SilentlyContinue
$mpif90 = Get-Command mpif90 -ErrorAction SilentlyContinue
if (-not $gfortran) { throw "gfortran not found in PATH." }
if (-not $mpif90) { throw "mpif90 not found in PATH." }

$mpirunCmd = Get-Command mpirun -ErrorAction SilentlyContinue
if (-not $mpirunCmd) {
  $mpirunCmd = Get-Command mpiexec -ErrorAction SilentlyContinue
}
if (-not $mpirunCmd) {
  throw "Neither mpirun nor mpiexec found in PATH."
}

Write-Host "Compiling OpenMP binary..."
$compileOmp = Run-Captured -Command $gfortran.Source -Args @('-O2', '-fopenmp', '-o', 'main_omp', 'main_omp.f90')
if ($compileOmp.ExitCode -ne 0) {
  throw "OpenMP compilation failed.`n$($compileOmp.Output)"
}

Write-Host "Compiling MPI binary..."
$compileMpi = Run-Captured -Command $mpif90.Source -Args @('-O2', '-o', 'main_mpi', 'main_mpi.f90')
if ($compileMpi.ExitCode -ne 0) {
  throw "MPI compilation failed.`n$($compileMpi.Output)"
}

$ompExe = Resolve-Executable -BaseName 'main_omp'
$mpiExe = Resolve-Executable -BaseName 'main_mpi'
if (-not $ompExe) { throw "Cannot find main_omp executable after compile." }
if (-not $mpiExe) { throw "Cannot find main_mpi executable after compile." }

$runId = Get-Date -Format 'yyyyMMdd_HHmmss'
$baseDir = Join-Path -Path $OutputRoot -ChildPath ("benchmark-safe-" + $runId)
$rawDir = Join-Path -Path $baseDir -ChildPath 'raw'
$analysisDir = Join-Path -Path $baseDir -ChildPath 'analysis'

New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
New-Item -ItemType Directory -Force -Path $rawDir | Out-Null
New-Item -ItemType Directory -Force -Path $analysisDir | Out-Null

$summary = New-Object System.Collections.Generic.List[object]

foreach ($n in $NValues) {
  Write-Host "Benchmark N=$n ..."

  $status = 'OK'
  $reason = ''
  $ompTimes = New-Object System.Collections.Generic.List[double]
  $mpiTimes = New-Object System.Collections.Generic.List[double]
  $ompChecks = New-Object System.Collections.Generic.List[string]
  $mpiChecks = New-Object System.Collections.Generic.List[string]

  if ($n -gt $SafeMaxN) {
    $status = 'SKIPPED'
    $reason = "N=$n exceeds SafeMaxN=$SafeMaxN"
  }

  if ($status -eq 'OK') {
    $totalRuns = $Warmup + $Repeats
    for ($run = 1; $run -le $totalRuns; $run++) {
      $env:OMP_NUM_THREADS = "$Threads"
      $ompRes = Run-Captured -Command $ompExe -Args @("$n")
      $ompLogPath = Join-Path -Path $rawDir -ChildPath ("omp-N{0}-run{1}.log" -f $n, $run)
      Set-Content -Path $ompLogPath -Value $ompRes.Output

      if ($ompRes.ExitCode -ne 0) {
        $status = 'FAILED'
        $reason = "OpenMP exited with code $($ompRes.ExitCode) at run $run"
        break
      }

      $ompParsed = Parse-Result -Text $ompRes.Output
      if (-not $ompParsed.HasTime -or -not $ompParsed.HasChecksum) {
        $status = 'FAILED'
        $reason = "OpenMP output parse failed at run $run"
        break
      }

      $mpiRes = Run-Captured -Command $mpirunCmd.Source -Args @('-np', "$MpiProcs", $mpiExe, "$n")
      $mpiLogPath = Join-Path -Path $rawDir -ChildPath ("mpi-N{0}-run{1}.log" -f $n, $run)
      Set-Content -Path $mpiLogPath -Value $mpiRes.Output

      if ($mpiRes.ExitCode -ne 0) {
        $status = 'FAILED'
        $reason = "MPI exited with code $($mpiRes.ExitCode) at run $run"
        break
      }

      $mpiParsed = Parse-Result -Text $mpiRes.Output
      if (-not $mpiParsed.HasTime -or -not $mpiParsed.HasChecksum) {
        $status = 'FAILED'
        $reason = "MPI output parse failed at run $run"
        break
      }

      if ($run -gt $Warmup) {
        $ompTimes.Add($ompParsed.Time)
        $mpiTimes.Add($mpiParsed.Time)
        $ompChecks.Add($ompParsed.Checksum)
        $mpiChecks.Add($mpiParsed.Checksum)
      }
    }
  }

  $ompMedian = [double]::NaN
  $mpiMedian = [double]::NaN
  $ompChecksum = ''
  $mpiChecksum = ''
  $checksumMatch = 'NO'
  $speedup = [double]::NaN

  if ($status -eq 'OK') {
    $ompMedian = Get-Median -Values $ompTimes.ToArray()
    $mpiMedian = Get-Median -Values $mpiTimes.ToArray()

    $ompChecksum = $ompChecks[0]
    $mpiChecksum = $mpiChecks[0]

    $allOmpSame = ($ompChecks | Select-Object -Unique).Count -eq 1
    $allMpiSame = ($mpiChecks | Select-Object -Unique).Count -eq 1
    if (-not $allOmpSame -or -not $allMpiSame) {
      $status = 'INVALID'
      $reason = 'Checksums unstable across repeated runs'
    }

    if ($ompChecksum -eq $mpiChecksum) {
      $checksumMatch = 'YES'
    } else {
      $status = 'INVALID'
      $reason = 'OpenMP and MPI checksum mismatch'
    }

    if ($status -eq 'OK' -and $mpiMedian -gt 0.0) {
      $speedup = $ompMedian / $mpiMedian
    }
  }

  $summaryItem = [pscustomobject]@{
    N = $n
    omp_median_s = if ([double]::IsNaN($ompMedian)) { '' } else { ('{0:F6}' -f $ompMedian) }
    mpi_median_s = if ([double]::IsNaN($mpiMedian)) { '' } else { ('{0:F6}' -f $mpiMedian) }
    speedup_omp_over_mpi = if ([double]::IsNaN($speedup)) { '' } else { ('{0:F2}' -f $speedup) }
    omp_checksum = $ompChecksum
    mpi_checksum = $mpiChecksum
    checksum_match = $checksumMatch
    status = $status
    reason = $reason
  }
  $summary.Add($summaryItem)

  $analysisPath = Join-Path -Path $analysisDir -ChildPath ("analysis-N{0}.md" -f $n)
  $winner = 'N/A'
  if ($status -eq 'OK') {
    if ($ompMedian -lt $mpiMedian) { $winner = 'OpenMP' }
    elseif ($mpiMedian -lt $ompMedian) { $winner = 'MPI' }
    else { $winner = 'Tie' }
  }

  $analysisLines = @(
    "# Analysis N=$n",
    "",
    "- Status: $status",
    "- Reason: $reason",
    "- OMP median (s): $($summaryItem.omp_median_s)",
    "- MPI median (s): $($summaryItem.mpi_median_s)",
    "- Speedup OMP/MPI: $($summaryItem.speedup_omp_over_mpi)",
    "- OMP checksum: $ompChecksum",
    "- MPI checksum: $mpiChecksum",
    "- Checksum match: $checksumMatch",
    "- Faster: $winner"
  )
  Set-Content -Path $analysisPath -Value $analysisLines
}

$csvPath = Join-Path -Path $baseDir -ChildPath 'summary.csv'
$summary | Export-Csv -Path $csvPath -NoTypeInformation

$okRows = $summary | Where-Object { $_.status -eq 'OK' }
$mpiBetter = $okRows | Where-Object { [double]$_.mpi_median_s -lt [double]$_.omp_median_s }
$ompBetter = $okRows | Where-Object { [double]$_.omp_median_s -lt [double]$_.mpi_median_s }
$firstMpiBetter = ($mpiBetter | Sort-Object {[int]$_.N} | Select-Object -First 1)

$finalReportPath = Join-Path -Path $analysisDir -ChildPath 'final_report.md'
$report = @(
  "# Final Benchmark Report",
  "",
  "- Output directory: $baseDir",
  "- SafeMaxN: $SafeMaxN",
  "- N tested: $($NValues -join ', ')",
  "- Valid points: $($okRows.Count)",
  "- OpenMP better points: $($ompBetter.Count)",
  "- MPI better points: $($mpiBetter.Count)",
  "- First N where MPI better: $($(if ($firstMpiBetter) { $firstMpiBetter.N } else { 'none' }))",
  "",
  "## Notes",
  "- Current OpenMP timing comes from program output; ensure OMP/MPI timing method is consistent for strict fairness.",
  "- Points marked FAILED/SKIPPED/INVALID are excluded from winner statistics."
)
Set-Content -Path $finalReportPath -Value $report

Write-Host "Done."
Write-Host "Summary: $csvPath"
Write-Host "Per-N analysis: $analysisDir"
