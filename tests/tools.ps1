param([string]$Commands)
$ErrorActionPreference = 'Stop'
foreach ($command in $Commands.Split(' ', [StringSplitOptions]::RemoveEmptyEntries)) {
    $tool = Get-Command $command -ErrorAction Stop
    $argument = switch ($command) {
        'blackfire' { 'version' }
        'phan' { '-v' }
        'psalm' { '-v' }
        'phing' { '-v' }
        'cs2pr' { '-V' }
        'symfony' { '-V' }
        'symfony-cli' { '-V' }
        'phive' { 'status' }
        'composer-normalize' { '--help' }
        'composer-dependency-analyser' { '--help' }
        'detect-collisions' { '--help' }
        'roave-backward-compatibility-check' { '--help' }
        default { '--version' }
    }
    $result = & $command $argument 2>&1 | Out-String
    if ($LASTEXITCODE -or !$result.Trim() -or $result -match 'Fatal error|Parse error') {
        throw "$command $argument failed ($LASTEXITCODE) $result"
    }
    Write-Host "$($tool.Definition) $($result.Trim().Split([Environment]::NewLine)[0])"
}
