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
    # PowerShell 5.1 has often read the error body already: it is in ErrorDetails.
    $txt = $_.ErrorDetails.Message
    if (-not $txt) { $txt = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() }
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
$r = Invoke-Api POST '/rest/v1/rpc/register_for_tournament' @{ p_tournament_id = $t3 } $tok
Test-Check 'old register_for_tournament revoked' ($r.code -ge 400) $r.code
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
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-K901'; phone_last4 = '7001' }
Test-Check 'club reset link sent' ($r.code -eq 200 -and $r.data.email -match '\*') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-K901'; phone_last4 = '0000' }
Test-Check 'club reset refused with wrong digits' ($r.code -eq 400 -and $r.data.code -eq 'not_verified') ($r.data | ConvertTo-Json -Compress)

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
$pos = @{ action = 'create'; full_name = 'Ahli Jawatan Ujian'; phone = '0100008889'; email = 'jawatan.ujian@bbsa.test';
  gender = 'L'; category = 'Ahli Biasa'; role = 'member'; position = 'bendahari'; password = 'ujian5678' }
$r = Invoke-Api POST '/functions/v1/members-admin' $pos $ajk
Test-Check 'held office refused with holder' ($r.code -eq 409 -and $r.data.code -eq 'position_taken' -and $r.data.holder -eq 'BBSA-9060') ($r.data | ConvertTo-Json -Compress)
$pos.position = 'raja'
$r = Invoke-Api POST '/functions/v1/members-admin' $pos $adm
Test-Check 'unknown position refused on create' ($r.code -eq 400 -and $r.data.code -eq 'bad_position') ($r.data | ConvertTo-Json -Compress)
$pos.position = 'ajk'
$r = Invoke-Api POST '/functions/v1/members-admin' $pos $adm
Test-Check 'removed position refused on create' ($r.code -eq 400 -and $r.data.code -eq 'bad_position') ($r.data | ConvertTo-Json -Compress)

# --- Admin content writes ---------------------------------------------------
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Ujian' } $tok
Test-Check 'member cannot create albums' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Ujian' } $ajk
Test-Check 'committee creates albums' ($r.code -eq 201) $r.code

