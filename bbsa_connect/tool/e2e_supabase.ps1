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
Test-Check 'anonymous cannot download album photo' ((Get-File $null 'albums' "$aid/ajk.png") -ge 400) 'anon download'
$r = Invoke-Api GET '/rest/v1/gallery_albums?select=id' $null $null
Test-Check 'anonymous cannot list albums' ($r.code -ge 400 -or @($r.data).Count -eq 0) ($r.data | ConvertTo-Json -Compress)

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

# --- Membership applications ----------------------------------------------
function Submit-App($ic, $phone, $email, $name = 'Pemohon Ujian', $gender = 'L') {
  Invoke-Api POST '/rest/v1/rpc/submit_application' @{
    p_full_name = $name; p_ic_no = $ic; p_phone = $phone; p_email = $email; p_gender = $gender } $null
}
$r = Invoke-Api POST '/rest/v1/applications' @{ full_name = 'X'; ic_no = '900101135678'; phone = '0111111111'; email = 'x@bbsa.test'; gender = 'L' } $null
Test-Check 'direct insert into applications refused' ($r.code -ge 400) $r.code
$r = Submit-App '9001011356' '0111111111' 'a@bbsa.test'
Test-Check 'short IC rejected' ($r.data.code -eq 'invalid_ic' -and $r.data.field -eq 'ic_no') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '900101135678' '12345' 'a@bbsa.test'
Test-Check 'bad phone rejected' ($r.data.code -eq 'invalid_phone') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '900101135678' '0111111111' 'not-an-email'
Test-Check 'bad email rejected' ($r.data.code -eq 'invalid_email') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '900101135678' '0111111111' 'a@bbsa.test' 'Pemohon' 'X'
Test-Check 'bad gender rejected' ($r.data.code -eq 'invalid_gender') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '900101135678' '0100009001' 'a@bbsa.test'
Test-Check 'existing member phone -> already_member' ($r.data.code -eq 'already_member' -and $r.data.field -eq 'phone') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '900101-13-5678' '+60 11-2233 4455' 'Pemohon.Baru@BBSA.test' '  Pemohon   Baru  '
Test-Check 'valid application accepted' ($r.data.ok -eq $true -and $r.data.reference -and $r.data.status -eq 'pending') ($r.data | ConvertTo-Json -Compress)
$ref = $r.data.reference
$r = Submit-App '900101135678' '0199999999' 'lain@bbsa.test'
Test-Check 'same IC while pending -> already_pending' ($r.data.code -eq 'already_pending') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/application_status' @{ app_id = $ref } $null
Test-Check 'status pending, no member no yet' ($r.data[0].status -eq 'pending' -and -not $r.data[0].member_no) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/applications?select=full_name,ic_no,phone,email&id=eq.$ref" $null $ajk
Test-Check 'stored normalised (name, IC, phone, email)' ($r.data[0].full_name -eq 'Pemohon Baru' -and $r.data[0].ic_no -eq '900101135678' -and $r.data[0].phone -eq '01122334455' -and $r.data[0].email -eq 'pemohon.baru@bbsa.test') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/applications?select=id" $null $tok
Test-Check 'ordinary member cannot list applications' ($r.code -ge 400 -or @($r.data | Where-Object { $_.id }).Count -eq 0) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'approve_application'; application_id = $ref } $tok
Test-Check 'ordinary member cannot approve' ($r.code -eq 403) $r.code
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'approve_application'; application_id = $ref; expires_on = '2027-12-31'; category = 'Ahli Biasa' } $ajk
Test-Check 'committee approves application' ($r.code -eq 200 -and $r.data.member_no -like 'BBSA-*' -and $r.data.email_sent -eq $true) ($r.data | ConvertTo-Json -Compress)
$newNo = $r.data.member_no
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'approve_application'; application_id = $ref } $ajk
Test-Check 'second approval refused (409 not_pending)' ($r.code -eq 409) $r.code   # PS 5.1 cannot read error bodies
$r = Invoke-Api POST '/rest/v1/rpc/application_status' @{ app_id = $ref } $null
Test-Check 'status approved with member no' ($r.data[0].status -eq 'approved' -and $r.data[0].member_no -eq $newNo) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api GET "/rest/v1/members?select=phone,email,expires_on,role,user_id&member_no=eq.$newNo" $null $adm
Test-Check 'member row created from application' ($r.data[0].phone -eq '01122334455' -and $r.data[0].expires_on -eq '2027-12-31' -and $r.data[0].role -eq 'member' -and $r.data[0].user_id) ($r.data | ConvertTo-Json -Compress)
$mail = Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:54324/api/v1/search?query=to%3Apemohon.baru%40bbsa.test'
Test-Check 'set-password email delivered' (($mail.Content | ConvertFrom-Json).messages_count -ge 1) $mail.Content.Substring(0, [Math]::Min(80, $mail.Content.Length))
$r = Submit-App '900101135678' '0188888888' 'lagi@bbsa.test'
Test-Check 'approved IC cannot apply again' ($r.data.code -eq 'already_member' -and $r.data.field -eq 'ic_no') ($r.data | ConvertTo-Json -Compress)

