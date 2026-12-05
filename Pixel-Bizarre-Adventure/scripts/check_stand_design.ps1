#requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string] $Catalog,
    [string] $Report,
    [switch] $FailOnBalanceReview
)

$ErrorActionPreference = 'Stop'
$design = Get-Content -Raw -LiteralPath $Catalog | ConvertFrom-Json
$stands = @($design.stands | Where-Object { $null -ne $_ })
if (!$stands.Count -or $stands.Count -ne [int]$design.standCount) {
    throw 'Stand count does not match the catalog header.'
}

$requiredSlots = @('Basic', 'Skill', 'Heavy', 'Secondary', 'Finisher')
$knownIds = @{}
$rows = @(foreach ($stand in $stands) {
    if ($stand.id -cnotmatch '^[a-z][a-z0-9_]+$' -or $knownIds.ContainsKey($stand.id)) {
        throw "Invalid or duplicate Stand ID '$($stand.id)'."
    }
    $knownIds[$stand.id] = $true
    $moves = @($stand.turnBasedMoves)
    if ($moves.Count -ne $requiredSlots.Count) { throw "Expected five moves for $($stand.name)." }
    foreach ($slot in $requiredSlots) {
        $match = @($moves | Where-Object { $_.slot -ceq $slot })
        if ($match.Count -ne 1) { throw "Expected one $slot for $($stand.name)." }
        $move = $match[0]
        foreach ($field in @('name', 'cost', 'mult', 'notes')) {
            if ([string]::IsNullOrWhiteSpace([string]$move.$field)) {
                throw "Missing $field on $($stand.name) / $slot."
            }
        }
        $review = ''
        # Only flags an explicit per-target multiplier. Profile-level costs,
        # timed boss scripts, and effect eligibility need their own review.
        if ($move.mult -match '^(?<value>[0-9]+(?:\.[0-9]+)?)x\s+AoE$') {
            $value = [double]::Parse($Matches['value'], [Globalization.CultureInfo]::InvariantCulture)
            $ceiling = if ($slot -eq 'Finisher') { 1.2 } else { 0.9 }
            if ($value -gt $ceiling) { $review = "Above proposed per-target ceiling ($ceiling)" }
        }
        [pscustomobject]@{
            part = $stand.part
            standId = $stand.id
            stand = $stand.name
            slot = $slot
            move = $move.name
            cost = $move.cost
            multiplier = $move.mult
            effect = $move.notes
            review = $review
        }
    }
})

$flagged = @($rows | Where-Object review)
if ($Report) { $rows | Export-Csv -LiteralPath $Report -Encoding UTF8 -NoTypeInformation }
"Verified $($stands.Count) Stand kits and $($rows.Count) move rows."
foreach ($row in $flagged) { "Review $($row.stand) / $($row.move) at $($row.multiplier). $($row.review)." }
if ($FailOnBalanceReview -and $flagged.Count) { exit 1 }