$aid = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Album%20Ujian&limit=1' $null $ajk).data)[0].id
function Send-File($token, $bucket, $path, $type = 'image/png') {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method POST -Uri "$api/storage/v1/object/$bucket/$path" `
      -Headers @{ apikey = $key; Authorization = "Bearer $token"; 'Content-Type' = $type } `
      -Body ([byte[]](137, 80, 78, 71, 13, 10, 26, 10))
    return [int]$r.StatusCode
  } catch { return [int]$_.Exception.Response.StatusCode }
}
function Get-File($token, $bucket, $path) {
  $h = @{ apikey = $key }
  if ($token) { $h.Authorization = "Bearer $token" }
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method GET -Uri "$api/storage/v1/object/authenticated/$bucket/$path" -Headers $h
    return [int]$r.StatusCode
  } catch { return [int]$_.Exception.Response.StatusCode }
}
$code = Send-File $tok 'albums' "$aid/member.png"
Test-Check 'member cannot upload to gallery' ($code -ge 400) $code
$code = Send-File $ajk 'albums' "$aid/ajk.png"
Test-Check 'committee uploads to gallery' ($code -eq 200) $code
$r = Invoke-Api POST '/rest/v1/gallery_photos' @{ album_id = $aid; path = "$aid/ajk.png"; sort = 1 } $ajk
Test-Check 'committee adds photo to album' ($r.code -eq 201) $r.code
Test-Check 'member downloads album photo' ((Get-File $tok 'albums' "$aid/ajk.png") -eq 200) 'download'
function Get-Public($bucket, $path) {
  try { return [int](Invoke-WebRequest -UseBasicParsing -Method GET -Uri "$api/storage/v1/object/public/$bucket/$path").StatusCode }
  catch { return [int]$_.Exception.Response.StatusCode }
}
Test-Check 'anon downloads album photo (public)' ((Get-Public 'albums' "$aid/ajk.png") -eq 200) 'anon download'
$r = Invoke-Api GET '/rest/v1/gallery_albums?select=id' $null $null
Test-Check 'anon lists albums' ($r.code -eq 200 -and @($r.data).Count -ge 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/gallery_photos?select=path' $null $null
Test-Check 'anon lists photos' ($r.code -eq 200 -and @($r.data).Count -ge 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Kejohanan'; event_date = '2026-08-15'; tournament_id = $t4 } $ajk
Test-Check 'album links to tournament' ($r.code -eq 201) $r.code
$r = Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Anon' } $null
Test-Check 'anon cannot create albums' ($r.code -ge 400) $r.code

function Remove-File($token, $bucket, $path) {
  $body = @{ prefixes = @($path) } | ConvertTo-Json -Compress
  $r = Invoke-WebRequest -UseBasicParsing -Method DELETE -Uri "$api/storage/v1/object/$bucket" `
    -Headers @{ apikey = $key; Authorization = "Bearer $token"; 'Content-Type' = 'application/json' } -Body $body
  return [bool]($r.Content -match [regex]::Escape($path))   # true if the file was deleted
}
$n = Remove-File $tok 'albums' "$aid/ajk.png"
Test-Check 'member cannot delete gallery files' (-not $n) $n
$n = Remove-File $ajk 'albums' "$aid/ajk.png"
Test-Check 'committee deletes gallery files' ($n) $n

# --- Member row column rights (security fix 20261207000000) ----------------
$before = (Invoke-Api GET '/rest/v1/members?select=expires_on' $null $tok).data[0].expires_on
$r = Invoke-Api PATCH '/rest/v1/members?member_no=eq.BBSA-9001' @{ expires_on = '2099-12-31' } $tok
$after = (Invoke-Api GET '/rest/v1/members?select=expires_on' $null $tok).data[0].expires_on
Test-Check 'member cannot extend own expiry' ($r.code -ge 400 -and $after -eq $before) "code $($r.code), $before -> $after"
$r = Invoke-Api PATCH '/rest/v1/members?member_no=eq.BBSA-9001' @{ photo_url = 'https://example.test/p.png' } $tok
$photo = (Invoke-Api GET '/rest/v1/members?select=photo_url' $null $tok).data[0].photo_url
Test-Check 'member can still change own photo' ($r.code -lt 300 -and $photo -eq 'https://example.test/p.png') "code $($r.code) photo $photo"

# --- Applications are walk-in only (v0.4) ----------------------------------
$r = Invoke-Api POST '/rest/v1/rpc/submit_application' @{
  p_full_name = 'Pemohon'; p_ic_no = '900101135678'; p_phone = '0111111111'; p_email = 'a@bbsa.test'; p_gender = 'L' } $null
Test-Check 'public application closed' ($r.code -ge 400) "$($r.code) $($r.data | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/applications' @{ full_name = 'X'; ic_no = '900101135678'; phone = '0111111111'; email = 'x@bbsa.test'; gender = 'L' } $null
Test-Check 'direct insert into applications refused' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/application_status' @{ app_id = '00000000-0000-4000-8000-000000000000' } $null
Test-Check 'application status closed' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'approve_application'; application_id = '00000000-0000-4000-8000-000000000000' } $ajk
Test-Check 'approve_application closed (410)' ($r.code -eq 410 -and $r.data.code -eq 'applications_closed') ($r.data | ConvertTo-Json -Compress)

# --- Positions and permissions ---------------------------------------------
function Get-Token($no) { (Invoke-Api POST '/functions/v1/login' @{ identifier = $no; password = 'ujian1234' }).data.access_token }
$bnd = Get-Token 'BBSA-9060'; $pbn = Get-Token 'BBSA-9061'; $pem = Get-Token 'BBSA-9070'; $ajk2 = Get-Token 'BBSA-9080'
$r = Invoke-Api POST '/rest/v1/rpc/my_access' @{} $ajk
Test-Check 'setiausaha has fees.settings' ($r.data.position -eq 'setiausaha' -and $r.data.perms -contains 'fees.settings' -and $r.data.perms -contains 'payments.confirm') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_access' @{} $tok
Test-Check 'ordinary member has no perms' (@($r.data.perms).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_access' @{} $adm
Test-Check 'system admin has every perm' (@($r.data.perms).Count -ge 21) (@($r.data.perms).Count)
$r = Invoke-Api GET '/rest/v1/association_committee?select=name,position&order=sort' $null $null
Test-Check 'AJK page lists positions publicly' ($r.code -eq 200 -and @($r.data).Count -eq 2 -and $r.data[0].position -eq 'setiausaha') ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api POST '/rest/v1/tournaments' @{ title = 'AJK Event'; starts_on = '2027-03-01'; ends_on = '2027-03-01'; venue = 'V'; venue_short = 'V' } $bnd
Test-Check 'bendahari can create tournaments' ($r.code -eq 201) $r.code
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$t3" @{ results_published = $true } $ajk2
$pub = (Invoke-Api GET "/rest/v1/tournaments?select=results_published&id=eq.$t3" $null $ajk2).data[0].results_published
Test-Check 'non-officer cannot publish results' ($pub -eq $false) "code $($r.code) published $pub"
$r = Invoke-Api POST '/rest/v1/tournament_results' @{ tournament_id = $t4; position = 3; entry_label = 'X' } $ajk2
Test-Check 'non-officer cannot change published results' ($r.code -ge 400) $r.code
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$t3" @{ results_published = $true } $ajk
$r = Invoke-Api GET "/rest/v1/tournaments?select=results_published&id=eq.$t3" $null $ajk
Test-Check 'setiausaha publishes results' ($r.data[0].results_published -eq $true) ($r.data | ConvertTo-Json -Compress)
Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$t3" @{ results_published = $false } $ajk | Out-Null

$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9001'; p_position = 'ajk' } $adm
Test-Check 'ajk position refused' ($r.data.code -eq 'bad_position') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9101'; p_position = 'pengerusi' } $ajk
Test-Check 'setiausaha assigns pengerusi' ($r.data.ok -eq $true -and $r.data.position -eq 'pengerusi') ($r.data | ConvertTo-Json -Compress)
$chair = 'BBSA-9101'
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9102'; p_position = 'bendahari' } $adm
Test-Check 'office moves to new holder' ($r.data.ok -eq $true -and $r.data.replaced_member_no -eq 'BBSA-9060') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9060'; p_position = 'bendahari' } $adm
Test-Check 'office moved back' ($r.data.ok -eq $true -and $r.data.replaced_member_no -eq 'BBSA-9102') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9001'; p_position = 'raja' } $adm
Test-Check 'unknown position refused' ($r.data.code -eq 'bad_position') ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api POST '/rest/v1/rpc/update_member' @{ p_member_no = 'BBSA-9101'; p_fields = @{ short_name = 'Pemain Satu'; phone = '+60 10-0009 1011' } } $ajk
$m1 = (Invoke-Api GET '/rest/v1/members?select=short_name,phone&member_no=eq.BBSA-9101' $null $ajk).data[0]
Test-Check 'setiausaha edits member details' ($r.data.ok -eq $true -and $m1.short_name -eq 'Pemain Satu' -and $m1.phone -eq '01000091011') ($m1 | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/update_member' @{ p_member_no = 'BBSA-9101'; p_fields = @{ phone = '0100009001' } } $ajk
Test-Check 'edit refuses a taken phone' ($r.data.code -eq 'phone_taken') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/update_member' @{ p_member_no = 'BBSA-9101'; p_fields = @{ short_name = 'X' } } $tok
Test-Check 'member cannot edit others' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api POST '/rest/v1/rpc/search_members' @{ p_query = 'Pemain Ujian' } $bnd
Test-Check 'officer searches players for results' ($r.code -eq 200 -and @($r.data).Count -ge 5 -and -not $r.data[0].phone) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/search_members' @{ p_query = 'Pemain' } $tok
Test-Check 'member cannot search members' ($r.code -ge 400) $r.code

# save_results: one transaction, players by member number
$tA = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.AJK%20Event&limit=1' $null $bnd).data)[0].id
$rows = @(@{ position = 1; entry_label = 'Pemain Satu'; member_nos = @('bbsa-9101') },
          @{ position = 2; entry_label = 'Pemain Dua'; member_nos = @('BBSA-9102') })
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = $rows } $bnd
Test-Check 'officer saves results by member number' ($r.data.ok -eq $true -and $r.data.saved -eq 2) ($r.data | ConvertTo-Json -Compress)
$bad = @(@{ position = 1; entry_label = 'Baru'; member_nos = @('BBSA-0000') })
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = $bad } $bnd
$n = @((Invoke-Api GET "/rest/v1/tournament_results?select=id,member_ids&tournament_id=eq.$tA" $null $bnd).data)
Test-Check 'unknown player writes nothing' ($r.data.code -eq 'member_not_found' -and $n.Count -eq 2 -and @($n[0].member_ids).Count -eq 1) "$($r.data | ConvertTo-Json -Compress) rows $($n.Count)"
$dup = @(@{ position = 1; entry_label = 'A' }, @{ position = 1; entry_label = 'a' })
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = $dup } $bnd
Test-Check 'duplicate result refused' ($r.data.code -eq 'duplicate_result') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = $rows; p_publish = $true } $ajk2
Test-Check 'non-officer cannot publish via save_results' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $t4; p_rows = $rows } $ajk2
Test-Check 'non-officer cannot replace published results' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = @($rows[0]); p_publish = $true } $ajk
$st = (Invoke-Api GET "/rest/v1/tournaments?select=status,results_published&id=eq.$tA" $null $ajk).data[0]
Test-Check 'setiausaha saves and publishes' ($r.data.ok -eq $true -and $r.data.saved -eq 1 -and $st.results_published -eq $true -and $st.status -eq 'completed') "$($r.data | ConvertTo-Json -Compress) $($st | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tA; p_rows = @(); p_publish = $false } $ajk
Test-Check 'setiausaha clears and unpublishes' ($r.data.ok -eq $true -and $r.data.saved -eq 0 -and $r.data.published -eq $false) ($r.data | ConvertTo-Json -Compress)

# --- Profile photo (upsert, as the app does) --------------------------------
$muid = (Invoke-Api GET '/auth/v1/user' $null $tok).data.id
function Send-Avatar($token, $path) {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method POST -Uri "$api/storage/v1/object/avatars/$path" `
      -Headers @{ apikey = $key; Authorization = "Bearer $token"; 'Content-Type' = 'image/jpeg'; 'x-upsert' = 'true' } `
      -Body ([byte[]](255, 216, 255, 224))
    return [int]$r.StatusCode
  } catch { return [int]$_.Exception.Response.StatusCode }
}
Test-Check 'member uploads profile photo with upsert' ((Send-Avatar $tok "$muid/photo_1.jpg") -eq 200) $muid
Test-Check 'member replaces profile photo' ((Send-Avatar $tok "$muid/photo_1.jpg") -eq 200) 'second upsert'
Test-Check 'member cannot write another avatar folder' ((Send-Avatar $ajk2 "$muid/photo_2.jpg") -ge 400) 'ajk2'

# --- Payment info (bank account + DuitNow QR) ------------------------------
$r = Invoke-Api PATCH '/rest/v1/payment_info?id=eq.1' @{ bank_name = 'Bank Ujian'; account_name = ' BBSA Ujian '; account_no = '1234-5678' } $bnd
Test-Check 'bendahari sets bank details' ($r.code -lt 300) $r.code
$r = Invoke-Api PATCH '/rest/v1/payment_info?id=eq.1' @{ account_no = '9999' } $tok
$r2 = Invoke-Api GET '/rest/v1/payment_info?select=bank_name,account_name,account_no,updated_by' $null $tok
Test-Check 'member reads bank details, cannot change them' ($r2.data[0].account_no -eq '1234-5678' -and $r2.data[0].account_name -eq 'BBSA Ujian' -and $r2.data[0].updated_by) ($r2.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/payment_info?select=account_no' $null $null
Test-Check 'anonymous cannot read bank details' ($r.code -ge 400 -or @($r.data).Count -eq 0) "$($r.code) $($r.data | ConvertTo-Json -Compress)"
$code = Send-File $bnd 'payment_qr' 'duitnow.png'
Test-Check 'bendahari uploads payment QR' ($code -eq 200) $code
Test-Check 'member cannot upload payment QR' ((Send-File $tok 'payment_qr' 'palsu.png') -ge 400) 'member'
Test-Check 'member downloads payment QR' ((Get-File $tok 'payment_qr' 'duitnow.png') -eq 200) 'member'
Test-Check 'anonymous downloads payment QR (v0.6.1: teams pay contributions by QR)' ((Get-File $null 'payment_qr' 'duitnow.png') -eq 200) 'anon'

# --- Clubs: login, RM60 fee, receipt + Bendahari review ---------------------
$club = Get-Token 'BBSA-K901'
$uid = '11111111-1111-1111-1111-111111111111'
$cuid = 'c1000000-0000-0000-0000-000000000001'
Test-Check 'club login by club no' ([bool]$club) 'no token'
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = '0100007001'; password = 'ujian1234' }
Test-Check 'club login by contact phone' ($r.code -eq 200 -and $r.data.access_token) $r.code
$r = Invoke-Api GET '/rest/v1/clubs?select=club_no,expires_on' $null $club
Test-Check 'club sees own club only' ($r.code -eq 200 -and @($r.data).Count -eq 1 -and $r.data[0].club_no -eq 'BBSA-K901') ($r.data | ConvertTo-Json -Compress)
$exp0 = $r.data[0].expires_on
$r = Invoke-Api GET '/rest/v1/clubs?select=club_no' $null $null
Test-Check 'anon cannot list clubs' ($r.code -ge 400 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_access' @{} $club
Test-Check 'club my_access kind' ($r.data.kind -eq 'club' -and @($r.data.perms).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_access' @{} $ajk
Test-Check 'officer my_access kind' ($r.data.kind -eq 'officer') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club
Test-Check 'my_club shows state' ($r.data.club_no -eq 'BBSA-K901' -and $r.data.state -eq 'aktif') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/payment_info?select=account_no' $null $club
Test-Check 'club reads bank details' (@($r.data).Count -eq 1 -and $r.data[0].account_no -eq '1234-5678') ($r.data | ConvertTo-Json -Compress)
Test-Check 'club downloads payment QR' ((Get-File $club 'payment_qr' 'duitnow.png') -eq 200) 'club'

$code = Send-File $club 'receipts' "$cuid/resit.pdf" 'application/pdf'
Test-Check 'club uploads PDF receipt' ($code -eq 200) $code
$code = Send-File $club 'receipts' "55555555-5555-5555-5555-555555555555/palsu.png"
Test-Check 'club cannot upload into another folder' ($code -ge 400) $code
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$cuid/tiada.pdf" } $club
Test-Check 'missing receipt refused' ($r.data.code -eq 'receipt_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$cuid/resit.pdf"; p_note = 'Pindahan Maybank' } $club
Test-Check 'club submits receipt, RM60 pending' ($r.data.ok -eq $true -and $r.data.status -eq 'pending' -and [double]$r.data.amount -eq 60) ($r.data | ConvertTo-Json -Compress)
$payId = $r.data.payment_id
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$cuid/resit.pdf" } $club
Test-Check 'second pending refused' ($r.data.code -eq 'already_pending') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$uid/resit.pdf" } $tok
Test-Check 'person account cannot pay fees' ($r.data.code -eq 'not_club') ($r.data | ConvertTo-Json -Compress)
Test-Check 'other account cannot read receipt' ((Get-File $ajk2 'receipts' "$cuid/resit.pdf") -ge 400) 'ajk2'
Test-Check 'bendahari reads receipt' ((Get-File $bnd 'receipts' "$cuid/resit.pdf") -eq 200) 'bendahari'
$r = Invoke-Api POST '/rest/v1/rpc/payment_queue' @{ p_status = 'pending' } $bnd
Test-Check 'bendahari sees club in pending queue' (@($r.data | Where-Object { $_.payment_id -eq $payId -and $_.club_no -eq 'BBSA-K901' -and $_.club_name -eq 'Kelab Ujian Satu' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/notifications?select=title,body,link_type&link_id=eq.$payId&member_id=eq.a0000000-0000-0000-0000-000000000060" $null $bnd
Test-Check 'bendahari notified of new receipt' (@($r.data).Count -eq 1 -and $r.data[0].link_type -eq 'payment' -and $r.data[0].body -like '*BBSA-K901*') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/notifications?select=title&link_id=eq.$payId" $null $ajk2
Test-Check 'non-officer not notified of payments' (@($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/payment_queue' @{ p_status = 'pending' } $club
Test-Check 'club cannot see queue' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $payId; p_approve = $true } $pbn
Test-Check 'non-officer cannot approve (9061)' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $payId; p_approve = $true } $bnd
$exp1 = (Invoke-Api GET '/rest/v1/clubs?select=expires_on' $null $club).data[0].expires_on
Test-Check 'bendahari approves, club expiry extended' ($r.data.ok -eq $true -and $r.data.status -eq 'success' -and $exp1 -eq $r.data.expires_on -and $exp1 -gt $exp0) "$exp0 -> $exp1 $($r.data | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $payId; p_approve = $false; p_note = 'x' } $bnd
Test-Check 'reviewed payment cannot be reviewed again' ($r.data.code -eq 'not_pending') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/notifications?select=title&link_id=eq.$payId" $null $club
Test-Check 'club notified of approval' (@($r.data | Where-Object { $_.title -eq 'Yuran diluluskan' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/notifications?select=title&link_id=eq.$payId" $null $tok
Test-Check 'club notification hidden from others' (@($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/payments?select=id,status' $null $club
Test-Check 'club sees own payment history' (@($r.data | Where-Object { $_.id -eq $payId }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/void_payment' @{ p_payment_id = $payId; p_note = 'Salah rekod' } $pbn
Test-Check 'non-officer cannot void' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/void_payment' @{ p_payment_id = $payId; p_note = '' } $bnd
Test-Check 'void needs a note' ($r.data.code -eq 'note_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/void_payment' @{ p_payment_id = $payId; p_note = 'Salah rekod' } $bnd
$exp2 = (Invoke-Api GET '/rest/v1/clubs?select=expires_on' $null $club).data[0].expires_on
Test-Check 'bendahari voids, club expiry restored' ($r.data.ok -eq $true -and $exp2 -eq $exp0) "$exp0 -> $exp2"

$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$cuid/resit.pdf" } $club
Test-Check 'club resubmits, pending' ($r.data.ok -eq $true -and $r.data.status -eq 'pending') ($r.data | ConvertTo-Json -Compress)
$cashId = $r.data.payment_id
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $cashId; p_approve = $false } $bnd
Test-Check 'reject needs a note' ($r.data.code -eq 'note_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $cashId; p_approve = $false; p_note = 'Wang tidak diterima' } $bnd
Test-Check 'bendahari rejects with note' ($r.data.ok -eq $true -and $r.data.status -eq 'rejected') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/record_payment' @{ p_club_no = 'bbsa-k901'; p_method = 'cash' } $bnd
Test-Check 'bendahari records club cash, confirmed at once' ($r.data.ok -eq $true -and $r.data.status -eq 'success' -and $r.data.club_no -eq 'BBSA-K901' -and $r.data.expires_on) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/record_payment' @{ p_club_no = 'BBSA-K999'; p_method = 'cash' } $bnd
Test-Check 'unknown club reported' ($r.data.code -eq 'club_not_found') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/record_payment' @{ p_club_no = 'BBSA-K901'; p_method = 'cash' } $ajk2
Test-Check 'non-officer cannot record payments (9080)' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)

# Terminated club, termination and reinstatement
$club2 = Get-Token 'BBSA-K902'
$c2uid = 'c2000000-0000-0000-0000-000000000002'
Send-File $club2 'receipts' "$c2uid/resit.png" | Out-Null
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$c2uid/resit.png" } $club2
Test-Check 'terminated club cannot pay' ($r.data.code -eq 'club_terminated') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/record_payment' @{ p_club_no = 'BBSA-K902'; p_method = 'cash' } $bnd
Test-Check 'officer cannot record payment for terminated club' ($r.data.code -eq 'club_terminated') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/submit_fee_payment' @{ p_receipt_path = "$cuid/resit.pdf" } $club
$pendId = $r.data.payment_id
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = ' ' } $ajk
Test-Check 'terminate needs reason' ($r.data.code -eq 'reason_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = 'Yuran tidak dibayar' } $ajk2
Test-Check 'non-officer cannot terminate' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = 'Yuran tidak dibayar' } $ajk
$st = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club).data.state
Test-Check 'setiausaha terminates club' ($r.data.ok -eq $true -and $st -eq 'ditamatkan') "$st $($r.data | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $pendId; p_approve = $true } $bnd
Test-Check 'pending payment of terminated club cannot be approved' ($pendId -and $r.data.code -eq 'club_terminated') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/notifications?select=title' $null $club
Test-Check 'club notified of termination' (@($r.data | Where-Object { $_.title -eq 'Keahlian kelab ditamatkan' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/reinstate_club' @{ p_club_no = 'BBSA-K901' } $ajk
$st = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club).data.state
Test-Check 'setiausaha reinstates club' ($r.data.ok -eq $true -and $st -eq 'aktif') "$st $($r.data | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/rpc/review_payment' @{ p_payment_id = $pendId; p_approve = $true } $bnd
Test-Check 'payment approved after reinstatement' ($r.data.ok -eq $true -and $r.data.status -eq 'success') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/list_clubs' @{} $bnd
Test-Check 'officer lists clubs' ($r.code -eq 200 -and @($r.data).Count -ge 2 -and @($r.data | Where-Object { $_.club_no -eq 'BBSA-K902' -and $_.state -eq 'ditamatkan' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/list_clubs' @{} $club
Test-Check 'club cannot list clubs' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/verify_club' @{ p_club_no = 'BBSA-K901' } $o.data.access_token
Test-Check 'official verifies club card' ($r.code -eq 200 -and $r.data[0].state -eq 'aktif') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/verify_club' @{ p_club_no = 'BBSA-K901' } $club
Test-Check 'club cannot verify cards' ($r.code -ge 400) $r.code

# Officers create club accounts (after the walk-in approval)
$nc = @{ action = 'create_club'; name = 'Kelab Baharu'; contact1_name = 'Ali'; contact1_phone = '010-000 7003';
  contact2_name = 'Abu'; contact2_phone = '0100007004'; email = 'kelab.baharu@bbsa.test'; password = 'ujian5678' }
$r = Invoke-Api POST '/functions/v1/members-admin' $nc $club
Test-Check 'club cannot create club' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' $nc $ajk2
Test-Check 'non-officer cannot create club' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' $nc $ajk
Test-Check 'officer creates club' ($r.code -eq 200 -and $r.data.club_no -like 'BBSA-K*') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = '0100007003'; password = 'ujian5678' }
Test-Check 'new club can log in' ($r.code -eq 200 -and $r.data.access_token) $r.code
$nc.email = 'kelab.lain@bbsa.test'
$r = Invoke-Api POST '/functions/v1/members-admin' $nc $ajk
Test-Check 'duplicate club phone refused' ($r.code -eq 409 -and $r.data.code -eq 'phone_taken') ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api PATCH '/rest/v1/payments?member_id=eq.a0000000-0000-0000-0000-000000000001' @{ status = 'success' } $bnd
Test-Check 'payments not editable directly' ($r.code -ge 400 -or @($r.data).Count -eq 0) $r.code
$r = Invoke-Api PATCH '/rest/v1/fee_settings?id=eq.1' @{ annual_fee = 60 } $pem
$fee = (Invoke-Api GET '/rest/v1/fee_settings?select=annual_fee' $null $tok).data[0].annual_fee
Test-Check 'fee is RM60, non-officer cannot change it' ([double]$fee -eq 60) $fee
$r = Invoke-Api PATCH '/rest/v1/fee_settings?id=eq.1' @{ annual_fee = 55 } $bnd
$fee = (Invoke-Api GET '/rest/v1/fee_settings?select=annual_fee' $null $tok).data[0].annual_fee
Test-Check 'bendahari changes fee' ([double]$fee -eq 55) $fee
Invoke-Api PATCH '/rest/v1/fee_settings?id=eq.1' @{ annual_fee = 60 } $bnd | Out-Null

$r = Invoke-Api POST '/rest/v1/rpc/set_acting' @{ p_member_no = 'BBSA-9061'; p_until = (Get-Date).AddDays(7).ToString('yyyy-MM-dd') } $adm
Test-Check 'set_acting removed' ($r.code -ge 400) $r.code

# --- Audit log --------------------------------------------------------------
$r = Invoke-Api POST '/rest/v1/rpc/audit_entries' @{ p_table = 'payments' } $bnd
Test-Check 'bendahari reads payment audit' ($r.code -eq 200 -and @($r.data | Where-Object { $_.actor_member_no -eq 'BBSA-9060' }).Count -ge 1) "rows $(@($r.data).Count)"
$r = Invoke-Api POST '/rest/v1/rpc/audit_entries' @{ p_table = 'members' } $bnd
Test-Check 'position changes are logged' (@($r.data | Where-Object { $_.after.position -eq 'pengerusi' }).Count -ge 1) "rows $(@($r.data).Count)"
$r = Invoke-Api POST '/rest/v1/rpc/audit_entries' @{} $ajk2
Test-Check 'non-officer cannot read audit' ($r.code -ge 400) $r.code
$r = Invoke-Api GET '/rest/v1/audit_log?select=id' $null $ajk2
Test-Check 'audit table hidden from AJK' ($r.code -ge 400 -or @($r.data).Count -eq 0) $r.code
$r = Invoke-Api DELETE '/rest/v1/audit_log?id=gt.0' $null $adm
$n = @((Invoke-Api POST '/rest/v1/rpc/audit_entries' @{} $adm).data).Count
Test-Check 'audit log cannot be deleted' ($n -gt 0) $n

# --- Rankings: season, top 10, participation points -------------------------
$r = Invoke-Api POST '/rest/v1/rpc/top_rankings' @{} $null
$l = @($r.data | Where-Object { $_.gender -eq 'L' })
Test-Check 'top rankings this season, max 10 per gender' ($r.code -eq 200 -and $l.Count -ge 3 -and $l.Count -le 10 -and $l[0].rank -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/top_rankings' @{ p_season = 2020 } $null
Test-Check 'old season empty (yearly reset)' (@($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH '/rest/v1/points_rules?position=eq.1' @{ points = 999 } $tok
$p1 = (Invoke-Api GET '/rest/v1/points_rules?select=points&position=eq.1' $null $tok).data[0].points
Test-Check 'member cannot change points table' ($p1 -eq 100) $p1
$p0 = (Invoke-Api GET '/rest/v1/points_rules?select=points&position=eq.0' $null $tok).data[0].points
Test-Check 'participation points preset' ($p0 -eq 10) $p0

# --- Public tournament entries and categories (v0.4) -----------------------
$tB = 'b0000000-0000-0000-0000-000000000005'; $tV = 'b0000000-0000-0000-0000-000000000006'
$tVM = 'b0000000-0000-0000-0000-000000000007'; $tTM = 'b0000000-0000-0000-0000-000000000008'
$tW = 'b0000000-0000-0000-0000-000000000009'
function New-Mykad($name, $ic) { @{ full_name = $name; id_type = 'mykad'; id_no = $ic } }
function New-Foreign($name, $no, $country, $g, $by) { @{ full_name = $name; id_type = 'other'; id_no = $no; country = $country; gender = $g; birth_year = $by } }
function Register-Entry($t, $team, $players, $token = $null) {
  Invoke-Api POST '/rest/v1/rpc/register_entry' @{ p_tournament_id = $t; p_team_name = $team; p_contact_phone = '012-345 6789'; p_players = @($players) } $token
}
$r = Register-Entry $tB 'Pasukan A' @((New-Mykad 'Ali Ujian' '900101-13-5671'), (New-Mykad 'Abu Ujian' '910202135673'))
Test-Check 'anon registers beregu with mykad' ($r.code -eq 200 -and $r.data.ok -eq $true -and $r.data.entry_id) ($r.data | ConvertTo-Json -Compress)
$entryA = $r.data.entry_id
$r = Invoke-Api POST '/rest/v1/rpc/public_entries' @{ p_tournament_id = $tB } $null
Test-Check 'public entries show names only' ($r.code -eq 200 -and @($r.data).Count -eq 1 -and $r.data[0].players -contains 'Ali Ujian' -and -not ($r.data[0].PSObject.Properties.Name -contains 'id_no') -and -not ($r.data[0].PSObject.Properties.Name -contains 'contact_phone')) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/entry_players?select=id_no' $null $null
Test-Check 'anon cannot read entry_players' ($r.code -ge 400 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/entry_players?select=id_no' $null $club
Test-Check 'club cannot read entry_players' ($r.code -ge 400 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan B' @((New-Mykad 'Ali Lagi' '900101135671'), (New-Mykad 'Siti' '920303135674'))
Test-Check 'duplicate player refused' ($r.data.code -eq 'duplicate_player' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan C' @((New-Mykad 'X' '930303135675'), (New-Mykad 'Y' '930303-13-5675'))
Test-Check 'duplicate within team refused' ($r.data.code -eq 'duplicate_player' -and $r.data.index -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan D' @((New-Mykad 'X' '93030313567'), (New-Mykad 'Y' '940404135677'))
Test-Check 'bad mykad refused' ($r.data.code -eq 'bad_id' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan E' @((New-Foreign 'John' 'B1234567' 'Brunei' 'L' ((Get-Date).Year + 1)), (New-Mykad 'Y' '940404135677'))
Test-Check 'future birth year refused' ($r.data.code -eq 'bad_birth_year' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan F' @((New-Mykad 'Y' '940404135677'))
Test-Check 'wrong team size refused' ($r.data.code -eq 'team_size' -and $r.data.team_size -eq 2) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB ' ' @((New-Mykad 'X' '930303135675'), (New-Mykad 'Y' '940404135677'))
Test-Check 'team name required' ($r.data.code -eq 'team_name_required') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tV 'Veteran A' @((New-Mykad 'Tua' '820315135679'), (New-Mykad 'Muda' '830101135671'))
Test-Check 'veteran age enforced' ($r.data.code -eq 'category_rule' -and $r.data.rule -eq 'veteran_age') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tV 'Veteran B' @((New-Mykad 'Tua' '820315135679'), (New-Mykad 'Tua Dua' '821231135673'))
Test-Check 'veteran age counts by year' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tVM 'Mix A' @((New-Mykad 'A' '820315135679'), (New-Mykad 'B' '800101135675'), (New-Mykad 'C' '950101135677'))
Test-Check 'veteran mix needs exactly one 45+' ($r.data.code -eq 'category_rule' -and $r.data.rule -eq 'veteran_mix') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tVM 'Mix B' @((New-Mykad 'B' '800101135675'), (New-Mykad 'C' '950101135677'), (New-Mykad 'D' '960101135679'))
Test-Check 'veteran mix one 45+ accepted' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tTM 'TM A' @((New-Mykad 'A' '900101135671'), (New-Mykad 'B' '910101135673'), (New-Mykad 'C' '920101135675'))
Test-Check 'triple mix needs both genders' ($r.data.code -eq 'category_rule' -and $r.data.rule -eq 'mix_gender') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tTM 'TM B' @((New-Mykad 'A' '900101135671'), (New-Mykad 'B' '910101135673'), (New-Mykad 'Siti' '920101135672'))
Test-Check 'triple mix 2+1 accepted' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tW 'Wanita A' @((New-Mykad 'Siti' '900101135672'), (New-Mykad 'Ali' '910101135671'))
Test-Check 'wanita women only' ($r.data.code -eq 'category_rule' -and $r.data.rule -eq 'wanita_only') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tW 'Wanita Brunei' @((New-Foreign 'Nur Brunei' 'a 987-6543' 'Brunei' 'W' 1990), (New-Mykad 'Siti' '900101135672'))
Test-Check 'foreign player accepted' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tW 'Wanita Brunei 2' @((New-Foreign 'Nur Brunei' 'A9876543' 'Brunei' 'W' 1990), (New-Mykad 'Siti Dua' '920202135674'))
Test-Check 'foreign ID with other punctuation is duplicate' ($r.data.code -eq 'duplicate_player' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tW 'Wanita Palsu' @((New-Foreign 'Orang Sini' '850505-13-5674' 'Brunei' 'W' 1985), (New-Mykad 'Siti Tiga' '930303135676'))
Test-Check 'MyKad number entered as foreign ID refused' ($r.data.code -eq 'use_mykad' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tW 'Wanita Malaysia' @((New-Foreign 'Orang Sana' 'A1234567' 'Malaysia' 'W' 1990), (New-Mykad 'Siti Empat' '940404135678'))
Test-Check 'Malaysian player must use MyKad' ($r.data.code -eq 'use_mykad' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tW } $bnd
$fp = @($r.data | Where-Object { $_.team_name -eq 'Wanita Brunei' })
Test-Check 'officer sees ID and check-on-site flag' ($fp.Count -eq 1 -and $fp[0].check_on_site -eq $true -and @($fp[0].players | Where-Object { $_.id_no -eq 'A9876543' -and $_.country -eq 'Brunei' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tW } $null
Test-Check 'anon cannot list entries with IDs' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tW } $ajk2
Test-Check 'non-officer cannot list entries' ($r.code -ge 400) $r.code
$r = Register-Entry $t4 'Lewat' @((New-Mykad 'X' '930303135675'), (New-Mykad 'Y' '940404135677'))
Test-Check 'closed tournament refused' ($r.data.code -eq 'closed') ($r.data | ConvertTo-Json -Compress)
$r = Register-Entry $tB 'Pasukan G' @((New-Mykad 'G1' '930303135675'), (New-Mykad 'G2' '940404135677')) $club
Test-Check 'club registers, entry linked to club' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tB } $bnd
Test-Check 'entry shows club number' (@($r.data | Where-Object { $_.team_name -eq 'Pasukan G' -and $_.club_no -eq 'BBSA-K901' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Register-Entry $tB 'Pasukan H' @((New-Mykad 'H1' '950505135671'), (New-Mykad 'H2' '960606135673'))
Test-Check 'full tournament refused' ($r.data.code -eq 'full') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $entryA } $ajk2
Test-Check 'non-officer cannot cancel entry' ($r.data.code -eq 'not_authorized' -or $r.code -ge 400) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $entryA } $bnd
$n = @((Invoke-Api POST '/rest/v1/rpc/public_entries' @{ p_tournament_id = $tB } $null).data).Count
Test-Check 'officer cancels entry' ($r.data.ok -eq $true -and $n -eq 1) "$n $($r.data | ConvertTo-Json -Compress)"
$r = Register-Entry $tB 'Pasukan A2' @((New-Mykad 'Ali Ujian' '900101135671'), (New-Mykad 'Abu Ujian' '910202135673'))
Test-Check 'cancelled players may enter again' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/takwim' @{} $null
$done = @($r.data | Where-Object { $_.tournament_id -eq $t4 })
$up = @($r.data | Where-Object { $_.tournament_id -eq $tB })
Test-Check 'takwim lists winners' ($r.code -eq 200 -and $done.Count -eq 1 -and $done[0].winners[0].position -eq 1 -and $done[0].winners[0].entry_label -eq 'Pemain Ujian 1') ($done | ConvertTo-Json -Compress -Depth 5)
Test-Check 'takwim lists upcoming bookings' ($up.Count -eq 1 -and $up[0].category -eq 'beregu' -and $null -eq $up[0].winners) ($up | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/takwim' @{ p_year = 2026 } $null
Test-Check 'takwim filters by year' (@($r.data | Where-Object { $_.tournament_id -eq $tB }).Count -eq 0 -and @($r.data | Where-Object { $_.tournament_id -eq $t4 }).Count -eq 1) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Kategori Ujian'; starts_on = '2027-09-01'; ends_on = '2027-09-01'; venue = 'V'; venue_short = 'V'; category = 'triple_veteran' } $bnd
$tt = @((Invoke-Api GET '/rest/v1/tournaments?select=team_size,category&title=eq.Kategori%20Ujian' $null $null).data)
Test-Check 'category sets team size' ($r.code -eq 201 -and $tt[0].team_size -eq 3) ($tt | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Kategori Salah'; starts_on = '2027-09-01'; ends_on = '2027-09-01'; venue = 'V'; venue_short = 'V'; category = 'individu' } $bnd
Test-Check 'unknown category refused' ($r.code -ge 400) $r.code

# --- Retention: albums after 1 year, player IDs after 30 days (v0.4) ------
function Invoke-Retention($secret) {
  $h = @{ apikey = $key; 'Content-Type' = 'application/json' }
  if ($secret) { $h['x-cron-secret'] = $secret }
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method POST -Uri "$api/functions/v1/retention" -Headers $h -Body '{}'
    return @{ code = [int]$r.StatusCode; data = ($r.Content | ConvertFrom-Json) }
  } catch { return @{ code = [int]$_.Exception.Response.StatusCode; data = $null } }
}
Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Lama'; event_date = (Get-Date).AddYears(-1).AddDays(-2).ToString('yyyy-MM-dd') } $ajk | Out-Null
Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Baru'; event_date = (Get-Date).AddMonths(-1).ToString('yyyy-MM-dd') } $ajk | Out-Null
$oid = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Album%20Lama' $null $null).data)[0].id
$rid = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Album%20Baru' $null $null).data)[0].id
Send-File $ajk 'albums' "$oid/lama.png" | Out-Null
Send-File $ajk 'albums' "$oid/lama_t.png" | Out-Null
Send-File $ajk 'albums' "$oid/sisa.png" | Out-Null
Invoke-Api POST '/rest/v1/gallery_photos' @{ album_id = $oid; path = "$oid/lama.png"; thumb_path = "$oid/lama_t.png"; sort = 1 } $ajk | Out-Null
Send-File $ajk 'albums' "$rid/baru.png" | Out-Null
Invoke-Api POST '/rest/v1/gallery_photos' @{ album_id = $rid; path = "$rid/baru.png"; sort = 1 } $ajk | Out-Null
$r = Invoke-Retention $null
Test-Check 'retention needs secret' ($r.code -eq 403) $r.code
$r = Invoke-Retention 'salah'
Test-Check 'retention refuses wrong secret' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/purge_player_ids' @{} $bnd
Test-Check 'officers cannot call purge_player_ids' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/expired_albums' @{} $null
Test-Check 'anon cannot call expired_albums' ($r.code -ge 400) $r.code
$r = Invoke-Retention 'ujian-cron-secret'
Test-Check 'retention runs with secret' ($r.code -eq 200 -and $r.data.ok -eq $true -and $r.data.albums_deleted -ge 1 -and $r.data.ids_cleared -ge 2) ($r.data | ConvertTo-Json -Compress)
Test-Check 'retention reports failed albums' ($null -ne $r.data.failed_albums -and @($r.data.failed_albums).Count -eq 0) ($r.data | ConvertTo-Json -Compress)
$n = @((Invoke-Api GET "/rest/v1/gallery_albums?select=id&id=eq.$oid" $null $null).data).Count
Test-Check 'retention deletes old album' ($n -eq 0) $n
Test-Check 'retention deletes old album files' ((Get-Public 'albums' "$oid/lama.png") -ge 400) 'old file'
Test-Check 'retention deletes old album thumbnails and stray files' ((Get-Public 'albums' "$oid/lama_t.png") -ge 400 -and (Get-Public 'albums' "$oid/sisa.png") -ge 400) 'thumb, stray'
$n = @((Invoke-Api GET "/rest/v1/gallery_albums?select=id&id=eq.$rid" $null $null).data).Count
Test-Check 'retention keeps recent album' ($n -eq 1 -and (Get-Public 'albums' "$rid/baru.png") -eq 200) $n
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = 'b0000000-0000-0000-0000-00000000000a' } $bnd
Test-Check 'retention clears ids after 30 days' (@($r.data[0].players | Where-Object { $_.id_no }).Count -eq 0 -and $r.data[0].players[0].full_name -eq 'Lama Satu' -and $r.data[0].players[0].birth_year -eq 1980) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = 'b0000000-0000-0000-0000-00000000000b' } $bnd
Test-Check 'retention keeps recent ids' (@($r.data[0].players | Where-Object { $_.id_no }).Count -eq 2) ($r.data | ConvertTo-Json -Compress -Depth 5)

# --- Club-hosted tournaments (v0.5): approved by letter, entered by officers ---
$club3 = Get-Token 'BBSA-K903'; $club4 = Get-Token 'BBSA-K904'
$k1 = 'd0000000-0000-0000-0000-000000000901'; $k3 = 'd0000000-0000-0000-0000-000000000903'
$k4 = 'd0000000-0000-0000-0000-000000000904'; $tC = 'b0000000-0000-0000-0000-00000000000c'
$pub = "$api/storage/v1/object/public/gallery"
function Get-Notes($token, $title) { ,@((Invoke-Api GET "/rest/v1/notifications?select=id,body&title=eq.$([uri]::EscapeDataString($title))" $null $token).data) }
function New-ClubT($title, $start, $hostId) {
  Invoke-Api POST '/rest/v1/tournaments' @{ title = $title; starts_on = $start; ends_on = $start; venue = 'Padang Ujian'; venue_short = 'Padang'; category = 'beregu'; capacity = 16; host_club_id = $hostId } $bnd | Out-Null
  @((Invoke-Api GET "/rest/v1/tournaments?select=id&title=eq.$([uri]::EscapeDataString($title))" $null $null).data)[0].id
}
$r = Invoke-Api POST '/rest/v1/rpc/submit_tournament' @{ p_fields = @{ title = 'X' } } $club
Test-Check 'in-app tournament requests are removed' ($r.code -eq 404) $r.code
$tH = New-ClubT 'Kelab Satu Hos' '2027-11-13' $k1
$r = Invoke-Api GET "/rest/v1/tournaments?select=host_club_id&id=eq.$tH" $null $null
Test-Check 'officer creates tournament for a club, public sees it' ($tH -and $r.data[0].host_club_id -eq $k1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/takwim' @{ p_year = 2027 } $null
Test-Check 'takwim shows host name' (@($r.data | Where-Object { $_.tournament_id -eq $tH -and $_.host_name -eq 'Kelab Ujian Satu' }).Count -eq 1 -and @($r.data | Where-Object { $_.tournament_id -eq $tB -and $_.host_name -eq 'BBSA' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress -Depth 5)
Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Gambar Ujian Selesai'; event_date = '2026-08-20'; tournament_id = $t4 } $bnd | Out-Null
$alb = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Gambar%20Ujian%20Selesai' $null $null).data)[0].id
$r = Invoke-Api POST '/rest/v1/rpc/takwim' @{} $null
$done = @($r.data | Where-Object { $_.tournament_id -eq $t4 }); $up = @($r.data | Where-Object { $_.tournament_id -eq $tB })
Test-Check 'takwim links the photo album of a finished tournament' ($alb -and $done.Count -eq 1 -and $done[0].album_id -eq $alb -and $up.Count -eq 1 -and $null -eq $up[0].album_id -and ($up[0].PSObject.Properties.Name -contains 'album_id')) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Kelab Curi'; starts_on = '2027-11-27'; ends_on = '2027-11-27'; venue = 'V'; venue_short = 'V'; category = 'beregu'; host_club_id = $k1 } $club
$n = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Kelab%20Curi' $null $bnd).data).Count
Test-Check 'club cannot create tournaments' ($r.code -ge 400 -and $n -eq 0) "$($r.code) $n"
Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$tH" @{ title = 'Diubah Kelab' } $club | Out-Null
$ti = @((Invoke-Api GET "/rest/v1/tournaments?select=title&id=eq.$tH" $null $null).data)[0].title
Test-Check 'club cannot edit its tournament through REST' ($ti -eq 'Kelab Satu Hos') $ti
Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$tH" @{ venue = 'Gelanggang Baharu' } $bnd | Out-Null
Test-Check 'officer edit notifies host' ((Get-Notes $club 'Butiran kejohanan dikemas kini').Count -ge 1) ''
$e1 = (Register-Entry $tH 'Pasukan H1' @((New-Mykad 'Ali Hos' '900101135671'), (New-Mykad 'Abu Hos' '910202135673'))).data.entry_id
$e2 = (Register-Entry $tH 'Pasukan H2' @((New-Mykad 'Chong Hos' '930303135675'), (New-Mykad 'Dayang Hos' '940404135677'))).data.entry_id
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tH } $club
Test-Check 'host club sees entry list with IDs' ($r.code -eq 200 -and @($r.data).Count -eq 2 -and $r.data[0].players[0].id_no) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $tH } $club3
Test-Check 'other club cannot see entry list' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $e1 } $club
Test-Check 'host cancels an entry' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $e2 } $club3
Test-Check 'other club cannot cancel an entry' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $e2 } $bnd | Out-Null
Test-Check 'host told when officer cancels an entry' ((Get-Notes $club 'Penyertaan dibatalkan oleh BBSA').Count -ge 1) ''
$rows = @(@{ position = 1; entry_label = 'Pasukan H3' }, @{ position = 2; entry_label = 'Pasukan H4' }, @{ position = 3; entry_label = 'Pasukan H5' })
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tH; p_rows = $rows; p_publish = $null } $club
Test-Check 'host saves draft results' ($r.data.ok -eq $true -and $r.data.published -eq $false) ($r.data | ConvertTo-Json -Compress)
Test-Check 'officers notified results ready' ((Get-Notes $bnd 'Keputusan Kelab Satu Hos sedia untuk diterbitkan').Count -ge 1) ''
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tH; p_rows = $rows; p_publish = $true } $club
Test-Check 'host cannot publish results' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$n = @((Invoke-Api GET "/rest/v1/tournament_results?select=id&tournament_id=eq.$tH" $null $club).data).Count
Test-Check 'host reads its draft results' ($n -ge 3) $n
$n = @((Invoke-Api GET "/rest/v1/tournament_results?select=id&tournament_id=eq.$tH" $null $null).data).Count
Test-Check 'public cannot read draft results' ($n -eq 0) $n
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tH; p_rows = $rows; p_publish = $true } $bnd
Test-Check 'officer publishes, host notified' ($r.data.ok -eq $true -and (Get-Notes $club 'Keputusan diterbitkan').Count -ge 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_tournament' @{ p_id = $tC; p_reason = 'Banjir' } $club
Test-Check 'non-officer cannot cancel' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_tournament' @{ p_id = $tC; p_reason = ' ' } $bnd
Test-Check 'cancel needs reason' ($r.data.code -eq 'reason_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_tournament' @{ p_id = $tC; p_reason = 'Banjir di gelanggang' } $bnd
$a = @((Invoke-Api GET "/rest/v1/tournaments?select=status,cancel_reason&id=eq.$tC" $null $null).data)
$tk = @((Invoke-Api POST '/rest/v1/rpc/takwim' @{ p_year = 2027 } $null).data | Where-Object { $_.tournament_id -eq $tC })
Test-Check 'officer cancels tournament' ($r.data.ok -eq $true -and $a.Count -eq 1 -and $a[0].status -eq 'cancelled' -and $a[0].cancel_reason -eq 'Banjir di gelanggang' -and $tk.Count -eq 1 -and $tk[0].note -eq 'Banjir di gelanggang' -and (Get-Notes $club 'Kejohanan dibatalkan').Count -ge 1) "$($r.data | ConvertTo-Json -Compress) $($a | ConvertTo-Json -Compress) $($tk | ConvertTo-Json -Compress -Depth 5)"
$r = Register-Entry $tC 'Pasukan Batal' @((New-Mykad 'X' '930303135675'), (New-Mykad 'Y' '940404135677'))
Test-Check 'cannot register for cancelled tournament' ($r.data.code -eq 'closed') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/cancel_tournament' @{ p_id = $tC; p_reason = 'Lagi' } $bnd
Test-Check 'cancel twice refused' ($r.data.code -eq 'not_cancellable') ($r.data | ConvertTo-Json -Compress)
$t4h = New-ClubT 'Hos Tamat' '2027-12-04' $k4
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $t4h } $club4
Test-Check 'expired host keeps rights' ($t4h -and $r.code -eq 200) $r.code
$t3a = New-ClubT 'Kelab Tiga Hos' '2027-12-18' $k3
Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K903'; p_reason = 'Ujian penamatan' } $ajk | Out-Null
$r = Invoke-Api POST '/rest/v1/rpc/entry_list' @{ p_tournament_id = $t3a } $club3
$n = @((Invoke-Api GET "/rest/v1/tournaments?select=id&id=eq.$t3a" $null $null).data).Count
Test-Check 'terminated host loses entry list, tournament stays public' ($t3a -and $r.code -ge 400 -and $n -eq 1) "$($r.code) $n"
Invoke-Api POST '/rest/v1/rpc/reinstate_club' @{ p_club_no = 'BBSA-K903' } $ajk | Out-Null
$r = Invoke-Api DELETE '/rest/v1/clubs?club_no=eq.BBSA-K903' $null $bnd
$n = @((Invoke-Api GET '/rest/v1/clubs?select=id&club_no=eq.BBSA-K903' $null $bnd).data).Count
Test-Check 'club hosting tournaments cannot be deleted' ($r.code -ge 400 -and $n -eq 1) "$($r.code) $n"
Invoke-Api DELETE "/rest/v1/tournaments?id=eq.$t3a" $null $bnd | Out-Null
Test-Check 'officer deletes club tournament, host notified' ((Get-Notes $club3 'Kejohanan dipadam').Count -ge 1) ''

# --- Club logos and public club names (v0.5) -----------------------------
$k2 = 'd0000000-0000-0000-0000-000000000902'
$lp1 = "club-logos/$k1/logo.png"; $lp3 = "club-logos/$k3/logo.png"
$code = Send-File $bnd 'gallery' $lp1
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K901' @{ logo_path = $lp1 } $bnd
$l = @((Invoke-Api GET '/rest/v1/clubs?select=logo_path&club_no=eq.BBSA-K901' $null $bnd).data)[0].logo_path
Test-Check 'officer sets club logo' ($code -lt 300 -and $r.code -lt 300 -and $l -eq $lp1) "$code $($r.code) $l"
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K902' @{ logo_path = "club-logos/$k1/logo.png" } $bnd
Test-Check 'logo path must be in the club own folder' ($r.code -ge 400) $r.code
$code = Send-File $club3 'gallery' "club-logos/$k1/lain.png"
Test-Check 'club cannot upload another club logo' ($code -ge 400) $code
$code = Send-File $club3 'gallery' "club-logos/$k3/x.html" 'text/html'
Test-Check 'club cannot upload a non-image file' ($code -ge 400) $code
$code = Send-File $club2 'gallery' "club-logos/$k2/logo.png"
Test-Check 'terminated club cannot upload a logo' ($code -ge 400) $code
$r = Invoke-Api POST '/rest/v1/rpc/set_my_club_logo' @{ p_path = "club-logos/$k2/logo.png" } $club2
Test-Check 'terminated club cannot set a logo' ($r.data.code -eq 'club_not_active') ($r.data | ConvertTo-Json -Compress)
$code = Send-File $club3 'gallery' $lp3
$r = Invoke-Api POST '/rest/v1/rpc/set_my_club_logo' @{ p_path = $lp3 } $club3
$l3 = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club3).data.logo_path
Test-Check 'club sets its own logo' ($code -lt 300 -and $r.data.ok -eq $true -and $l3 -eq $lp3) "$code $($r.data | ConvertTo-Json -Compress) $l3"
$bad = @("club-logos/$k1/logo.png", "club-logos/$k3/../x.png", "$pub/club-logos/$k3/logo.png", "club-posters/$k3/a.png", "club-logos/$k3/a.png?x=1")
$codes = @($bad | ForEach-Object { (Invoke-Api POST '/rest/v1/rpc/set_my_club_logo' @{ p_path = $_ } $club3).data.code })
Test-Check 'club cannot use another or disguised logo path' (@($codes | Where-Object { $_ -ne 'bad_image' }).Count -eq 0) ($codes -join ',')
$r = Invoke-Api POST '/rest/v1/rpc/set_my_club_logo' @{ p_path = $null } $club3
$l3 = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club3).data.logo_path
Test-Check 'club removes its logo' ($r.data.ok -eq $true -and $null -eq $l3 -and $r.data.old_path -eq $lp3) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_my_club_logo' @{ p_path = $null } $bnd
Test-Check 'officer is not a club for set_my_club_logo' ($r.data.code -eq 'not_club') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club
Test-Check 'my_club returns logo' ($r.data.logo_path -eq $lp1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/public_clubs' @{} $null
$k = @($r.data | Where-Object { $_.club_no -eq 'BBSA-K901' })
Test-Check 'public_clubs lists active clubs without contacts' ($r.code -eq 200 -and $k.Count -eq 1 -and $k[0].logo_path -eq $lp1 -and $k[0].name -eq 'Kelab Ujian Satu' -and @($r.data | Where-Object { $_.club_no -eq 'BBSA-K902' }).Count -eq 0 -and -not ($k[0].PSObject.Properties.Name -contains 'contact1_phone')) ($r.data | ConvertTo-Json -Compress)

# --- Announcements: officers only, optional expiry (v0.5) -----------------
$d = { param($n) (Get-Date).AddDays($n).ToString('yyyy-MM-dd') }
$r = Invoke-Api POST '/rest/v1/announcements' @{ title = 'Kelab Umum'; body = 'x' } $club
$n = @((Invoke-Api GET '/rest/v1/announcements?select=id&title=eq.Kelab%20Umum' $null $bnd).data).Count
Test-Check 'club cannot publish announcement' ($r.code -ge 400 -and $n -eq 0) "$($r.code) $n"
$r = Invoke-Api POST '/rest/v1/announcements' @{ title = 'Awam Umum'; body = 'x' } $null
Test-Check 'public cannot publish announcement' ($r.code -ge 400) $r.code
Invoke-Api POST '/rest/v1/announcements' @{ title = 'Sudah Tamat'; body = 'x'; published_on = (& $d -10); expires_on = (& $d -1) } $bnd | Out-Null
Invoke-Api POST '/rest/v1/announcements' @{ title = 'Masih Sah'; body = 'x'; expires_on = (& $d 7) } $bnd | Out-Null
$pubT = @((Invoke-Api GET '/rest/v1/announcements?select=title' $null $null).data | ForEach-Object { $_.title })
$offT = @((Invoke-Api GET '/rest/v1/announcements?select=title' $null $bnd).data | ForEach-Object { $_.title })
Test-Check 'expired announcement hidden from public' (($pubT -notcontains 'Sudah Tamat') -and ($pubT -contains 'Masih Sah') -and ($pubT -contains 'Pengumuman Ujian')) ($pubT -join ', ')
Test-Check 'officers still see expired announcement' ($offT -contains 'Sudah Tamat') ($offT -join ', ')
$r = Invoke-Api POST '/rest/v1/announcements' @{ title = 'Tarikh Salah'; body = 'x'; published_on = (& $d 0); expires_on = (& $d -3) } $bnd
Test-Check 'expiry before publish date refused' ($r.code -ge 400) $r.code

# --- v0.4 review minors ---------------------------------------------------
$e0 = (Invoke-Api GET '/rest/v1/clubs?select=expires_on&club_no=eq.BBSA-K901' $null $bnd).data[0].expires_on
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K901' @{ expires_on = '2099-12-31' } $bnd
$e1 = (Invoke-Api GET '/rest/v1/clubs?select=expires_on&club_no=eq.BBSA-K901' $null $bnd).data[0].expires_on
Test-Check 'officer cannot set club expiry directly' ($r.code -ge 400 -and $e1 -eq $e0) "$($r.code) $e0 -> $e1"
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K902' @{ status = 'active' } $bnd
$st = (Invoke-Api GET '/rest/v1/clubs?select=status&club_no=eq.BBSA-K902' $null $bnd).data[0].status
Test-Check 'officer cannot reactivate club directly' ($r.code -ge 400 -and $st -eq 'terminated') "$($r.code) $st"
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K901' @{ contact2_name = 'Hubungan Baru' } $bnd
$n2 = (Invoke-Api GET '/rest/v1/clubs?select=contact2_name&club_no=eq.BBSA-K901' $null $bnd).data[0].contact2_name
Test-Check 'officer still edits club contacts' ($r.code -lt 300 -and $n2 -eq 'Hubungan Baru') "$($r.code) $n2"
$r = Invoke-Api POST '/rest/v1/rpc/update_member' @{ p_member_no = 'BBSA-9101'; p_fields = @{ phone = '0100007001' } } $ajk
Test-Check 'member phone cannot take a club login phone' ($r.data.code -eq 'phone_taken') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH '/rest/v1/clubs?club_no=eq.BBSA-K902' @{ contact1_phone = '0100009001' } $bnd
$p2 = (Invoke-Api GET '/rest/v1/clubs?select=contact1_phone&club_no=eq.BBSA-K902' $null $bnd).data[0].contact1_phone
Test-Check 'club login phone cannot take a member phone' ($r.code -ge 400 -and $p2 -ne '0100009001') "$($r.code) $p2"
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-K9_1'; password = 'ujian1234' }
Test-Check 'club number login ignores wildcards' ($r.code -ne 200) $r.code
$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'bbsa-k901'; password = 'ujian1234' }
Test-Check 'club number login is case-insensitive' ($r.code -eq 200) $r.code
$r = Register-Entry $tB 'Huruf IC' @((New-Mykad 'X' '93O303135675'), (New-Mykad 'Y' '940404135677'))
Test-Check 'MyKad with a letter refused' ($r.data.code -eq 'bad_id' -and $r.data.index -eq 0) ($r.data | ConvertTo-Json -Compress)
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Tutup Awal'; starts_on = '2027-10-01'; ends_on = '2027-10-01'; venue = 'V'; venue_short = 'V'; category = 'beregu'; registration_closes = (Get-Date).AddDays(-1).ToString('o') } $bnd | Out-Null
$tc = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Tutup%20Awal' $null $null).data)[0].id
$r = Register-Entry $tc 'Lewat Daftar' @((New-Mykad 'X' '930303135675'), (New-Mykad 'Y' '940404135677'))
Test-Check 'registration closed after closing time' ($tc -and $r.data.code -eq 'closed') ($r.data | ConvertTo-Json -Compress)

# --- Clubs with payment history cannot be deleted (v0.4 review) ----------
$r = Invoke-Api DELETE '/rest/v1/clubs?club_no=eq.BBSA-K901' $null $bnd
$n = @((Invoke-Api GET '/rest/v1/clubs?select=id&club_no=eq.BBSA-K901' $null $bnd).data).Count
$pn = @((Invoke-Api GET '/rest/v1/payments?select=id&club_id=not.is.null' $null $bnd).data).Count
Test-Check 'club with payments cannot be deleted' ($n -eq 1 -and $pn -ge 1) "club $n payments $pn code $($r.code)"

# --- v0.5.1: broadcast notifications, officer dashboard, login session ---
function Get-Bcast($token, $type, $id) { ,@((Invoke-Api GET "/rest/v1/notifications?select=id,title,member_id,club_id&link_type=eq.$type&link_id=eq.$id" $null $token).data) }
$r = Invoke-Api POST '/rest/v1/announcements' @{ title = 'Notis Siaran'; body = 'Untuk semua' } $bnd
$an = @((Invoke-Api GET '/rest/v1/announcements?select=id&title=eq.Notis%20Siaran' $null $bnd).data)[0].id
$bc = Get-Bcast $club 'announcement' $an
Test-Check 'new announcement notifies clubs' ($an -and $bc.Count -eq 1 -and $bc[0].title -eq 'Pengumuman baharu' -and $null -eq $bc[0].member_id -and $null -eq $bc[0].club_id) ($bc | ConvertTo-Json -Compress)
Test-Check 'new announcement notifies officers' ((Get-Bcast $adm 'announcement' $an).Count -eq 1) ''
Invoke-Api PATCH "/rest/v1/announcements?id=eq.$an" @{ body = 'Dikemas kini' } $bnd | Out-Null
Test-Check 'editing an announcement adds no notice' ((Get-Bcast $club 'announcement' $an).Count -eq 1) ''
Invoke-Api DELETE "/rest/v1/announcements?id=eq.$an" $null $bnd | Out-Null
Test-Check 'deleting announcement removes its notice' ((Get-Bcast $bnd 'announcement' $an).Count -eq 0) ''

Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Siaran Kejohanan'; starts_on = '2027-11-01'; ends_on = '2027-11-01'; venue = 'V'; venue_short = 'V'; category = 'beregu' } $bnd | Out-Null
$ts = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Siaran%20Kejohanan' $null $null).data)[0].id
$bc = Get-Bcast $club3 'tournament' $ts
Test-Check 'new tournament notifies clubs' ($ts -and $bc.Count -eq 1 -and $bc[0].title -eq 'Kejohanan baharu: Siaran Kejohanan') ($bc | ConvertTo-Json -Compress)
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Sejarah Lama'; starts_on = '2020-01-01'; ends_on = '2020-01-01'; venue = 'V'; venue_short = 'V'; category = 'beregu'; status = 'completed' } $bnd | Out-Null
$tl = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Sejarah%20Lama' $null $null).data)[0].id
Test-Check 'completed tournament entry adds no notice' ($tl -and (Get-Bcast $club 'tournament' $tl).Count -eq 0) ''
Invoke-Api DELETE "/rest/v1/tournaments?id=eq.$ts" $null $bnd | Out-Null
Test-Check 'deleting tournament removes its broadcast' ((Get-Bcast $bnd 'tournament' $ts).Count -eq 0) ''
$n = (Invoke-Api GET '/rest/v1/notifications?select=id&member_id=is.null&club_id=is.null' $null $null).data
Test-Check 'public cannot read notices' (@($n).Count -eq 0) (@($n).Count)

$r = Invoke-Api POST '/rest/v1/rpc/officer_dashboard' @{} $bnd
$dsh = $r.data
Test-Check 'officer dashboard stats' ($r.code -eq 200 -and $dsh.total_entries -ge 1 -and $dsh.active_tournaments -ge 1 -and @($dsh.tournaments).Count -ge 1 -and $null -ne $dsh.tournaments[0].entries -and @($dsh.trend).Count -eq 6) ($dsh | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/officer_dashboard' @{} $club
Test-Check 'club cannot read dashboard' ($r.code -ge 400 -or $r.data.ok -eq $false) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/officer_dashboard' @{} $null
Test-Check 'public cannot read dashboard' ($r.code -ge 400 -or $r.data.ok -eq $false) $r.code

$r = Invoke-Api POST '/functions/v1/login' @{ identifier = 'BBSA-K901'; password = 'ujian1234' }
Test-Check 'login returns whole session' ($r.code -eq 200 -and $r.data.session.user.id -and $r.data.session.expires_at -and $r.data.refresh_token) ''

# --- v0.5.1 bug scan fixes (B2, B3, C2, C5, C6) ---------------------------
function Invoke-Sql($sql) { $sql | docker exec -i $db psql -v ON_ERROR_STOP=1 -q -t -A -U postgres -d postgres }
Invoke-Api POST '/rest/v1/announcements' @{ title = 'Notis Lama'; body = 'x' } $bnd | Out-Null
$old = @((Invoke-Api GET '/rest/v1/announcements?select=id&title=eq.Notis%20Lama' $null $bnd).data)[0].id
Invoke-Sql "update public.clubs set created_at = now() where club_no = 'BBSA-K903';" | Out-Null
Invoke-Api POST '/rest/v1/announcements' @{ title = 'Notis Baru'; body = 'x' } $bnd | Out-Null
$new = @((Invoke-Api GET '/rest/v1/announcements?select=id&title=eq.Notis%20Baru' $null $bnd).data)[0].id
Test-Check 'new club does not see notices from before it joined' ((Get-Bcast $club3 'announcement' $old).Count -eq 0 -and (Get-Bcast $club3 'announcement' $new).Count -eq 1) ''
Test-Check 'older club still sees both notices' ((Get-Bcast $club 'announcement' $old).Count -eq 1 -and (Get-Bcast $club 'announcement' $new).Count -eq 1) ''

Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Semakan Keputusan'; starts_on = '2027-12-01'; ends_on = '2027-12-01'; venue = 'V'; venue_short = 'V'; category = 'beregu' } $bnd | Out-Null
$tr = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Semakan%20Keputusan' $null $null).data)[0].id
$rr = @(@{ position = 1; entry_label = 'Pasukan A' })
$r1 = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tr; p_rows = $rr } $bnd
$r2 = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tr; p_rows = $rr; p_expected_rev = $r1.data.rev } $bnd
$r3 = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tr; p_rows = @(@{ position = 1; entry_label = 'Lama' }); p_expected_rev = $r1.data.rev } $bnd
$rv = @((Invoke-Api GET "/rest/v1/tournaments?select=results_rev&id=eq.$tr" $null $bnd).data)[0].results_rev
$lb = @((Invoke-Api GET "/rest/v1/tournament_results?select=entry_label&tournament_id=eq.$tr" $null $bnd).data)[0].entry_label
Test-Check 'results save returns a revision' ($r1.data.ok -eq $true -and $r1.data.rev -eq 1 -and $r2.data.ok -eq $true -and $r2.data.rev -eq 2) "$($r1.data | ConvertTo-Json -Compress) $($r2.data | ConvertTo-Json -Compress)"
Test-Check 'stale results save refused' ($r3.data.code -eq 'stale_results' -and $r3.data.rev -eq 2 -and $rv -eq 2 -and $lb -eq 'Pasukan A') "$($r3.data | ConvertTo-Json -Compress) rev $rv label $lb"
$r = Invoke-Api POST '/rest/v1/rpc/cancel_tournament' @{ p_id = $tr; p_reason = 'Ujian' } $bnd
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $tr; p_rows = $rr; p_publish = $true } $bnd
$st = @((Invoke-Api GET "/rest/v1/tournaments?select=status&id=eq.$tr" $null $bnd).data)[0].status
Test-Check 'cancelled tournament takes no results' ($r.data.code -eq 'cancelled' -and $st -eq 'cancelled') "$($r.data | ConvertTo-Json -Compress) $st"

$lt = @((Invoke-Api GET "/rest/v1/notifications?select=link_type&title=eq.$([uri]::EscapeDataString('Keputusan Kelab Satu Hos sedia untuk diterbitkan'))" $null $bnd).data)
Test-Check 'results-ready notice links to results' ($lt.Count -ge 1 -and @($lt | Where-Object { $_.link_type -ne 'results' }).Count -eq 0) ($lt | ConvertTo-Json -Compress)

$tz = Invoke-Sql "select array_to_string(proconfig, ',') from pg_proc where proname = 'register_entry';"
Test-Check 'registration dates use Malaysia time' ("$tz" -match 'TimeZone=Asia/Kuching') "$tz"

for ($i = 0; $i -lt 5; $i++) { Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-K904'; phone_last4 = '1111' } | Out-Null }
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-K904'; phone_last4 = '7010' }
Test-Check 'reset blocked after 5 wrong tries' ($r.data.code -eq 'too_many') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'bbsa-k904 '; phone_last4 = '7010' }
Test-Check 'reset limit ignores case and spaces' ($r.data.code -eq 'too_many') ($r.data | ConvertTo-Json -Compress)

# --- v0.6: registration fee per tournament, set by the organiser ----------
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Yuran Penganjur'; starts_on = '2027-11-01'; ends_on = '2027-11-01'; venue = 'V'; venue_short = 'V'; category = 'beregu'; entry_fee = 30 } $bnd | Out-Null
$tf = @((Invoke-Api GET '/rest/v1/tournaments?select=id,entry_fee&title=eq.Yuran%20Penganjur' $null $null).data)[0]
Test-Check 'officer sets a fee; public reads it' ($tf.id -and [double]$tf.entry_fee -eq 30) ($tf | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = 45.5 } $bnd
$fe = @((Invoke-Api GET "/rest/v1/tournaments?select=entry_fee&id=eq.$($tf.id)" $null $null).data)[0].entry_fee
Test-Check 'officer changes the fee' ($r.code -lt 300 -and [double]$fe -eq 45.5) "$($r.code) $fe"
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = -1 } $bnd
Test-Check 'negative fee refused' ($r.code -ge 400) $r.code
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = 10001 } $bnd
Test-Check 'fee over RM10,000 refused' ($r.code -ge 400) $r.code
Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = 0 } $club | Out-Null
Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = 0 } $null | Out-Null
$fe = @((Invoke-Api GET "/rest/v1/tournaments?select=entry_fee&id=eq.$($tf.id)" $null $null).data)[0].entry_fee
Test-Check 'club and public cannot change the fee' ([double]$fe -eq 45.5) "$fe"
$r = Invoke-Api PATCH "/rest/v1/tournaments?id=eq.$($tf.id)" @{ entry_fee = $null } $bnd
$fe = @((Invoke-Api GET "/rest/v1/tournaments?select=entry_fee&id=eq.$($tf.id)" $null $null).data)[0].entry_fee
Test-Check 'fee can be cleared (not stated)' ($r.code -lt 300 -and $null -eq $fe) "$($r.code) $fe"

# --- v0.6.1: contribution payments (cash or QR) and the About Us page -----
function Send-Anon($bucket, $path, $type = 'image/jpeg') {
  try {
    $r = Invoke-WebRequest -UseBasicParsing -Method POST -Uri "$api/storage/v1/object/$bucket/$path" `
      -Headers @{ apikey = $key; 'Content-Type' = $type } -Body ([byte[]](255, 216, 255, 224))
    return [int]$r.StatusCode
  } catch { return [int]$_.Exception.Response.StatusCode }
}
function Register-Pay($t, $team, $players, $method) {
  Invoke-Api POST '/rest/v1/rpc/register_entry' @{ p_tournament_id = $t; p_team_name = $team; p_contact_phone = '013-222 3333'; p_players = @($players); p_pay_method = $method } $null
}
Invoke-Api PATCH '/rest/v1/payment_info?id=eq.1' @{ bank_name = 'Bank Ujian'; account_name = 'BBSA Ujian'; account_no = '1234567890' } $bnd | Out-Null
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Sumbangan Ujian'; starts_on = '2027-10-01'; ends_on = '2027-10-01'; venue = 'V'; venue_short = 'V'; category = 'beregu'; entry_fee = 20 } $bnd | Out-Null
$tp = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Sumbangan%20Ujian' $null $null).data)[0].id
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Percuma Ujian'; starts_on = '2027-10-02'; ends_on = '2027-10-02'; venue = 'V'; venue_short = 'V'; category = 'beregu' } $bnd | Out-Null
$tq = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Percuma%20Ujian' $null $null).data)[0].id

$r = Register-Pay $tp 'Bayar Tiada' @((New-Mykad 'P1' '900505135671'), (New-Mykad 'P2' '900606135672')) $null
$n = @((Invoke-Api POST '/rest/v1/rpc/public_entries' @{ p_tournament_id = $tp } $null).data).Count
Test-Check 'contribution needs a payment choice' ($r.data.code -eq 'pay_method_required' -and $n -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Register-Pay $tp 'Bayar Tunai' @((New-Mykad 'P1' '900505135671'), (New-Mykad 'P2' '900606135672')) 'cash'
$cash = $r.data
Test-Check 'team registers paying cash' ($cash.ok -eq $true -and $cash.payment.method -eq 'cash' -and [double]$cash.payment.amount -eq 20 -and $cash.payment.pay_code -match '^[0-9a-f]{32}$' -and $null -eq $cash.payment.bank -and $cash.payment.paid -eq $false) ($cash | ConvertTo-Json -Compress -Depth 5)
$r = Register-Pay $tp 'Bayar QR' @((New-Mykad 'Q1' '900707135673'), (New-Mykad 'Q2' '900808135674')) 'QR'
$qr = $r.data
Test-Check 'team registers paying by QR and sees bank details' ($qr.ok -eq $true -and $qr.payment.method -eq 'qr' -and $qr.payment.bank.account_no -eq '1234567890' -and $qr.payment.reference.Length -eq 8) ($qr | ConvertTo-Json -Compress -Depth 5)
$r = Register-Entry $tp 'Apl Lama' @((New-Mykad 'L1' '900909135675'), (New-Mykad 'L2' '901010135676'))
$old = $r.data
Test-Check 'older app still registers without a payment choice' ($old.ok -eq $true -and -not ($old.PSObject.Properties.Name -contains 'payment')) ($old | ConvertTo-Json -Compress)
$r = Register-Pay $tq 'Percuma A' @((New-Mykad 'F1' '901111135677'), (New-Mykad 'F2' '901212135678')) 'qr'
Test-Check 'free tournament takes no payment' ($r.data.ok -eq $true -and $null -eq $r.data.payment) ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api GET '/rest/v1/entry_payments?select=entry_id' $null $null
Test-Check 'public cannot see who paid' ($r.code -ge 400 -or @($r.data).Count -eq 0) $r.code
$r = Invoke-Api GET '/rest/v1/entry_payments?select=entry_id' $null $club
Test-Check 'clubs cannot see who paid' ($r.code -ge 400 -or @($r.data).Count -eq 0) $r.code
$r = Invoke-Api GET "/rest/v1/entry_payments?select=entry_id,method,paid_at&tournament_id=eq.$tp" $null $bnd
Test-Check 'officers see payments' ($r.code -eq 200 -and @($r.data).Count -eq 2) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/public_entries' @{ p_tournament_id = $tp } $null
Test-Check 'public entries show no payment' ($r.code -eq 200 -and -not ($r.data[0].PSObject.Properties.Name -match 'paid|method|pay')) ($r.data | ConvertTo-Json -Compress)

$r = Invoke-Api POST '/rest/v1/rpc/entry_payment_details' @{ p_entry_id = $qr.entry_id; p_pay_code = 'salah' } $null
$r2 = Invoke-Api POST '/rest/v1/rpc/entry_payment_details' @{ p_entry_id = $qr.entry_id; p_pay_code = $qr.payment.pay_code } $null
Test-Check 'payment details need the team code' ($r.data.code -eq 'not_found' -and $r2.data.ok -eq $true -and $r2.data.payment.method -eq 'qr') "$($r.data | ConvertTo-Json -Compress) $($r2.data.ok)"
$r = Invoke-Api POST '/rest/v1/rpc/set_entry_payment_method' @{ p_entry_id = $cash.entry_id; p_pay_code = $cash.payment.pay_code; p_method = 'qr' } $null
$r2 = Invoke-Api POST '/rest/v1/rpc/set_entry_payment_method' @{ p_entry_id = $cash.entry_id; p_pay_code = $cash.payment.pay_code; p_method = 'cash' } $null
Test-Check 'team switches cash and QR before paying' ($r.data.payment.method -eq 'qr' -and $r2.data.payment.method -eq 'cash') "$($r.data | ConvertTo-Json -Compress -Depth 4)"

$rp = "$($qr.entry_id)/$($qr.payment.pay_code)-resit.jpg"
Test-Check 'team uploads a QR receipt without login' ((Send-Anon 'entry_receipts' $rp) -eq 200) $rp
Test-Check 'receipt upload needs the right code' ((Send-Anon 'entry_receipts' "$($qr.entry_id)/$('0' * 32)-x.jpg") -ge 400) 'wrong code'
Test-Check 'cash payment takes no receipt upload' ((Send-Anon 'entry_receipts' "$($cash.entry_id)/$($cash.payment.pay_code)-x.jpg") -ge 400) 'cash'
$r = Invoke-Api POST '/rest/v1/rpc/attach_entry_receipt' @{ p_entry_id = $qr.entry_id; p_pay_code = $qr.payment.pay_code; p_path = "$($qr.entry_id)/$($qr.payment.pay_code)-tiada.jpg" } $null
Test-Check 'receipt link needs an uploaded file' ($r.data.code -eq 'no_file') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/attach_entry_receipt' @{ p_entry_id = $qr.entry_id; p_pay_code = $qr.payment.pay_code; p_path = $rp } $null
Test-Check 'team links its receipt' ($r.data.ok -eq $true -and $r.data.payment.receipt_sent -eq $true) ($r.data | ConvertTo-Json -Compress -Depth 4)
$nt = @((Invoke-Api GET "/rest/v1/notifications?select=link_type,link_id,body&title=eq.$([uri]::EscapeDataString('Resit sumbangan baharu'))" $null $bnd).data)
Test-Check 'officers told about the receipt' ($nt.Count -ge 1 -and $nt[0].link_type -eq 'entries' -and $nt[0].link_id -eq $tp -and $nt[0].body -like 'Bayar QR*') ($nt | ConvertTo-Json -Compress)
$nc = @((Invoke-Api GET "/rest/v1/notifications?select=id&title=eq.$([uri]::EscapeDataString('Resit sumbangan baharu'))" $null $club).data)
Test-Check 'clubs not told about receipts' ($nc.Count -eq 0) $nc.Count
Test-Check 'officer opens the receipt' ((Get-File $bnd 'entry_receipts' $rp) -eq 200) $rp
Test-Check 'club cannot open the receipt' ((Get-File $club 'entry_receipts' $rp) -ge 400) 'club'

$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $cash.entry_id; p_paid = $true } $club
Test-Check 'club cannot mark paid' ($r.code -ge 400 -or $r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $cash.entry_id; p_paid = $true } $null
Test-Check 'public cannot mark paid' ($r.code -ge 400) $r.code
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $cash.entry_id; p_paid = $true } $bnd
Test-Check 'officer marks a cash team paid' ($r.data.ok -eq $true -and $r.data.paid -eq $true -and $r.data.method -eq 'cash' -and $r.data.paid_at) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_entry_payment_method' @{ p_entry_id = $cash.entry_id; p_pay_code = $cash.payment.pay_code; p_method = 'qr' } $null
Test-Check 'paid team cannot change its method' ($r.data.code -eq 'already_paid') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $qr.entry_id; p_paid = $true } $bnd
Test-Check 'paid QR team uploads no more receipts' ($r.data.paid -eq $true -and (Send-Anon 'entry_receipts' "$($qr.entry_id)/$($qr.payment.pay_code)-lagi.jpg") -ge 400) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $cash.entry_id; p_paid = $false } $bnd
Test-Check 'officer undoes a payment' ($r.data.ok -eq $true -and $r.data.paid -eq $false -and $null -eq $r.data.paid_at) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $old.entry_id; p_paid = $true; p_method = 'cash' } $bnd
$c = @((Invoke-Api GET "/rest/v1/entry_payments?select=method,amount,paid_at&entry_id=eq.$($old.entry_id)" $null $bnd).data)
Test-Check 'officer marks an older-app team paid in cash' ($r.data.ok -eq $true -and $c.Count -eq 1 -and $c[0].method -eq 'cash' -and [double]$c[0].amount -eq 20 -and $c[0].paid_at) ($c | ConvertTo-Json -Compress)

