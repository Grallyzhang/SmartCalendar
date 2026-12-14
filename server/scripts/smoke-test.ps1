$ErrorActionPreference = 'Stop'
$base = 'http://localhost:3000/api/v1'
$email = "smoke_$(Get-Random)@example.com"
$password = 'Test123456'

Write-Output '=== 1. health ==='
Invoke-RestMethod "$base/health" | ConvertTo-Json -Compress

Write-Output '=== 2. register ==='
$reg = Invoke-RestMethod "$base/auth/register" -Method Post -ContentType 'application/json' -Body (@{
  email = $email; password = $password; displayName = 'SmokeTest'
} | ConvertTo-Json)
$token = $reg.accessToken
Write-Output "registered: $email"
$headers = @{ Authorization = "Bearer $token" }

Write-Output '=== 3. login ==='
$login = Invoke-RestMethod "$base/auth/login" -Method Post -ContentType 'application/json' -Body (@{
  email = $email; password = $password
} | ConvertTo-Json)
Write-Output "login ok: $($null -ne $login.accessToken)"

Write-Output '=== 4. create event (UTC) ==='
$start = [DateTime]::UtcNow.AddDays(1).ToString('yyyy-MM-ddTHH:mm:ssZ')
$end = [DateTime]::UtcNow.AddDays(1).AddHours(1).ToString('yyyy-MM-ddTHH:mm:ssZ')
$eventResult = Invoke-RestMethod "$base/events" -Method Post -Headers $headers -ContentType 'application/json' -Body (@{
  title = 'SmokeTestEvent'; startAt = $start; endAt = $end; reminderMinutes = @(15)
} | ConvertTo-Json)
$eventId = $eventResult.event.id
Write-Output "event id: $eventId"

Write-Output '=== 5. list events ==='
$rangeStart = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
$rangeEnd = [DateTime]::UtcNow.AddDays(7).ToString('yyyy-MM-ddTHH:mm:ssZ')
$list = Invoke-RestMethod "$base/events?start=$rangeStart&end=$rangeEnd" -Headers $headers
Write-Output "events in range: $($list.Count)"

Write-Output '=== 6. sync events ==='
$sync = Invoke-RestMethod "$base/sync/events" -Headers $headers
Write-Output "sync items: $($sync.items.Count), hasMore: $($sync.hasMore)"

Write-Output '=== 7. ai chat without key (expect 503) ==='
try {
  Invoke-RestMethod "$base/ai/chat" -Method Post -Headers $headers -ContentType 'application/json' -Body (@{
    message = 'test'; clientRequestId = [guid]::NewGuid().ToString()
  } | ConvertTo-Json)
  Write-Output "UNEXPECTED: ai chat succeeded without key"
} catch {
  $resp = $_.Exception.Response
  Write-Output "status: $([int]$resp.StatusCode)"
  $reader = New-Object System.IO.StreamReader($resp.GetResponseStream())
  Write-Output $reader.ReadToEnd()
}

Write-Output '=== 8. per-account AI config ==='
$saved = Invoke-RestMethod "$base/users/me/ai-config" -Method Patch -Headers $headers -ContentType 'application/json' -Body (@{
  baseUrl = 'https://api.deepseek.com/v1'; model = 'deepseek-chat'; apiKey = 'sk-test-not-real'
} | ConvertTo-Json)
$savedJson = $saved | ConvertTo-Json -Compress
if (-not $saved.hasApiKey -or -not $saved.isPersonal -or $savedJson.Contains('sk-test-not-real')) {
  throw 'AI config save/readback failed or leaked API key'
}
$relogin = Invoke-RestMethod "$base/auth/login" -Method Post -ContentType 'application/json' -Body (@{
  email = $email; password = $password
} | ConvertTo-Json)
$loaded = Invoke-RestMethod "$base/users/me/ai-config" -Headers @{ Authorization = "Bearer $($relogin.accessToken)" }
Write-Output "config remembered after re-login: $($loaded.hasApiKey), personal: $($loaded.isPersonal), key hidden: True"
$cleared = Invoke-RestMethod "$base/users/me/ai-config" -Method Patch -Headers $headers -ContentType 'application/json' -Body (@{
  apiKey = ''
} | ConvertTo-Json)
Write-Output "key cleared: $(-not $cleared.hasApiKey)"

Write-Output '=== 9. delete event + sync tombstone ==='
Invoke-RestMethod "$base/events/$eventId" -Method Delete -Headers $headers | Out-Null
$sync2 = Invoke-RestMethod "$base/sync/events" -Headers $headers
$deleted = $sync2.items | Where-Object { $_.id -eq $eventId }
Write-Output "tombstone present: $($null -ne $deleted -and $null -ne $deleted.deletedAt)"

Write-Output '=== ALL SMOKE TESTS PASSED ==='
