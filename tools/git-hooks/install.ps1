# Installs the win-rate-reset hooks into this repo's .git/hooks (run from the project root).
$hooks = Join-Path (git rev-parse --git-dir) "hooks"
foreach ($h in "post-merge", "post-applypatch", "post-rewrite", "post-checkout") {
    $body = "#!/bin/sh`nHOOK=$h exec sh `"`$(git rev-parse --show-toplevel)/tools/git-hooks/winrate-reset-marker.sh`" `"`$@`"`n"
    [IO.File]::WriteAllText((Join-Path $hooks $h), $body.Replace("`r", ""))
}
"installed: post-merge post-applypatch post-rewrite post-checkout"