Test-Check 'officer uploads payment QR' ((Send-File $bnd 'payment_qr' 'qr_ujian.png') -eq 200) 'qr'
$sg = Invoke-Api POST '/storage/v1/object/sign/payment_qr/qr_ujian.png' @{ expiresIn = 60 } $null
Test-Check 'team without login can open the DuitNow QR' ($sg.code -eq 200 -and $sg.data.signedURL) $sg.code

$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $cash.entry_id } $bnd
Test-Check 'mark paid needs paid true or false' ($r.code -ge 400 -or $r.data.code -eq 'bad_request') ($r.data | ConvertTo-Json -Compress)
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Resit Lima'; starts_on = '2027-10-03'; ends_on = '2027-10-03'; venue = 'V'; venue_short = 'V'; category = 'beregu'; entry_fee = 10 } $bnd | Out-Null
$t5 = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Resit%20Lima' $null $null).data)[0].id
$q5 = (Register-Pay $t5 'Lima Resit' @((New-Mykad 'R1' '880101135671'), (New-Mykad 'R2' '880202135672')) 'qr').data
$codes = foreach ($i in 1..6) { Send-Anon 'entry_receipts' "$($q5.entry_id)/$($q5.payment.pay_code)-r$i.jpg" }
Test-Check 'at most 5 receipt files per team' (@($codes | Where-Object { $_ -eq 200 }).Count -eq 5 -and $codes[5] -ge 400) ($codes -join ',')
Invoke-Api POST '/rest/v1/rpc/attach_entry_receipt' @{ p_entry_id = $q5.entry_id; p_pay_code = $q5.payment.pay_code; p_path = "$($q5.entry_id)/$($q5.payment.pay_code)-r1.jpg" } $null | Out-Null
Invoke-Api POST '/rest/v1/rpc/attach_entry_receipt' @{ p_entry_id = $q5.entry_id; p_pay_code = $q5.payment.pay_code; p_path = "$($q5.entry_id)/$($q5.payment.pay_code)-r2.jpg" } $null | Out-Null
$n5 = @((Invoke-Api GET "/rest/v1/notifications?select=member_id&body=like.Lima%20Resit*" $null $bnd).data)
$dup = @($n5 | Group-Object member_id | Where-Object { $_.Count -gt 1 }).Count
Test-Check 'one officer notice for receipts sent close together' ($n5.Count -ge 1 -and $dup -eq 0) "$($n5.Count) notices, $dup repeated"

