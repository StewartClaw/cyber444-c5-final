# checks the 15 cis windows server 2022 controls on c5-win and prints pass or fail for each
# run it before and after hardening, output goes in the evidence folder

secedit /export /cfg $env:TEMP\sec.cfg /quiet | Out-Null
$sec = Get-Content $env:TEMP\sec.cfg

function SecValue($name) {
    $line = $sec | Where-Object { $_ -like "$name = *" }
    if ($line) { return ($line -split ' = ')[1].Trim() }
    return 'not set'
}

function AuditValue($sub) {
    $csv = auditpol /get /subcategory:$sub /r | ConvertFrom-Csv
    return $csv.'Inclusion Setting'
}

$results = @()

function Check($name, $expected, $actual, $ok) {
    if ($ok) { $status = 'PASS' } else { $status = 'FAIL' }
    $script:results += [pscustomobject]@{ Control = $name; Expected = $expected; Actual = $actual; Result = $status }
}

$v = SecValue 'MinimumPasswordLength'
Check 'Minimum password length' '14 or more' $v ([int]$v -ge 14)

$v = SecValue 'PasswordComplexity'
Check 'Password complexity' '1 (enabled)' $v ($v -eq '1')

$v = SecValue 'EnableGuestAccount'
Check 'Guest account' '0 (disabled)' $v ($v -eq '0')

$v = (Get-SmbServerConfiguration).EnableSMB1Protocol
Check 'SMBv1 server' 'False' $v ($v -eq $false)

$off = (Get-NetFirewallProfile | Where-Object { -not $_.Enabled }).Name -join ','
if (-not $off) { $off = 'all on' }
Check 'Firewall, all profiles' 'all on' $off ($off -eq 'all on')

$v = AuditValue 'Logon'
Check 'Audit Logon' 'Success and Failure' $v ($v -eq 'Success and Failure')

$v = SecValue 'PasswordHistorySize'
Check 'Password history' '24 or more' $v ([int]$v -ge 24)

$v = SecValue 'LockoutBadCount'
Check 'Account lockout threshold' '5 or fewer, not 0' $v (([int]$v -ge 1) -and ([int]$v -le 5))

# only shows up in the export once a threshold is set
$v = SecValue 'LockoutDuration'
Check 'Account lockout duration' '15 or more' $v (($v -ne 'not set') -and ([int]$v -ge 15))

$v = (Get-SmbServerConfiguration).RequireSecuritySignature
Check 'SMB server signing required' 'True' $v ($v -eq $true)

$v = (Get-ItemProperty HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System).DontDisplayLastUserName
Check 'Hide last signed in user' '1' $v ($v -eq 1)

$v = (Get-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\Lsa -ErrorAction SilentlyContinue).LmCompatibilityLevel
if ($null -eq $v) { $v = 'not set' }
Check 'LAN Manager auth level' '5 (NTLMv2 only)' $v ($v -eq 5)

$v = AuditValue 'Process Creation'
Check 'Audit Process Creation' 'Success' $v ($v -like 'Success*')

$v = AuditValue 'Credential Validation'
Check 'Audit Credential Validation' 'Success and Failure' $v ($v -eq 'Success and Failure')

$v = [int]((Get-WinEvent -ListLog Security).MaximumSizeInBytes / 1KB)
Check 'Security log max size (KB)' '196608 or more' $v ($v -ge 196608)

Write-Output "$env:COMPUTERNAME  $(Get-Date)"
$results | Format-Table -AutoSize
Write-Output "$(($results | Where-Object Result -eq 'PASS').Count) of $($results.Count) pass"
