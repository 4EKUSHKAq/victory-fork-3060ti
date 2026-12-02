# flip-hot.ps1 - drive a running game's VICTORY_HOT_AB file for a same-scene A/B (Round 35+).
# The layer (crates/victory-gpu/src/hot.rs) reads the file once a second at a present and, when
# its modified time changes, replaces its switch table as a whole; each segment's frame median and
# p90 is logged as "hot-ab: segment N (settings) frames K median X ms p90 Y ms".
#
# Writes the file every -Seconds, alternating between the environment's value (baseline: the file
# carries no switch, so the game's own VICTORY_* environment applies) and the switch on.
#
# Usage (start it right after the game run starts):
#   powershell -NoProfile -File flip-hot.ps1 -File C:\GTA6_Port\road\hot.txt -StartAfter 110
param(
    [string]$File = 'C:\GTA6_Port\road\hot.txt',
    [int]$StartAfter = 110,
    [int]$Seconds = 25,
    [int]$Phases = 10,
    # The switch the "on" phases carry and its value.
    [string]$Switch = 'VICTORY_REFRESH_RUNS',
    [string]$Value = '1'
)
Start-Sleep -Seconds $StartAfter
for ($i = 0; $i -lt $Phases; $i++) {
    $on = ($i % 2) -eq 1
    if ($on) {
        "$Switch=$Value`n" | Set-Content -LiteralPath $File -NoNewline -Encoding ascii
    } else {
        "# baseline: the game's own environment ($Switch is not overridden)`n" | Set-Content -LiteralPath $File -NoNewline -Encoding ascii
    }
    "$(Get-Date -Format 'HH:mm:ss') phase=$i $Switch=$(if($on){$Value}else{'env'})" | Add-Content -LiteralPath "$File.log"
    Start-Sleep -Seconds $Seconds
}