Invoke-Sql "update public.tournaments set starts_on = current_date - 40, ends_on = current_date - 40 where id = '$tp';" | Out-Null
$r = Invoke-Retention 'ujian-cron-secret'
$rq = @((Invoke-Api GET "/rest/v1/entry_payments?select=receipt_path,receipt_at,paid_at&entry_id=eq.$($qr.entry_id)" $null $bnd).data)[0]
Test-Check 'retention deletes receipts 30 days after the tournament' ($r.data.ok -eq $true -and $r.data.receipts_deleted -ge 1 -and $null -eq $rq.receipt_path -and $null -eq $rq.receipt_at -and $rq.paid_at -and (Get-File $bnd 'entry_receipts' $rp) -ge 400) "$($r.data | ConvertTo-Json -Compress) $($rq | ConvertTo-Json -Compress)"
Test-Check 'retention keeps receipts of recent tournaments' ((Get-File $bnd 'entry_receipts' "$($q5.entry_id)/$($q5.payment.pay_code)-r1.jpg") -eq 200) 'recent'
$r = Invoke-Api POST '/rest/v1/rpc/expired_entry_receipts' @{} $bnd
Test-Check 'officers cannot call expired_entry_receipts' ($r.code -ge 400) $r.code

$c6 = (Register-Pay $t5 'Batal Bayar' @((New-Mykad 'C1' '870101135671'), (New-Mykad 'C2' '870202135672')) 'qr').data
Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $c6.entry_id } $bnd | Out-Null
$r = Invoke-Api POST '/rest/v1/rpc/entry_payment_details' @{ p_entry_id = $c6.entry_id; p_pay_code = $c6.payment.pay_code } $null
Test-Check 'cancelled entry shows cancelled and no bank details' ($r.data.ok -eq $true -and $r.data.payment.cancelled -eq $true -and $null -eq $r.data.payment.bank) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/set_entry_payment_method' @{ p_entry_id = $c6.entry_id; p_pay_code = $c6.payment.pay_code; p_method = 'cash' } $null
Test-Check 'cancelled entry cannot change payment' ($r.data.code -eq 'cancelled') ($r.data | ConvertTo-Json -Compress)
$code6 = Send-Anon 'entry_receipts' "$($c6.entry_id)/$($c6.payment.pay_code)-batal.jpg"
Test-Check 'cancelled entry cannot upload a receipt' ($code6 -ge 400) $code6
$r = Invoke-Api POST '/rest/v1/rpc/entry_payment_details' @{ p_entry_id = $qr.entry_id; p_pay_code = $qr.payment.pay_code } $null
Test-Check 'open entry is not cancelled' ($r.data.payment.cancelled -eq $false) ($r.data | ConvertTo-Json -Compress -Depth 5)
$f7 = (Register-Pay $tq 'Percuma B' @((New-Mykad 'F3' '860101135671'), (New-Mykad 'F4' '860202135672')) $null).data
$r = Invoke-Api POST '/rest/v1/rpc/mark_entry_paid' @{ p_entry_id = $f7.entry_id; p_paid = $true } $bnd
Test-Check 'no payment to mark without a contribution' ($r.data.code -eq 'no_contribution') ($r.data | ConvertTo-Json -Compress)
$leak = Invoke-Sql "select count(*) from public.audit_log where table_name = 'entry_payments' and (coalesce(before::text, '') || coalesce(after::text, '')) like '%$($qr.payment.pay_code)%';"
$rows = Invoke-Sql "select count(*) from public.audit_log where table_name = 'entry_payments' and row_id = '$($qr.entry_id)';"
Test-Check 'payment audit keeps the team code out and names the entry' ([int]$leak -eq 0 -and [int]$rows -ge 2) "leak=$leak rows=$rows"

