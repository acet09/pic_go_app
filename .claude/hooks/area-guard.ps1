# PicGo area guard (Claude Code PreToolUse hook).
# Warns, never blocks, when Claude edits a file in the other developer's area.
#   Area table : .claude/areas.json (shared in git)
#   This PC    : git config picgo.role front|back (local, not committed)
# Keep this file ASCII-only: Windows PowerShell 5.1 reads BOM-less scripts in the ANSI code page.
# All Korean text lives in areas.json, which is read as UTF-8.

$ErrorActionPreference = 'Stop'
try {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $raw = (New-Object System.IO.StreamReader([Console]::OpenStandardInput(), $utf8)).ReadToEnd()
    if (-not $raw) { exit 0 }
    $ti = ($raw | ConvertFrom-Json).tool_input
    $path = $ti.file_path
    if (-not $path) { $path = $ti.notebook_path }
    if (-not $path) { exit 0 }

    $root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
    $cfg = [System.IO.File]::ReadAllText((Join-Path $root '.claude\areas.json'), $utf8) | ConvertFrom-Json

    # Path of the edited file relative to the project root, with forward slashes.
    $p = $path -replace '\\', '/'
    $r = ($root -replace '\\', '/').TrimEnd('/') + '/'
    if (-not [System.IO.Path]::IsPathRooted($path)) { $rel = $p -replace '^\./', '' }
    elseif ($p.StartsWith($r, [StringComparison]::OrdinalIgnoreCase)) { $rel = $p.Substring($r.Length) }
    else { exit 0 }

    # Longest matching entry wins. "dir/" matches everything under it; otherwise exact file.
    $area = $null; $bestLen = -1
    foreach ($prop in $cfg.areas.PSObject.Properties) {
        foreach ($pat in $prop.Value) {
            $pp = $pat -replace '\\', '/'
            if ($pp.EndsWith('/')) { $hit = $rel.StartsWith($pp, [StringComparison]::OrdinalIgnoreCase) }
            else { $hit = ($rel -eq $pp) }
            if ($hit -and $pp.Length -gt $bestLen) { $area = $prop.Name; $bestLen = $pp.Length }
        }
    }
    if (-not $area) { exit 0 }

    $role = ''
    try { $role = "$(& git -C $root config --get picgo.role)".Trim().ToLower() } catch { $role = '' }
    if ($role -eq 'frontend') { $role = 'front' }
    if ($role -eq 'backend') { $role = 'back' }
    if ($area -eq $role) { exit 0 }

    $owner = $cfg.roles.$area
    if ($area -eq 'shared') {
        $tpl = $cfg.messages.shared
        $ctx = "Area check (.claude/areas.json): '$rel' is a shared file used by both developers. The edit goes ahead (warning only). In your reply, remind the user in Korean to tell the other developer about this change."
    }
    elseif ($role -eq 'front' -or $role -eq 'back') {
        $tpl = $cfg.messages.other
        $me = $cfg.roles.$role
        $ctx = "Area check (.claude/areas.json): '$rel' belongs to $owner, not to this PC's role $me. The edit goes ahead (warning only). In your reply, tell the user in Korean that this file is in the other developer's area and that they should let that person know before committing."
    }
    else {
        $tpl = $cfg.messages.norole
        $ctx = "Area check: this PC has no role set (git config picgo.role front|back). '$rel' belongs to $owner. Mention this to the user in Korean."
    }
    $msg = $tpl.Replace('{file}', $rel).Replace('{owner}', "$owner")

    $out = @{
        systemMessage      = $msg
        hookSpecificOutput = @{ hookEventName = 'PreToolUse'; additionalContext = $ctx }
    } | ConvertTo-Json -Compress -Depth 5
    $w = New-Object System.IO.StreamWriter([Console]::OpenStandardOutput(), $utf8)
    $w.Write($out); $w.Flush()
    exit 0
}
catch {
    # Never get in the way of an edit.
    exit 0
}
