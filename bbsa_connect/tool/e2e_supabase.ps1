# End-to-end checks against the LOCAL Supabase stack (supabase start + functions serve).
# WIPES the local database first (supabase db reset), then loads the
# throwaway fixtures in supabase/tests/test_data.sql. Local stack only.
# Run from bbsa_connect: powershell -File tool\e2e_supabase.ps1
$ErrorActionPreference = 'Stop'
$env:Path = "C:\Program Files\Docker\Docker\resources\bin;C:\src\supabase;" + $env:Path
$ErrorActionPreference = 'Continue'
supabase db reset 2>&1 | Out-Null
if ($LASTEXITCODE) { throw 'supabase db reset failed' }
$db = docker ps --format '{{.Names}}' | Where-Object { $_ -like 'supabase_db_*' } | Select-Object -First 1
Get-Content -Raw supabase\tests\test_data.sql | docker exec -i $db psql -v ON_ERROR_STOP=1 -q -U postgres -d postgres
if ($LASTEXITCODE) { throw 'loading test data failed' }
$ErrorActionPreference = 'Stop'
$api = 'http://127.0.0.1:54321'
$key = 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH'   # local default publishable key
$pass = 0; $fail = 0

function Invoke-Api($method, $path, $body, $token) {
  $h = @{ apikey = $key; 'Content-Type' = 'application/json' }
  if ($token) { $h.Authorization = "Bearer $token" }
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method $method -Uri "$api$path" -Headers $h `
      -Body ($(if ($body) { $body | ConvertTo-Json -Depth 5 -Compress } else { $null }))
    return @{ code = [int]$r.StatusCode; data = ($r.Content | ConvertFrom-Json) }
  } catch {
    $resp = $_.Exception.Response
    if (-not $resp) { throw }
    $sr = New-Object IO.StreamReader($resp.GetResponseStream())
    $txt = $sr.ReadToEnd()
    return @{ code = [int]$resp.StatusCode; data = $(try { $txt | ConvertFrom-Json } catch { $txt }) }
  }
}
function Test-Check($name, $ok, $detail) {
  if ($ok) { $script:pass++; Write-Output "PASS  $name" }
  else { $script:fail++; Write-Output "FAIL  $name  -> $detail" }
}

# --- Login -----------------------------------------------------------------
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9001'; password = 'ujian1234' }
Test-Check 'login by member no' ($r.code -eq 200 -and $r.data.access_token) ($r | ConvertTo-Json -Compress)
$tok = $r.data.access_token
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = '0100009001'; password = 'ujian1234' }
Test-Check 'login by phone' ($r.code -eq 200 -and $r.data.access_token) ($r | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9001'; password = 'wrong' }
Test-Check 'wrong password rejected' ($r.code -eq 401) $r.code
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9999'; password = 'ujian1234' }
Test-Check 'unknown member rejected (same code)' ($r.code -eq 401) $r.code

# --- Profile / RLS ---------------------------------------------------------
$r = Invoke-Api GET '/rest/v1/members?select=member_no,expires_on,role' $null $tok
Test-Check 'member sees own row only' ($r.code -eq 200 -and @($r.data).Count -eq 1 -and $r.data[0].member_no -eq 'BBSA-9001') ($r.data | ConvertTo-Json -Compress)
$expiryBefore = [datetime]$r.data[0].expires_on
$r = Invoke-Api GET '/rest/v1/members?select=member_no' $null $null
Test-Check 'anonymous cannot list members' ($r.code -ne 200 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)

# --- Tournaments -----------------------------------------------------------
$r = Invoke-Api GET '/rest/v1/tournaments?select=id,title,registration_closes,starts_on&order=sort' $null $tok
Test-Check 'tournaments listed' ($r.code -eq 200 -and @($r.data).Count -ge 3) $r.code
$t3 = 'b0000000-0000-0000-0000-000000000003'   # individual, upcoming
$t1 = 'b0000000-0000-0000-0000-000000000001'   # team of 3, upcoming
$t4 = 'b0000000-0000-0000-0000-000000000004'   # completed
$r1 = Invoke-Api POST '/rest/v1/rpc/register_for_tournament' @{ p_tournament_id = $t3 } $tok
Test-Check 'individual registration accepted' ($r1.code -eq 200 -and $r1.data.ok) ($r1.data | ConvertTo-Json -Compress)
$r2 = Invoke-Api POST '/rest/v1/rpc/register_for_tournament' @{ p_tournament_id = $t3 } $tok
Test-Check 'second registration refused' ($r2.data.ok -ne $true) ($r2.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/register_for_tournament' @{ p_tournament_id = $t1 } $tok
Test-Check 'team event without teammates refused' ($r.data.ok -ne $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/register_for_tournament' @{ p_tournament_id = $t4 } $tok
Test-Check 'completed event closed' ($r.data.code -eq 'closed') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/tournaments?select=id,status,results_published&id=eq.$t4" $null $tok
Test-Check 'completed event has published results' ($r.data[0].results_published -eq $true) ($r.data | ConvertTo-Json -Compress)

# --- Rankings --------------------------------------------------------------
$r = Invoke-Api GET '/rest/v1/player_rankings?select=*&gender=eq.L&order=rank' $null $tok
Test-Check 'rankings (Lelaki) listed' ($r.code -eq 200 -and @($r.data).Count -ge 3) ($r.data | ConvertTo-Json -Compress)

# --- Payments: failed, pending, success, idempotent ------------------------
$c = Invoke-Api POST '/functions/v1/payments' @{ action = 'create' } $tok
Test-Check 'payment created' ($c.code -eq 200 -and $c.data.payment_id) ($c.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/payments' @{ action = 'sandbox_complete'; payment_id = $c.data.payment_id; outcome = 'failed' } $tok
Test-Check 'failed outcome recorded' ($r.data.status -eq 'failed') ($r.data | ConvertTo-Json -Compress)

$c = Invoke-Api POST '/functions/v1/payments' @{ action = 'create' } $tok
$r = Invoke-Api POST '/functions/v1/payments' @{ action = 'sandbox_complete'; payment_id = $c.data.payment_id; outcome = 'pending' } $tok
Test-Check 'pending stays pending' ($r.data.status -eq 'pending') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/payments' @{ action = 'sandbox_complete'; payment_id = $c.data.payment_id; outcome = 'success' } $tok
Test-Check 'retry of pending succeeds' ($r.data.status -eq 'success' -and $r.data.covers_until) ($r.data | ConvertTo-Json -Compress)
$r2 = Invoke-Api POST '/functions/v1/payments' @{ action = 'sandbox_complete'; payment_id = $c.data.payment_id; outcome = 'success' } $tok
Test-Check 'confirm is idempotent (same covers_until)' ($r2.data.covers_until -eq $r.data.covers_until) "$($r.data.covers_until) vs $($r2.data.covers_until)"

$m = Invoke-Api GET '/rest/v1/members?select=expires_on' $null $tok
$after = [datetime]$m.data[0].expires_on
Test-Check 'renewal extends expiry to 31 Dec next year' ($after -eq (Get-Date -Year ($expiryBefore.Year + 1) -Month 12 -Day 31).Date) "before $expiryBefore after $after"
$p = Invoke-Api GET '/rest/v1/payments?select=status&status=eq.success' $null $tok
Test-Check 'one success row per confirmed payment' (@($p.data).Count -eq 4) "success rows: $(@($p.data).Count)"

$r = Invoke-Api POST '/functions/v1/payments' @{ action = 'webhook'; provider_ref = 'SBX-x'; paid = $true } $null
Test-Check 'webhook without secret refused' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/confirm_payment' @{ p_provider_ref = 'SBX-x'; p_success = $true } $tok
Test-Check 'members cannot call confirm_payment' ($r.code -ge 400) $r.code

# --- QR verification -------------------------------------------------------
$r = Invoke-Api POST '/rest/v1/rpc/verify_member' @{ p_member_no = 'BBSA-9099' } $tok
Test-Check 'ordinary member cannot verify' ($r.code -ge 400 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$o = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9099'; password = 'ujian1234' }
$r = Invoke-Api POST '/rest/v1/rpc/verify_member' @{ p_member_no = 'BBSA-9001' } $o.data.access_token
Test-Check 'official verifies BBSA-9001 as aktif' ($r.code -eq 200 -and $r.data[0].status -eq 'aktif') ($r.data | ConvertTo-Json -Compress)

# --- Password reset --------------------------------------------------------
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-9001'; phone_last4 = '0000' }
Test-Check 'reset refused with wrong digits' ($r.code -eq 400) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-9001'; phone_last4 = '9' }
Test-Check 'reset refuses 1-digit check' ($r.code -eq 400) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-9001'; phone_last4 = '9001' }
Test-Check 'reset link sent, email masked' ($r.code -eq 200 -and $r.data.email -match '\*') ($r.data | ConvertTo-Json -Compress)

# --- Content ---------------------------------------------------------------
foreach ($t in 'announcements', 'notifications', 'gallery_albums', 'committee_members', 'contacts') {
  $r = Invoke-Api GET "/rest/v1/${t}?select=*" $null $tok
  Test-Check "$t readable" ($r.code -eq 200 -and @($r.data).Count -ge 1) $r.code
}

# --- Admin roles and member accounts --------------------------------------
$adm = (Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9100'; password = 'ujian1234' }).data.access_token
$ajk = (Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-9050'; password = 'ujian1234' }).data.access_token
$r = Invoke-Api PATCH '/rest/v1/members?member_no=eq.BBSA-9050' @{ role = 'admin' } $ajk
$r = Invoke-Api GET '/rest/v1/members?select=role&member_no=eq.BBSA-9050' $null $adm
Test-Check 'committee cannot promote itself' ($r.data[0].role -eq 'committee') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_member_role' @{ p_member_no = 'BBSA-9001'; p_role = 'admin' } $ajk
Test-Check 'committee cannot call set_member_role' ($r.data.ok -ne $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_member_role' @{ p_member_no = 'BBSA-9001'; p_role = 'admin' } $adm
Test-Check 'admin adds another admin' ($r.data.ok -eq $true -and $r.data.role -eq 'admin') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_member_role' @{ p_member_no = 'BBSA-9001'; p_role = 'member' } $adm
Test-Check 'admin demotes back to member' ($r.data.ok -eq $true -and $r.data.role -eq 'member') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_member_role' @{ p_member_no = 'BBSA-9100'; p_role = 'member' } $adm
Test-Check 'last admin cannot be demoted' ($r.data.code -eq 'last_admin') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_member_role' @{ p_member_no = 'BBSA-0000'; p_role = 'member' } $adm
Test-Check 'unknown member number reported' ($r.data.code -eq 'member_not_found') ($r.data | ConvertTo-Json -Compress)
$new = @{ action = 'create'; full_name = 'Ahli Baharu Ujian'; phone = '0100008888'; email = 'baharu.ujian@bbsa.test';
  gender = 'W'; category = 'Ahli Biasa'; role = 'admin'; expires_on = '2027-12-31'; password = 'ujian5678' }
$r = Invoke-Api POST '/functions/v1/members-admin' $new $tok
Test-Check 'ordinary member cannot create accounts' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' $new $ajk
Test-Check 'committee cannot create an admin' ($r.code -eq 403) $r.code
$new.role = 'member'
$r = Invoke-Api POST '/functions/v1/members-admin' $new $ajk
Test-Check 'committee creates a member account' ($r.code -eq 200 -and $r.data.member_no -like 'BBSA-*') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/members-admin' $new $adm
Test-Check 'duplicate phone refused' ($r.code -eq 409) $r.code
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = '0100008888'; password = 'ujian5678' }
Test-Check 'new member can log in' ($r.code -eq 200 -and $r.data.access_token) $r.code

# --- Admin content writes ---------------------------------------------------
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Ujian' } $tok
Test-Check 'member cannot create albums' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Ujian' } $ajk
Test-Check 'committee creates albums' ($r.code -eq 201) $r.code

$aid = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Album%20Ujian&limit=1' $null $ajk).data)[0].id
function Send-Image($token, $path) {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method POST -Uri "$api/storage/v1/object/gallery/$path" `
      -Headers @{ apikey = $key; Authorization = "Bearer $token"; 'Content-Type' = 'image/png' } `
      -Body ([byte[]](137, 80, 78, 71, 13, 10, 26, 10))
    return [int]$r.StatusCode
  } catch { return [int]$_.Exception.Response.StatusCode }
}
$code = Send-Image $tok "albums/$aid/member.png"
Test-Check 'member cannot upload to gallery' ($code -ge 400) $code
$code = Send-Image $ajk "albums/$aid/ajk.png"
Test-Check 'committee uploads to gallery' ($code -eq 200) $code
$r = Invoke-Api POST '/rest/v1/gallery_photos' @{ album_id = $aid; url = "$api/storage/v1/object/public/gallery/albums/$aid/ajk.png"; sort = 1 } $ajk
Test-Check 'committee adds photo to album' ($r.code -eq 201) $r.code

function Remove-Image($token, $path) {
  $body = @{ prefixes = @($path) } | ConvertTo-Json -Compress
  $r = Invoke-WebRequest -UseBasicParsing -Method DELETE -Uri "$api/storage/v1/object/gallery" `
    -Headers @{ apikey = $key; Authorization = "Bearer $token"; 'Content-Type' = 'application/json' } -Body $body
  return [bool]($r.Content -match [regex]::Escape($path))   # true if the file was deleted
}
$n = Remove-Image $tok "albums/$aid/ajk.png"
Test-Check 'member cannot delete gallery files' (-not $n) $n
$n = Remove-Image $ajk "albums/$aid/ajk.png"
Test-Check 'committee deletes gallery files' ($n) $n

Write-Output "`n$pass passed, $fail failed"
if ($fail) { exit 1 }