$r = Invoke-Api GET '/rest/v1/about_page?select=id,leader_title_ms,leader_title_en' $null $null
Test-Check 'public reads About Us' ($r.code -eq 200 -and @($r.data).Count -eq 1 -and $r.data[0].leader_title_ms -eq 'Presiden' -and $r.data[0].leader_title_en -eq 'President') ($r.data | ConvertTo-Json -Compress)
Invoke-Api PATCH '/rest/v1/about_page?id=eq.1' @{ leader_name = 'Kelab Cuba' } $club | Out-Null
Invoke-Api PATCH '/rest/v1/about_page?id=eq.1' @{ leader_name = 'Awam Cuba' } $null | Out-Null
$ln = @((Invoke-Api GET '/rest/v1/about_page?select=leader_name' $null $null).data)[0].leader_name
Test-Check 'clubs and public cannot edit About Us' ($ln -eq '') "'$ln'"
$r = Invoke-Api PATCH '/rest/v1/about_page?id=eq.1' @{ leader_name = '  Presiden Ujian '; body_ms = 'Teks BM'; body_en = 'EN text'; photo_path = 'leader_1.jpg' } $bnd
$ab = @((Invoke-Api GET '/rest/v1/about_page?select=leader_name,body_ms,body_en,photo_path,updated_by' $null $null).data)[0]
Test-Check 'officer edits About Us' ($r.code -lt 300 -and $ab.leader_name -eq 'Presiden Ujian' -and $ab.body_ms -eq 'Teks BM' -and $ab.body_en -eq 'EN text' -and $ab.updated_by) ($ab | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH '/rest/v1/about_page?id=eq.1' @{ body_en = ('x' * 6001) } $bnd
Test-Check 'About Us text over 6000 characters refused' ($r.code -ge 400) $r.code
Test-Check 'officer uploads the leader photo' ((Send-File $bnd 'about' 'leader_1.jpg' 'image/jpeg') -eq 200) 'about'
Test-Check 'anyone sees the leader photo' ((Get-Public 'about' 'leader_1.jpg') -eq 200) 'public'
Test-Check 'club cannot upload a leader photo' ((Send-File $club 'about' 'leader_2.jpg' 'image/jpeg') -ge 400) 'club'

# --- v0.7.1: Presiden Kelab Gabungan on About Us ----------------------------
$cp = '/rest/v1/club_presidents'
Invoke-Api POST $cp @{ name = 'Kelab Cuba'; club_name = 'Kelab Cuba' } $club | Out-Null
Invoke-Api POST $cp @{ name = 'Awam Cuba'; club_name = 'Awam Cuba' } $null | Out-Null
$r = Invoke-Api GET "${cp}?select=id" $null $null
Test-Check 'clubs and public cannot add a club president' ($r.code -eq 200 -and @($r.data | Where-Object { $_ }).Count -eq 0) ($r | ConvertTo-Json -Compress)
$r1 = Invoke-Api POST $cp @{ name = 'Presiden  Dua '; club_name = ' Kelab Dua'; sort = 2 } $bnd
$r2 = Invoke-Api POST $cp @{ name = 'Presiden Satu'; club_name = 'Kelab Satu'; sort = 1; photo_path = 'leader_1.jpg' } $bnd
$ps = @((Invoke-Api GET "${cp}?select=id,name,club_name,photo_path,updated_by&order=sort,name" $null $null).data | ForEach-Object { $_ })
Test-Check 'officer adds club presidents, public reads them in order' ($r1.code -eq 201 -and $r2.code -eq 201 -and $ps.Count -eq 2 -and $ps[0].name -eq 'Presiden Satu' -and $ps[1].name -eq 'Presiden Dua' -and $ps[1].club_name -eq 'Kelab Dua' -and $ps[0].updated_by) ($ps | ConvertTo-Json -Compress)
Invoke-Api PATCH "${cp}?id=eq.$($ps[0].id)" @{ name = 'Digodam' } $club | Out-Null
Invoke-Api DELETE "${cp}?id=eq.$($ps[0].id)" $null $club | Out-Null
$n = @((Invoke-Api GET "${cp}?id=eq.$($ps[0].id)&select=name" $null $null).data)[0].name
Test-Check 'clubs cannot edit or delete a club president' ($n -eq 'Presiden Satu') $n
$r = Invoke-Api PATCH "${cp}?id=eq.$($ps[0].id)" @{ name = ' ' } $bnd
Test-Check 'blank club president name refused' ($r.code -ge 400 -and $r.data.message -eq 'bad_name') ($r | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH "${cp}?id=eq.$($ps[0].id)" @{ club_name = ('x' * 121) } $bnd
Test-Check 'club name over 120 characters refused' ($r.code -ge 400 -and $r.data.message -eq 'bad_club_name') ($r | ConvertTo-Json -Compress)
Invoke-Api DELETE "${cp}?id=eq.$($ps[0].id)" $null $bnd | Out-Null
$left = @((Invoke-Api GET "${cp}?select=name" $null $null).data | ForEach-Object { $_ })
Test-Check 'officer deletes a club president' ($left.Count -eq 1 -and $left[0].name -eq 'Presiden Dua') ($left | ConvertTo-Json -Compress)

# --- v0.7: Aduan (complaints) from clubs and the public --------------------
function Send-Aduan($name, $phone, $title, $body, $clubId, $token = $null) {
  Invoke-Api POST '/rest/v1/rpc/submit_complaint' @{ p_sender_name = $name; p_sender_phone = $phone; p_title = $title; p_body = $body; p_club_id = $clubId } $token
}
$k1 = 'd0000000-0000-0000-0000-000000000901'; $k2 = 'd0000000-0000-0000-0000-000000000902'
$a1 = (Send-Aduan 'Khairul Azhar' '013-345 6789' 'Gelanggang rosak' 'Permukaan Lane 4 retak selepas hujan.' $k2).data
Test-Check 'public sends an aduan and gets a ticket' ($a1.ok -eq $true -and $a1.ticket -cmatch '^AD-\d{4}-[2-9A-HJKMNP-Z]{8}$' -and $a1.upload_code -match '^[0-9a-f]{32}$' -and $a1.complaint_id) ($a1 | ConvertTo-Json -Compress)
$loose = ($a1.ticket.ToLower() -replace '-', ' ')
$r = Invoke-Api POST '/rest/v1/rpc/complaint_status' @{ p_ticket = $loose } $null
$props = $r.data.complaint.PSObject.Properties.Name
Test-Check 'ticket lookup ignores case, spaces and dashes' ($r.data.ok -eq $true -and $r.data.complaint.ticket -eq $a1.ticket -and $r.data.complaint.status -eq 'baru' -and $r.data.complaint.title -eq 'Gelanggang rosak') ($r.data | ConvertTo-Json -Compress -Depth 4)
Test-Check 'ticket view hides name, phone, body and files' (-not ($props -match 'sender|phone|body|files|upload|club')) ($props -join ',')
$r = Invoke-Api POST '/rest/v1/rpc/complaint_status' @{ p_ticket = 'AD-2026-ZZZZZZZZ' } $null
Test-Check 'unknown ticket not found' ($r.data.code -eq 'not_found') ($r.data | ConvertTo-Json -Compress)
$bad = @(
  (Send-Aduan 'K' '0133456789' 'Tajuk' 'Penerangan cukup panjang.' $null).data.code,
  (Send-Aduan 'Khairul' '12' 'Tajuk' 'Penerangan cukup panjang.' $null).data.code,
  (Send-Aduan 'Khairul' $null 'Tajuk' 'Penerangan cukup panjang.' $null).data.code,
  (Send-Aduan 'Khairul' '0133456789' 'Ta' 'Penerangan cukup panjang.' $null).data.code,
  (Send-Aduan 'Khairul' '0133456789' 'Tajuk' 'Pendek' $null).data.code,
  (Send-Aduan 'Khairul' '0133456789' 'Tajuk' 'Penerangan cukup panjang.' '00000000-0000-0000-0000-000000000000').data.code)
Test-Check 'bad aduan inputs refused with codes' (($bad -join ',') -eq 'bad_name,bad_phone,bad_phone,bad_title,bad_body,bad_club') ($bad -join ',')
Send-Aduan 'Ali' '0199990001' 'Satu' 'Penerangan cukup panjang.' $null | Out-Null
Send-Aduan 'Ali' '019-999 0001' 'Dua' 'Penerangan cukup panjang.' $null | Out-Null
$r3 = (Send-Aduan 'Ali' '+60199990001' 'Tiga' 'Penerangan cukup panjang.' $null).data
$r4 = (Send-Aduan 'Ali' '0199990001' 'Empat' 'Penerangan cukup panjang.' $null).data
Test-Check 'at most 3 aduan a day per phone' ($r3.ok -eq $true -and $r4.code -eq 'too_many') "$($r3.ok) $($r4.code)"
$c1 = (Send-Aduan 'Ketua Satu' $null 'Isu kelab' 'Penerangan cukup panjang dari kelab.' $k2 $club).data
$row = @((Invoke-Api GET "/rest/v1/complaints?select=club_id,from_club,sender_phone&id=eq.$($c1.complaint_id)" $null $bnd).data)[0]
Test-Check 'club aduan is tied to its own club' ($c1.ok -eq $true -and $row.club_id -eq $k1 -and $row.from_club -eq $true) ($row | ConvertTo-Json -Compress)
$r = Invoke-Api GET '/rest/v1/complaints?select=id' $null $null
$r2 = Invoke-Api GET '/rest/v1/complaints?select=id' $null $club
Test-Check 'public and clubs cannot list aduan' (($r.code -ge 400 -or @($r.data).Count -eq 0) -and ($r2.code -ge 400 -or @($r2.data).Count -eq 0)) "$($r.code) $(@($r2.data).Count)"
$r = Invoke-Api GET '/rest/v1/complaints?select=id,ticket,sender_name,sender_phone,status' $null $bnd
Test-Check 'officers list every aduan' ($r.code -eq 200 -and @($r.data).Count -ge 5) @($r.data).Count
$na = @((Invoke-Api GET "/rest/v1/notifications?select=member_id,link_type,link_id,body&title=eq.$([uri]::EscapeDataString('Aduan baharu'))" $null $bnd).data)
$dup = @($na | Group-Object member_id | Where-Object { $_.Count -gt 1 }).Count
Test-Check 'officers told once about new aduan close together' ($na.Count -ge 1 -and $dup -eq 0 -and @($na | Select-Object -ExpandProperty link_id -Unique).Count -eq 1 -and $na[0].link_type -eq 'complaint' -and $na[0].link_id -eq $a1.complaint_id -and $na[0].body -like "$($a1.ticket)*") ($na | ConvertTo-Json -Compress)
$nc = @((Invoke-Api GET "/rest/v1/notifications?select=id&title=eq.$([uri]::EscapeDataString('Aduan baharu'))" $null $club).data)
Test-Check 'clubs not told about other aduan' ($nc.Count -eq 0) $nc.Count

$fp = "$($a1.complaint_id)/$($a1.upload_code)-bukti.jpg"
Test-Check 'public uploads aduan evidence' ((Send-Anon 'complaint_files' $fp) -eq 200) $fp
Test-Check 'evidence upload needs the right code' ((Send-Anon 'complaint_files' "$($a1.complaint_id)/$('0' * 32)-x.jpg") -ge 400) 'wrong code'
$r = Invoke-Api POST '/rest/v1/rpc/attach_complaint_file' @{ p_complaint_id = $a1.complaint_id; p_upload_code = $a1.upload_code; p_path = "$($a1.complaint_id)/$($a1.upload_code)-tiada.jpg" } $null
Test-Check 'evidence link needs an uploaded file' ($r.data.code -eq 'no_file') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/attach_complaint_file' @{ p_complaint_id = $a1.complaint_id; p_upload_code = $a1.upload_code; p_path = $fp } $null
Test-Check 'public links its evidence' ($r.data.ok -eq $true -and $r.data.files -eq 1) ($r.data | ConvertTo-Json -Compress)
$codes = foreach ($i in 2..4) { Send-Anon 'complaint_files' "$($a1.complaint_id)/$($a1.upload_code)-b$i.jpg" }
Test-Check 'at most 3 evidence files per aduan' ($codes[0] -eq 200 -and $codes[1] -eq 200 -and $codes[2] -ge 400) ($codes -join ',')
Test-Check 'officer opens the evidence' ((Get-File $bnd 'complaint_files' $fp) -eq 200) 'officer'
Test-Check 'club cannot open public evidence' ((Get-File $club 'complaint_files' $fp) -ge 400) 'club'
$cp = "$($c1.complaint_id)/$($c1.upload_code)-kelab.jpg"
Test-Check 'club uploads evidence' ((Send-File $club 'complaint_files' $cp 'image/jpeg') -eq 200) $cp
Invoke-Api POST '/rest/v1/rpc/attach_complaint_file' @{ p_complaint_id = $c1.complaint_id; p_upload_code = $c1.upload_code; p_path = $cp } $club | Out-Null
Test-Check 'club opens its own evidence' ((Get-File $club 'complaint_files' $cp) -eq 200) 'own'
Test-Check 'other club cannot open it' ((Get-File $club2 'complaint_files' $cp) -ge 400) 'club2'

$r = Invoke-Api POST '/rest/v1/rpc/reply_complaint' @{ p_complaint_id = $a1.complaint_id; p_body = 'Kami akan periksa.' } $club
Test-Check 'club cannot reply' ($r.code -ge 400 -or $r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $a1.complaint_id; p_status = 'selesai' } $null
Test-Check 'public cannot set status' ($r.code -ge 400 -or $r.data.code -eq 'not_authorized') $r.code
$r = Invoke-Api POST '/rest/v1/rpc/reply_complaint' @{ p_complaint_id = $a1.complaint_id; p_body = '  ' } $bnd
Test-Check 'empty reply refused' ($r.data.code -eq 'bad_body') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/reply_complaint' @{ p_complaint_id = $a1.complaint_id; p_body = 'Kami akan periksa Lane 4.' } $bnd
$s = Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $a1.complaint_id; p_status = 'siasatan' } $bnd
Test-Check 'officer replies and sets status' ($r.data.ok -eq $true -and $r.data.reply_id -and $s.data.ok -eq $true -and $s.data.status -eq 'siasatan') "$($r.data | ConvertTo-Json -Compress) $($s.data | ConvertTo-Json -Compress)"
$r = Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $a1.complaint_id; p_status = 'hilang' } $bnd
Test-Check 'unknown status refused' ($r.data.code -eq 'bad_status') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/complaint_status' @{ p_ticket = $a1.ticket } $null
Test-Check 'ticket shows status and reply' ($r.data.complaint.status -eq 'siasatan' -and @($r.data.complaint.replies).Count -eq 1 -and $r.data.complaint.replies[0].body -eq 'Kami akan periksa Lane 4.' -and -not ($r.data.complaint.replies[0].PSObject.Properties.Name -match 'author')) ($r.data | ConvertTo-Json -Compress -Depth 4)
Test-Check 'no evidence upload after investigation starts' ((Send-Anon 'complaint_files' "$($a1.complaint_id)/$($a1.upload_code)-lewat.jpg") -ge 400) 'late'

