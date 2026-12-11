<#
.SYNOPSIS
  Switch this local repo to the branch to playtest (a pinned branch, else main).

.DESCRIPTION
  run.bat calls this before starting Godot. It never guesses: with no target it opens
  a pinned branch, and main when nothing is pinned.
    - 0 pins : main
    - 1 pin  : that branch
    - 2+ pins: a numbered menu (0 = main). Without a console to ask in, it stops and
               lists the pins; give the target explicitly then.
  Pins live in .git\play-pins (outside git), one line per pin: branch, date, note.
  A thread that asks for a playtest adds its pin (-Pin) instead of switching the folder;
  the owner's next launch picks it up. Pins never overwrite each other.
  A pin whose branch is gone from origin (merged and deleted) is removed automatically.
  The old single pin file (.git\play-target) is converted on first run.

  Call it through tools\play.cmd (it passes -ExecutionPolicy Bypass), so the PC's
  execution policy does not need to change.

.EXAMPLE
  tools\play.cmd                                  # pinned branch (menu if 2+), else main
  tools\play.cmd T-20261128-015                   # the branch for that task (this run only); a task id
                                                  # matches a branch name, else a commit subject on the branch
  tools\play.cmd claude/project-thread-abc123     # any branch name on origin (this run only)
  tools\play.cmd T-20261128-015 -Pin -Note "PR #96 dropdown"   # add a pin; does not switch
  tools\play.cmd -List                            # show the pins
  tools\play.cmd T-20261128-015 -Unpin            # remove that pin
  tools\play.cmd -Unpin -All                      # remove every pin
  tools\play.cmd main                             # back to main (this run only)

.NOTES
  Switching stops without changing anything if tracked files have uncommitted changes,
  or if the local branch has commits that are not on origin.
  Save open scripts in the Godot editor before running this.
  Threads do their own work (screenshots, builds, zips) in a separate git worktree,
  never by switching this folder (ai-hub rules/godot.md section 8).
#>
param(
	[string]$Target = '',
	[switch]$Pin,
	[string]$Note = '',
	[switch]$Unpin,
	[switch]$All,
	[switch]$List
)

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)

# git writes UTF-8. Windows PowerShell 5.1 decodes native output with the console code page
# (cp932 on a Japanese PC), which garbles Japanese commit subjects on screen and in play-sync.log.
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false } catch { }

# Runs git. On failure the exception carries the exit code and git's stderr, so run.ps1 can
# record why in .git\play-sync.log (a failed fetch used to leave only "git fetch ... failed").
function Invoke-Git {
	$ErrorActionPreference = 'Continue'  # stderr from a native command must not throw by itself in 5.1
	$output = & git @args 2>&1
	$code = $LASTEXITCODE
	$errLines = @()
	foreach ($line in $output) {
		if ($line -is [System.Management.Automation.ErrorRecord]) {
			$errLines += $line.ToString()
		} else {
			Write-Host $line
		}
	}
	if ($code -ne 0) {
		$message = "git $($args -join ' ') failed (exit $code)"
		if ($errLines.Count -gt 0) { $message += "`n" + ($errLines -join "`n") }
		throw $message
	}
	$errLines | ForEach-Object { Write-Host $_ }
}

function Test-OriginBranch([string]$Name) {
	git show-ref --verify --quiet "refs/remotes/origin/$Name"
	return ($LASTEXITCODE -eq 0)
}

