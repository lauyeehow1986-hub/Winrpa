# A web server on 127.0.0.1 that answers every request after one second. Writes its port to the
# file given and ends by itself after 30 seconds.
param([string]$Out)
$srv = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
$srv.Start()
[System.IO.File]::WriteAllText($Out, "$($srv.LocalEndpoint.Port)`n")
$until = (Get-Date).AddSeconds(30)
$body = '<h1>Slow page</h1>'
$head = "HTTP/1.1 200 OK`r`nContent-Type: text/html`r`nConnection: close`r`nContent-Length: $($body.Length)`r`n`r`n"
$reply = [System.Text.Encoding]::ASCII.GetBytes($head + $body)
while ((Get-Date) -lt $until) {
  if (-not $srv.Pending()) { Start-Sleep -Milliseconds 50; continue }
  $c = $srv.AcceptTcpClient()
  try {
    # A browser may open a spare connection and send nothing on it.
    $c.ReceiveTimeout = 1000
    $s = $c.GetStream()
    $buf = New-Object byte[] 8192
    if ($s.Read($buf, 0, $buf.Length) -gt 0) {
      Start-Sleep -Seconds 1
      $s.Write($reply, 0, $reply.Length)
    }
  } catch { } finally { $c.Close() }
}
$srv.Stop()