Invoke-Api POST '/rest/v1/rpc/reply_complaint' @{ p_complaint_id = $c1.complaint_id; p_body = 'Diterima.' } $bnd | Out-Null
Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $c1.complaint_id; p_status = 'menunggu' } $bnd | Out-Null
$r = Invoke-Api POST '/rest/v1/rpc/my_club_complaints' @{} $club
$mine = @($r.data.complaints)
Test-Check 'club sees its own aduan with replies' ($r.data.ok -eq $true -and $mine.Count -eq 1 -and $mine[0].ticket -eq $c1.ticket -and $mine[0].status -eq 'menunggu' -and @($mine[0].replies).Count -eq 1 -and @($mine[0].files).Count -eq 1) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/my_club_complaints' @{} $club2
Test-Check 'club named by the public does not see that aduan' ($r.data.ok -eq $true -and @($r.data.complaints).Count -eq 0) ($r.data | ConvertTo-Json -Compress -Depth 5)
$r = Invoke-Api POST '/rest/v1/rpc/my_club_complaints' @{} $null
Test-Check 'my_club_complaints needs a club login' ($r.code -ge 400 -or $r.data.code -eq 'not_club') $r.code
$nk = @((Invoke-Api GET "/rest/v1/notifications?select=link_type,link_id&title=eq.$([uri]::EscapeDataString("Aduan $($c1.ticket) dikemas kini"))" $null $club).data)
Test-Check 'club told about reply and status change' ($nk.Count -eq 2 -and $nk[0].link_type -eq 'complaint' -and $nk[0].link_id -eq $c1.complaint_id) ($nk | ConvertTo-Json -Compress)

Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $a1.complaint_id; p_status = 'selesai' } $bnd | Out-Null
$cl = @((Invoke-Api GET "/rest/v1/complaints?select=closed_at&id=eq.$($a1.complaint_id)" $null $bnd).data)[0].closed_at
Invoke-Api POST '/rest/v1/rpc/set_complaint_status' @{ p_complaint_id = $a1.complaint_id; p_status = 'menunggu' } $bnd | Out-Null
$re = @((Invoke-Api GET "/rest/v1/complaints?select=closed_at&id=eq.$($a1.complaint_id)" $null $bnd).data)[0].closed_at
Test-Check 'Selesai sets closed_at and reopening clears it' ($cl -and $null -eq $re) "$cl / $re"
$d = Invoke-Api POST '/rest/v1/rpc/officer_dashboard' @{} $bnd
Test-Check 'officer dashboard counts open aduan' ($d.data.ok -eq $true -and [int]$d.data.open_complaints -ge 5) ($d.data.open_complaints)
$perms = (Invoke-Api POST '/rest/v1/rpc/my_access' @{} $bnd).data.perms
Test-Check 'officers hold complaints.manage' ($perms -contains 'complaints.manage') ($perms -join ',')

