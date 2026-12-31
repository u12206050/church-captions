# Opens the app like a user does, takes a picture of the screen, and closes it with the window's own button.
$dir = "$env:OUT\window"; New-Item -ItemType Directory -Force $dir | Out-Null
Add-Type -AssemblyName System.Drawing, System.Windows.Forms
$p = Start-Process $env:APP -ArgumentList '--settings', "`"$dir\settings.txt`"", '--play', "`"$env:WAV`"" -PassThru
foreach ($s in 8, 14) {
    Start-Sleep $s
    $b = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $pic = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $g = [System.Drawing.Graphics]::FromImage($pic); $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $pic.Save("$dir\screen-$s.png")
}
$p.Refresh(); "running: $(-not $p.HasExited)   title: '$($p.MainWindowTitle)'   memory: $([math]::Round($p.WorkingSet64 / 1MB)) MB   processor time: $([math]::Round($p.CPU, 1)) s"
if ($p.HasExited) { "exit code $($p.ExitCode)"; exit 1 }
$null = $p.CloseMainWindow(); if ($p.WaitForExit(10000)) { "closed, exit code $($p.ExitCode)" } else { 'DID NOT CLOSE'; $p.Kill(); exit 1 }