# Branch name on origin for 'main', a full branch name, or a task id (prefix of a t/ branch,
# or contained anywhere in a branch name). Newest wins when several match.
function Resolve-Branch([string]$Name) {
	if (-not $Name) { return $null }
	if ($Name -eq 'main') { return 'main' }
	if (Test-OriginBranch $Name) { return $Name }
	$all = git for-each-ref --sort=-committerdate --format='%(refname:lstrip=3)' 'refs/remotes/origin/' |
		Where-Object { $_ -ne 'HEAD' }
	$hit = $all | Where-Object { $_.StartsWith("t/$Name") } | Select-Object -First 1
	if ($hit) { return $hit }
	$hit = $all | Where-Object { $_.Contains($Name) } | Select-Object -First 1
	if ($hit) { return $hit }
	# Branch names like claude/project-thread-xxxx carry no task id: look in the commit
	# subjects that the branch adds on top of main.
	foreach ($b in $all) {
		if ($b -eq 'main') { continue }
		$subjects = git log --format=%s "origin/main..origin/$b" 2>$null
		if ($subjects | Where-Object { $_.Contains($Name) }) { return $b }
	}
	return $null
}

$pinFile = git rev-parse --git-path play-pins
if ($LASTEXITCODE -ne 0) { throw 'Not a git repository.' }
$oldPinFile = git rev-parse --git-path play-target

function Read-Pins {
	$pins = @()
	if (Test-Path $pinFile) {
		foreach ($line in (Get-Content $pinFile -Encoding UTF8)) {
			if (-not $line.Trim()) { continue }
			$parts = $line.Split("`t")
			$pins += [pscustomobject]@{
				Branch = $parts[0].Trim()
				Date   = $(if ($parts.Count -gt 1) { $parts[1] } else { '' })
				Note   = $(if ($parts.Count -gt 2) { $parts[2] } else { '' })
			}
		}
	}
	return ,$pins
}

function Write-Pins($pins) {
	if (-not $pins -or $pins.Count -eq 0) {
		if (Test-Path $pinFile) { Remove-Item $pinFile }
		return
	}
	$lines = $pins | ForEach-Object { "$($_.Branch)`t$($_.Date)`t$($_.Note)" }
	Set-Content -Path $pinFile -Value $lines -Encoding UTF8
}

function Show-Pins($pins) {
	if ($pins.Count -eq 0) {
		Write-Host 'No pins. run.bat opens main.'
		return
	}
	$i = 1
	foreach ($p in $pins) {
		Write-Host ("  {0}: {1}  ({2}) {3}" -f $i, $p.Branch, $p.Date, $p.Note)
		$i++
	}
}

# Convert the old single pin (.git\play-target) into the list.
if (Test-Path $oldPinFile) {
	$old = "$(Get-Content $oldPinFile -Raw)".Trim()
	$pins = Read-Pins
	if ($old -and -not ($pins | Where-Object { $_.Branch -eq $old })) {
		$pins += [pscustomobject]@{ Branch = $old; Date = ''; Note = 'from play-target' }
		Write-Pins $pins
	}
	Remove-Item $oldPinFile
}

if ($List) {
	Show-Pins (Read-Pins)
	exit 0
}

if ($Unpin) {
	$pins = Read-Pins
	if ($All) {
		Write-Pins @()
		Write-Host 'Removed every pin.' -ForegroundColor Green
		exit 0
	}
	if (-not $Target) {
		if ($pins.Count -eq 1) {
			Write-Pins @()
			Write-Host "Removed the pin ($($pins[0].Branch))." -ForegroundColor Green
			exit 0
		}
		Write-Host 'Give the branch or task to unpin (or -All):' -ForegroundColor Yellow
		Show-Pins $pins
		exit 1
	}
	$resolved = Resolve-Branch $Target
	$keep = @($pins | Where-Object { ($_.Branch -ne $Target) -and ($_.Branch -ne $resolved) -and -not $_.Branch.Contains($Target) })
	if ($keep.Count -eq $pins.Count) {
		Write-Host "No pin matches $Target." -ForegroundColor Yellow
		Show-Pins $pins
		exit 1
	}
	Write-Pins $keep
	Write-Host "Removed $($pins.Count - $keep.Count) pin(s)." -ForegroundColor Green
	exit 0
}

Invoke-Git fetch origin --prune --quiet