$leak = Invoke-Sql "select count(*) from public.audit_log where table_name like 'complaint%' and (coalesce(before::text, '') || coalesce(after::text, '')) ~ '($($a1.upload_code)|sender_phone|345 6789)';"
$rows = Invoke-Sql "select count(*) from public.audit_log where table_name = 'complaints' and row_id = '$($a1.complaint_id)';"
Test-Check 'aduan audit keeps phone and upload code out' ([int]$leak -eq 0 -and [int]$rows -ge 2) "leak=$leak rows=$rows"
$rb = Invoke-Sql "select count(*) from public.audit_log where table_name = 'complaint_replies' and (coalesce(before::text, '') || coalesce(after::text, '')) like '%periksa Lane 4%';"
$rt = Invoke-Sql "select count(*) from public.audit_log where table_name = 'complaints' and (coalesce(before::text, '') || coalesce(after::text, '')) like '%Gelanggang rosak%';"
Test-Check 'aduan audit keeps reply text and title out' ([int]$rb -eq 0 -and [int]$rt -eq 0) "replies=$rb titles=$rt"
$u0 = @((Invoke-Api GET "/rest/v1/complaints?select=updated_at&id=eq.$($c1.complaint_id)" $null $bnd).data)[0].updated_at
$rid = @((Invoke-Api GET "/rest/v1/complaint_replies?select=id&complaint_id=eq.$($c1.complaint_id)" $null $bnd).data)[0].id
$r = Invoke-Api DELETE "/rest/v1/complaint_replies?id=eq.$rid" $null $bnd
$u1 = @((Invoke-Api GET "/rest/v1/complaints?select=updated_at&id=eq.$($c1.complaint_id)" $null $bnd).data)[0].updated_at
$nr = @((Invoke-Api GET "/rest/v1/complaint_replies?select=id&complaint_id=eq.$($c1.complaint_id)" $null $bnd).data).Count
Test-Check 'officer deletes own reply and the aduan is marked updated' ($r.code -lt 300 -and $nr -eq 0 -and $u1 -ne $u0) "code=$($r.code) n=$nr $u0 / $u1"

$x = (Send-Aduan 'Spam' '0177770001' 'Spam' 'Penerangan cukup panjang.' $null).data
$r = Invoke-Api DELETE "/rest/v1/complaints?id=eq.$($x.complaint_id)" $null $club
$still = @((Invoke-Api GET "/rest/v1/complaints?select=id&id=eq.$($x.complaint_id)" $null $bnd).data).Count
Test-Check 'club cannot delete aduan' ($still -eq 1) $still
Invoke-Api POST '/rest/v1/rpc/reply_complaint' @{ p_complaint_id = $x.complaint_id; p_body = 'Spam.' } $bnd | Out-Null
$xp = "$($x.complaint_id)/$($x.upload_code)-spam.jpg"
Send-Anon 'complaint_files' $xp | Out-Null
$r = Invoke-Api DELETE "/rest/v1/complaints?id=eq.$($x.complaint_id)" $null $bnd
$left = Invoke-Sql "select (select count(*) from public.complaints where id = '$($x.complaint_id)') + (select count(*) from public.complaint_replies where complaint_id = '$($x.complaint_id)') + (select count(*) from public.notifications where link_id = '$($x.complaint_id)');"
Test-Check 'officer deletes spam with its replies and notices' ($r.code -lt 300 -and [int]$left -eq 0) "code=$($r.code) left=$left"

Invoke-Sql "insert into public.complaints (ticket, sender_name, sender_phone, title, body) select 'AD-2000-B' || lpad(g::text, 5, '0'), 'Banjir', '01' || lpad(g::text, 8, '0'), 'Banjir', 'Penerangan cukup panjang.' from generate_series(1, 30) g;" | Out-Null
$r = (Send-Aduan 'Banjir' '0188880001' 'Banjir' 'Penerangan cukup panjang.' $null).data
$k = (Send-Aduan 'Ketua Satu' $null 'Kelab masih boleh' 'Penerangan cukup panjang dari kelab.' $null $club).data
Test-Check 'public aduan stop at 30 a day, clubs still send' ($r.code -eq 'busy' -and $k.ok -eq $true) "$($r.code) $($k.ok)"
Invoke-Sql "delete from public.complaints where ticket like 'AD-2000-B%';" | Out-Null

$o = (Send-Aduan 'Lama' '0166660001' 'Lama' 'Penerangan cukup panjang.' $null).data
$op = "$($o.complaint_id)/$($o.upload_code)-lama.jpg"
Send-Anon 'complaint_files' $op | Out-Null
$n = (Send-Aduan 'Baru' '0166660002' 'Baru' 'Penerangan cukup panjang.' $null).data
Invoke-Sql "update public.complaints set status = 'selesai', closed_at = now() - interval '366 days' where id = '$($o.complaint_id)'; update public.complaints set status = 'selesai', closed_at = now() - interval '300 days' where id = '$($n.complaint_id)';" | Out-Null
$r = Invoke-Retention 'ujian-cron-secret'
$gone = Invoke-Sql "select count(*) from public.complaints where id = '$($o.complaint_id)';"
$kept = Invoke-Sql "select count(*) from public.complaints where id = '$($n.complaint_id)';"
Test-Check 'retention deletes aduan 1 year after Selesai' ($r.data.ok -eq $true -and $r.data.complaints_deleted -ge 1 -and [int]$gone -eq 0 -and (Get-File $bnd 'complaint_files' $op) -ge 400) "$($r.data | ConvertTo-Json -Compress) gone=$gone"
Test-Check 'retention keeps aduan closed under a year' ([int]$kept -eq 1) $kept
Test-Check 'retention keeps a fresh orphan file' ((Get-File $bnd 'complaint_files' $xp) -eq 200) 'fresh orphan'
Invoke-Sql "update storage.objects set created_at = now() - interval '2 days' where bucket_id = 'complaint_files' and name = '$xp';" | Out-Null
$r = Invoke-Retention 'ujian-cron-secret'
Test-Check 'retention sweeps files left by a deleted aduan' ($r.data.ok -eq $true -and $r.data.orphan_files_deleted -ge 1 -and (Get-File $bnd 'complaint_files' $xp) -ge 400) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/expired_complaints' @{} $bnd
Test-Check 'officers cannot call expired_complaints' ($r.code -ge 400) $r.code

# --- v0.7.1: fixes from the December 2026 bug scan ------------------------
# 1. The views run as their owner, so they must be read only.
$ac = '/rest/v1/association_committee'
$b0 = Invoke-Sql "select count(*) from public.members where position is not null;"
$r1 = Invoke-Api PATCH "${ac}?position=eq.bendahari" @{ photo_url = 'diubah.jpg' } $null
$r2 = Invoke-Api DELETE "${ac}?position=eq.bendahari" $null $tok
$r3 = Invoke-Api PATCH '/rest/v1/player_rankings?rank=eq.1' @{ points = 1 } $null
$b1 = Invoke-Sql "select count(*) from public.members where position is not null;"
$bp = Invoke-Sql "select count(*) from public.members where photo_url = 'diubah.jpg';"
Test-Check 'officer and ranking views are read only' ($r1.code -ge 400 -and $r2.code -ge 400 -and $r3.code -ge 400 -and $b0 -eq $b1 -and [int]$bp -eq 0) "$($r1.code) $($r2.code) $($r3.code) $b0/$b1 $bp"
$wv = Invoke-Sql "select count(*) from information_schema.role_table_grants g join information_schema.views v using (table_schema, table_name) where g.table_schema = 'public' and g.grantee in ('anon', 'authenticated') and g.privilege_type in ('INSERT', 'UPDATE', 'DELETE');"
Test-Check 'no public view can be written to' ([int]$wv -eq 0) $wv
Invoke-Sql "create table public.ujian_baharu (id int); create view public.ujian_paparan as select * from public.ujian_baharu;" | Out-Null
$wn = Invoke-Sql "select count(*) from information_schema.role_table_grants where table_name in ('ujian_baharu', 'ujian_paparan') and grantee in ('anon', 'authenticated') and privilege_type in ('INSERT', 'UPDATE', 'DELETE');"
Invoke-Sql "drop view public.ujian_paparan; drop table public.ujian_baharu;" | Out-Null
Test-Check 'new tables and views give no write access by default' ([int]$wn -eq 0) $wn