$r = Submit-App '850505105050' '0177777777' 'tolak@bbsa.test' 'Pemohon Tolak' 'W'
$ref2 = $r.data.reference
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'reject_application'; application_id = $ref2; note = 'Sila lengkapkan maklumat.' } $ajk
Test-Check 'committee rejects with note' ($r.code -eq 200 -and $r.data.status -eq 'rejected') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/application_status' @{ app_id = $ref2 } $null
Test-Check 'status rejected shows note' ($r.data[0].status -eq 'rejected' -and $r.data[0].review_note -eq 'Sila lengkapkan maklumat.') ($r.data | ConvertTo-Json -Compress)
$r = Submit-App '850505105050' '0177777777' 'tolak@bbsa.test' 'Pemohon Tolak' 'W'
Test-Check 'rejected applicant may apply again' ($r.data.ok -eq $true) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'reject_application'; application_id = '00000000-0000-4000-8000-000000000000' } $ajk
Test-Check 'unknown application (404 not_found)' ($r.code -eq 404) $r.code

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

$r = Invoke-Api POST '/functions/v1/members-admin' @{ action = 'reject_application'; application_id = '00000000-0000-4000-8000-000000000000' } $ajk2
Test-Check 'non-officer cannot review applications (403)' ($r.code -eq 403) $r.code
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
Test-Check 'anonymous cannot download payment QR' ((Get-File $null 'payment_qr' 'duitnow.png') -ge 400) 'anon'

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
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = ' ' } $ajk
Test-Check 'terminate needs reason' ($r.data.code -eq 'reason_required') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = 'Yuran tidak dibayar' } $ajk2
Test-Check 'non-officer cannot terminate' ($r.data.code -eq 'not_authorized') ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/terminate_club' @{ p_club_no = 'BBSA-K901'; p_reason = 'Yuran tidak dibayar' } $ajk
$st = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club).data.state
Test-Check 'setiausaha terminates club' ($r.data.ok -eq $true -and $st -eq 'ditamatkan') "$st $($r.data | ConvertTo-Json -Compress)"
$r = Invoke-Api GET '/rest/v1/notifications?select=title' $null $club
Test-Check 'club notified of termination' (@($r.data | Where-Object { $_.title -eq 'Keahlian kelab ditamatkan' }).Count -eq 1) ($r.data | ConvertTo-Json -Compress)
$r = Invoke-Api POST '/rest/v1/rpc/reinstate_club' @{ p_club_no = 'BBSA-K901' } $ajk
$st = (Invoke-Api POST '/rest/v1/rpc/my_club' @{} $club).data.state
Test-Check 'setiausaha reinstates club' ($r.data.ok -eq $true -and $st -eq 'aktif') "$st $($r.data | ConvertTo-Json -Compress)"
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

Write-Output "`n$pass passed, $fail failed"
if ($fail) { exit 1 }