# Drop pins whose branch is gone from origin (merged and deleted).
$pins = Read-Pins
$live = @($pins | Where-Object { ($_.Branch -eq 'main') -or (Test-OriginBranch $_.Branch) })
if ($live.Count -ne $pins.Count) {
	$pins | Where-Object { $live -notcontains $_ } | ForEach-Object {
		Write-Host "Pinned branch '$($_.Branch)' is gone from origin. Removing the pin." -ForegroundColor Yellow
	}
	Write-Pins $live
	$pins = $live
}

if ($Pin) {
	if (-not $Target) {
		Write-Host 'Give the branch or task to pin, e.g. tools\play.cmd T-20261128-015 -Pin -Note "PR #96"' -ForegroundColor Yellow
		exit 1
	}
	$branch = Resolve-Branch $Target
	if (-not $branch) {
		Write-Host "No branch for $Target on origin." -ForegroundColor Yellow
		exit 1
	}
	if ($pins | Where-Object { $_.Branch -eq $branch }) {
		Write-Host "Already pinned: $branch" -ForegroundColor Green
	} else {
		$pins += [pscustomobject]@{ Branch = $branch; Date = (Get-Date -Format 'yyyy-MM-dd HH:mm'); Note = ($Note -replace "[`t`r`n]", ' ') }
		Write-Pins $pins
		Write-Host "Pinned $branch. The next launch of run.bat opens it." -ForegroundColor Green
	}
	if ($pins.Count -gt 1) {
		Write-Host 'More than one pin now; run.bat will ask which one:' -ForegroundColor Yellow
		Show-Pins $pins
	}
	exit 0
}

$dirty = git status --porcelain --untracked-files=no
if ($dirty) {
	Write-Host 'Uncommitted changes found. Commit or stash them first:' -ForegroundColor Yellow
	$dirty | ForEach-Object { Write-Host "  $_" }
	exit 1
}

if ($Target) {
	$branch = Resolve-Branch $Target
	if (-not $branch) {
		Write-Host "No branch for $Target on origin." -ForegroundColor Yellow
		exit 1
	}
	$source = 'given'
} elseif ($pins.Count -eq 0) {
	$branch = 'main'
	$source = 'no pin'
} elseif ($pins.Count -eq 1) {
	$branch = $pins[0].Branch
	$source = 'pinned'
	if ($pins[0].Note) { $source = "pinned: $($pins[0].Note)" }
} else {
	if ([Console]::IsInputRedirected) {
		Write-Host 'More than one pin. Give the branch to open:' -ForegroundColor Yellow
		Show-Pins $pins
		exit 1
	}
	Write-Host 'Which one do you want to play?' -ForegroundColor Cyan
	Write-Host '  0: main'
	Show-Pins $pins
	$choice = -1
	while ($true) {
		$answer = Read-Host "Number (0-$($pins.Count))"
		if ([int]::TryParse($answer, [ref]$choice) -and $choice -ge 0 -and $choice -le $pins.Count) { break }
	}
	if ($choice -eq 0) {
		$branch = 'main'
		$source = 'chosen'
	} else {
		$branch = $pins[$choice - 1].Branch
		$source = "chosen: $($pins[$choice - 1].Note)"
	}
}

$current = git rev-parse --abbrev-ref HEAD
if ($current -ne $branch) {
	git show-ref --verify --quiet "refs/heads/$branch"
	if ($LASTEXITCODE -eq 0) {
		Invoke-Git switch --quiet $branch
	} else {
		Invoke-Git switch --quiet --track "origin/$branch"
	}
}

$ahead = [int](git rev-list --count "origin/$branch..HEAD")
if ($ahead -gt 0) {
	Write-Host "Local '$branch' has $ahead commit(s) not on origin. Push them first." -ForegroundColor Yellow
	exit 1
}
Invoke-Git reset --hard --quiet "origin/$branch"

$head = git log -1 --format='%h %s'
Write-Host "Now on $branch [$source] ($head)" -ForegroundColor Green