# 2. An officer hands over their own position.
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9102'; p_position = 'bendahari' } $bnd
Test-Check 'officer hands over own position' ($r.data.ok -eq $true -and $r.data.replaced_member_no -eq 'BBSA-9060') ($r | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9060'; p_position = 'bendahari' } $bnd
$r2 = Invoke-Api PATCH '/rest/v1/members?member_no=eq.BBSA-9060' @{ position = 'bendahari' } $bnd
$bp = Invoke-Sql "select member_no from public.members where position = 'bendahari';"
Test-Check 'former officer cannot take the position back' ($r.data.code -eq 'not_authorized' -and $bp -eq 'BBSA-9102') "$($r.data | ConvertTo-Json -Compress) $bp"
Invoke-Api POST '/rest/v1/rpc/assign_position' @{ p_member_no = 'BBSA-9060'; p_position = 'bendahari' } $adm | Out-Null

# 3. Officers see their own notices and the broadcasts, nobody else's.
$me = Invoke-Sql "select id from public.members where member_no = 'BBSA-9060';"
$ns = @((Invoke-Api GET '/rest/v1/notifications?select=id,member_id,club_id' $null $bnd).data | ForEach-Object { $_ })
$nx = @($ns | Where-Object { $_.club_id -or ($_.member_id -and $_.member_id -ne $me) }).Count
Test-Check 'officer sees only own notices and broadcasts' ($ns.Count -ge 1 -and $nx -eq 0) "$($ns.Count) seen, $nx of others"

# 4. The reset limit counts the account, however the number is typed.
Invoke-Sql "delete from public.reset_attempts;" | Out-Null
$codes = foreach ($i in '0100007010', '010-0007010', '+60100007010', '60 10 000 7010', 'BBSA-K904', '010 000 7010') { (Invoke-Api POST '/functions/v1/reset-password' @{ identifier = $i; phone_last4 = '1111' }).data.code }
Test-Check 'reset limit counts every way to type a phone' (@($codes | Where-Object { $_ -eq 'not_verified' }).Count -eq 5 -and $codes[5] -eq 'too_many') ($codes -join ',')
$codes = foreach ($i in 1..6) { (Invoke-Api POST '/functions/v1/reset-password' @{ identifier = 'BBSA-TIADA'; phone_last4 = '1111' }).data.code }
Test-Check 'unknown accounts get the same limit' ($codes[4] -eq 'not_verified' -and $codes[5] -eq 'too_many') ($codes -join ',')
Invoke-Sql "delete from public.reset_attempts;" | Out-Null

# 5. Deleting a club or a member frees its email.
$kb = @{ action = 'create_club'; name = 'Kelab Sementara'; contact1_name = 'Sem'; contact1_phone = '010-000 7055'; email = 'sementara@bbsa.test'; password = 'ujian1234' }
$c1x = (Invoke-Api POST '/functions/v1/members-admin' $kb $bnd).data
$r = Invoke-Api DELETE "/rest/v1/clubs?club_no=eq.$($c1x.club_no)" $null $bnd
$au = Invoke-Sql "select count(*) from auth.users where email = 'sementara@bbsa.test';"
$c2x = Invoke-Api POST '/functions/v1/members-admin' $kb $bnd
Test-Check 'deleted club leaves no sign-in and can be created again' ($c1x.ok -eq $true -and $r.code -lt 300 -and [int]$au -eq 0 -and $c2x.data.ok -eq $true) "$($r.code) auth=$au $($c2x.data | ConvertTo-Json -Compress)"

# 6. Phones are stored as the login looks them up.
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'create'; full_name = 'Telefon Antarabangsa'; phone = '+60 10-000 6666'; email = 'antarabangsa@bbsa.test'; gender = 'L'; password = 'ujian1234' } $bnd
$l = Invoke-Api POST '/functions/v1/login' @{ identifier = '0100006666'; password = 'ujian1234' }
$l2 = Invoke-Api POST '/functions/v1/login' @{ identifier = '+60100006666'; password = 'ujian1234' }
Test-Check 'officer created with +60 logs in by phone' ($r.data.ok -eq $true -and $l.code -eq 200 -and $l2.code -eq 200) "$($r.data | ConvertTo-Json -Compress) $($l.code) $($l2.code)"
$r = Invoke-Api PATCH "/rest/v1/clubs?club_no=eq.$($c2x.data.club_no)" @{ contact1_phone = '+60 10-000 7056'; contact2_name = 'Dua'; contact2_phone = '010-000 7057' } $bnd
$ph = Invoke-Sql "select contact1_phone || ',' || contact2_phone from public.clubs where club_no = '$($c2x.data.club_no)';"
$l = Invoke-Api POST '/functions/v1/login' @{ identifier = '010-000 7056'; password = 'ujian1234' }
Test-Check 'club logs in by phone after an officer edits it' ($r.code -lt 300 -and $ph -eq '0100007056,0100007057' -and $l.code -eq 200) "$($r.code) $ph $($l.code)"
$r = Invoke-Api PATCH "/rest/v1/clubs?club_no=eq.$($c2x.data.club_no)" @{ contact1_phone = '12-34' } $bnd
Test-Check 'short club phone refused' ($r.code -ge 400 -and $r.data.message -eq 'invalid_phone') ($r | ConvertTo-Json -Compress)
$r = Invoke-Api PATCH "/rest/v1/clubs?club_no=eq.$($c2x.data.club_no)" @{ contact1_phone = '+60 10-000 9001' } $bnd
Test-Check 'club phone typed another way cannot take a member phone' ($r.code -ge 400 -and $r.data.message -eq 'phone_taken') ($r | ConvertTo-Json -Compress)

# 7. Receipts of a deleted tournament are swept by the retention job.
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Resit Yatim'; starts_on = '2027-10-05'; ends_on = '2027-10-05'; venue = 'V'; venue_short = 'V'; category = 'beregu'; entry_fee = 20 } $bnd | Out-Null
$ty = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Resit%20Yatim' $null $null).data)[0].id
$ey = (Register-Pay $ty 'Yatim' @((New-Mykad 'Y1' '880101135671'), (New-Mykad 'Y2' '880202135672')) 'qr').data
$yp = "$($ey.entry_id)/$($ey.payment.pay_code)-y.jpg"
$up = Send-Anon 'entry_receipts' $yp
Invoke-Api DELETE "/rest/v1/tournaments?id=eq.$ty" $null $bnd | Out-Null
$r = Invoke-Retention 'ujian-cron-secret'
$fresh = Invoke-Sql "select count(*) from storage.objects where bucket_id = 'entry_receipts' and name = '$yp';"
Invoke-Sql "update storage.objects set created_at = now() - interval '2 days' where bucket_id = 'entry_receipts';" | Out-Null
$kept0 = Invoke-Sql "select count(*) from storage.objects o where bucket_id = 'entry_receipts' and exists (select 1 from public.tournament_entries e where e.id::text = split_part(o.name, '/', 1));"
$r = Invoke-Retention 'ujian-cron-secret'
$gone = Invoke-Sql "select count(*) from storage.objects where bucket_id = 'entry_receipts' and name = '$yp';"
$kept1 = Invoke-Sql "select count(*) from storage.objects where bucket_id = 'entry_receipts';"
Test-Check 'retention sweeps receipts of a deleted tournament after a day' ($up -eq 200 -and [int]$fresh -eq 1 -and [int]$gone -eq 0 -and $r.data.ok -eq $true) "up=$up fresh=$fresh gone=$gone $($r.data | ConvertTo-Json -Compress)"
Test-Check 'retention keeps receipts of existing teams' ([int]$kept0 -ge 1 -and $kept0 -eq $kept1) "$kept0/$kept1"
$r = Invoke-Api POST '/rest/v1/rpc/orphan_entry_receipts' @{} $bnd
Test-Check 'officers cannot call orphan_entry_receipts' ($r.code -ge 400) $r.code

# 8. Membership dates follow Malaysia time.
$ms = Invoke-Sql "select public.member_status((now() at time zone 'Asia/Kuching')::date) || ',' || public.member_status((now() at time zone 'Asia/Kuching')::date - 1);"
$src = Invoke-Sql "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('member_status', 'renewal_until') and prosrc like '%current_date%';"
Test-Check 'membership status uses the Malaysia date' ($ms -eq 'aktif,tamat' -and [int]$src -eq 0) "$ms $src"

# 9. The admin account is protected from deletion as it is from role changes.
$r = Invoke-Api DELETE '/rest/v1/members?role=eq.admin' $null $bnd
$r2 = Invoke-Api DELETE '/rest/v1/members?role=eq.admin' $null $adm
$na = Invoke-Sql "select count(*) from public.members where role = 'admin';"
Test-Check 'officer cannot delete the admin, nor the admin the last admin' ($r.code -ge 400 -and $r2.code -ge 400 -and $r2.data.message -eq 'last_admin' -and [int]$na -ge 1) "$($r.code) $($r2 | ConvertTo-Json -Compress) admins=$na"

# 10. Second scan: empty results, reordering, repeated cancelling, changes during registration.
Invoke-Api POST '/rest/v1/tournaments' @{ title = 'Imbasan Dua'; starts_on = '2027-10-06'; ends_on = '2027-10-06'; venue = 'V'; venue_short = 'V'; category = 'beregu'; entry_fee = 20; host_club_id = $k1 } $bnd | Out-Null
$t2s = @((Invoke-Api GET '/rest/v1/tournaments?select=id&title=eq.Imbasan%20Dua' $null $null).data)[0].id
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $t2s; p_rows = @(); p_publish = $true } $bnd
$st = Invoke-Sql "select status || ',' || results_published || ',' || results_rev from public.tournaments where id = '$t2s';"
Test-Check 'results without a winner cannot be published' ($r.data.code -eq 'no_results' -and $st -eq 'upcoming,false,0') "$($r.data | ConvertTo-Json -Compress) $st"
$r = Invoke-Api POST '/rest/v1/rpc/save_results' @{ p_tournament_id = $t2s; p_rows = @() } $bnd
Test-Check 'an empty draft can still be saved' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)

$e2 = (Register-Pay $t2s 'Batal Dua Kali' @((New-Mykad 'B1' '880101135671'), (New-Mykad 'B2' '880202135672')) 'cash').data.entry_id
$n0 = [int](Invoke-Sql "select count(*) from public.notifications where link_id = '$t2s' and title = 'Penyertaan dibatalkan oleh BBSA';")
$r1 = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $e2 } $bnd
$r2 = Invoke-Api POST '/rest/v1/rpc/cancel_entry' @{ p_entry_id = $e2 } $bnd
$n1 = [int](Invoke-Sql "select count(*) from public.notifications where link_id = '$t2s' and title = 'Penyertaan dibatalkan oleh BBSA';")
Test-Check 'cancelling a team twice notifies the host once' ($r1.data.ok -eq $true -and $r2.data.ok -eq $true -and $r2.data.status -eq 'cancelled' -and ($n1 - $n0) -eq 1) "$($r2.data | ConvertTo-Json -Compress) $n0/$n1"

# An officer cancels while a registration waits for its turn: it must not slip in.
$hold = Start-Job -ArgumentList $db, $t2s -ScriptBlock { param($db, $t)
  "begin; update public.tournaments set status = 'cancelled', cancel_reason = 'Ujian' where id = '$t'; select pg_sleep(4); commit;" | docker exec -i $db psql -q -U postgres -d postgres }
Start-Sleep -Seconds 2
$r = Register-Pay $t2s 'Terlepas' @((New-Mykad 'T1' '870101135671'), (New-Mykad 'T2' '870202135672')) 'cash'
Wait-Job $hold | Remove-Job -Force
Test-Check 'a team cannot register while the tournament is being cancelled' ($r.data.code -eq 'closed') ($r.data | ConvertTo-Json -Compress)

$cp = '/rest/v1/club_presidents'
foreach ($i in 1..3) { Invoke-Api POST $cp @{ name = "Susun $i"; club_name = "Kelab Susun $i"; sort = 50 } $bnd | Out-Null }
$ids = @((Invoke-Api GET "${cp}?select=id,name&order=sort,name" $null $null).data | ForEach-Object { $_.id })
$rev = @($ids[($ids.Count - 1)..0])
$r = Invoke-Api POST '/rest/v1/rpc/order_club_presidents' @{ p_ids = $rev } $bnd
$now = @((Invoke-Api GET "${cp}?select=id&order=sort,name" $null $null).data | ForEach-Object { $_.id })
Test-Check 'officer reorders the presidents in one step' ($r.data.ok -eq $true -and ($now -join ',') -eq ($rev -join ',')) "$($r | ConvertTo-Json -Compress) $($now -join ',')"
$r1 = Invoke-Api POST '/rest/v1/rpc/order_club_presidents' @{ p_ids = $ids } $club
$r2 = Invoke-Api POST '/rest/v1/rpc/order_club_presidents' @{ p_ids = $ids } $null
$now = @((Invoke-Api GET "${cp}?select=id&order=sort,name" $null $null).data | ForEach-Object { $_.id })
Test-Check 'clubs and the public cannot reorder presidents' ($r1.data.code -eq 'not_authorized' -and $r2.code -ge 400 -and ($now -join ',') -eq ($rev -join ',')) "$($r1.data | ConvertTo-Json -Compress) $($r2.code)"

# 11. Files nothing points to are swept after 7 days; a file in use is never touched (v0.7.2).
$svc = (docker exec ($db -replace '_db_', '_storage_') printenv SERVICE_KEY).Trim()
$gal = "$api/storage/v1/object/public/gallery"
Invoke-Api POST '/rest/v1/gallery_albums' @{ title = 'Album Sapu'; event_date = (Get-Date).ToString('yyyy-MM-dd') } $bnd | Out-Null
$rid = @((Invoke-Api GET '/rest/v1/gallery_albums?select=id&title=eq.Album%20Sapu' $null $null).data)[0].id
$used = @(
  @('receipts', 'sapu/resit.png', "update public.payments set receipt_path = '{0}' where id = (select id from public.payments where receipt_path is null limit 1)"),
  @('payment_qr', 'sapu-qr.png', "update public.payment_info set qr_path = '{0}' where id = 1"),
  @('about', 'sapu-leader.png', "update public.about_page set photo_path = '{0}' where id = 1"),
  @('about', 'sapu-president.png', "insert into public.club_presidents (name, club_name, photo_path) values ('Sapu', 'Kelab Sapu', '{0}')"),
  @('gallery', 'tournaments/sapu.png', "update public.tournaments set image_url = '$gal/{0}' where id = '$t2s'"),
  @('gallery', 'announcements/sapu.png', "update public.announcements set image_url = '$gal/{0}?v=2' where id = '$new'"),
  @('gallery', "club-logos/$k1/sapu.png", "update public.clubs set logo_path = '{0}' where id = '$k1'"),
  @('gallery', 'members/sapu.png', "update public.members set photo_url = '$gal/{0}' where id = (select id from public.members where role = 'admin' limit 1)"),
  @('gallery', 'committee/sapu.png', "insert into public.committee_members (name, role, photo_url) values ('Sapu', 'Sapu', '$gal/{0}')"),
  @('albums', "$rid/sapu.png", "insert into public.gallery_photos (album_id, path, thumb_path, sort) values ('$rid', '{0}', '$rid/sapu_t.png', 90)"),
  @('albums', "$rid/sapu_t.png", ''),
  @('albums', "$rid/sampul.png", "update public.gallery_albums set cover_path = '{0}', cover_thumb_path = '$rid/sampul_t.png' where id = '$rid'"),
  @('albums', "$rid/sampul_t.png", ''))
$unused = @(@('receipts', 'sapu/yatim.png'), @('payment_qr', 'yatim.png'), @('about', 'yatim.png'), @('gallery', 'tournaments/yatim.png'), @('albums', "$rid/yatim.png"))
$up = @()
foreach ($f in $used) {
  $up += Send-File $svc $f[0] $f[1]
  if ($f[2]) { Invoke-Sql (($f[2] -replace '\{0\}', $f[1]) + ';') | Out-Null }
}
foreach ($f in $unused) { $up += Send-File $svc $f[0] $f[1]; $up += Send-File $svc $f[0] ($f[1] -replace 'yatim', 'segar') }
Test-Check 'sweep test files uploaded' (@($up | Where-Object { $_ -ne 200 }).Count -eq 0) ($up -join ',')
Invoke-Sql "update storage.objects set created_at = now() - interval '8 days' where bucket_id in ('receipts', 'payment_qr', 'about', 'gallery', 'albums') and name not like '%segar%';" | Out-Null
$r = Invoke-Retention 'ujian-cron-secret'
$left = @($unused | Where-Object { (Get-File $svc $_[0] $_[1]) -eq 200 } | ForEach-Object { $_[0] })
Test-Check 'retention sweeps unused files in all 5 buckets' ($r.data.ok -eq $true -and $r.data.unused_files_deleted -ge 5 -and $left.Count -eq 0) "left=$($left -join ',') $($r.data | ConvertTo-Json -Compress)"
$lost = @($used | Where-Object { (Get-File $svc $_[0] $_[1]) -ne 200 } | ForEach-Object { $_[1] })
Test-Check 'retention keeps every file in use' ($lost.Count -eq 0) "lost=$($lost -join ',')"
$lost = @($unused | Where-Object { (Get-File $svc $_[0] ($_[1] -replace 'yatim', 'segar')) -ne 200 } | ForEach-Object { $_[0] })
Test-Check 'retention keeps unused files under 7 days old' ($lost.Count -eq 0) "lost=$($lost -join ',')"
$r = Invoke-Retention 'ujian-cron-secret'
Test-Check 'a second run finds nothing left to sweep' ($r.data.ok -eq $true -and $r.data.unused_files_deleted -eq 0) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/unused_files' @{} $bnd
$r2 = Invoke-Api POST '/rest/v1/rpc/unused_files' @{} $null
Test-Check 'officers and the public cannot call unused_files' ($r.code -in 401, 403 -and $r2.code -in 401, 403) "$($r.code) $($r2.code)"
# A new column that points to a file must be added to unused_files, or its files would be deleted.
$cols = Invoke-Sql "select string_agg(c.table_name || '.' || c.column_name, ',' order by 1) from information_schema.columns c join information_schema.tables t using (table_schema, table_name) where c.table_schema = 'public' and t.table_type = 'BASE TABLE' and c.data_type in ('text', 'ARRAY') and c.column_name ~ '(path|url|image|photo|logo|file|poster|avatar)';"
$known = 'about_page.photo_path,announcements.image_url,club_presidents.photo_path,clubs.logo_path,committee_members.photo_url,complaint_files.path,entry_payments.receipt_path,gallery_albums.cover_path,gallery_albums.cover_thumb_path,gallery_photos.path,gallery_photos.thumb_path,members.photo_url,payment_info.qr_path,payments.receipt_path,tournaments.image_url'
$diff = @(Compare-Object ($cols -split ',') ($known -split ',') | ForEach-Object { $_.InputObject })
Test-Check 'every file column is known to the sweep' ($diff.Count -eq 0) ($diff -join ',')

Write-Output "`n$pass passed, $fail failed"
if ($fail) { exit 1 }
