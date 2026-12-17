# sends new Security and System events to rsyslog on c5-logs (tcp 514)
# runs every minute from a scheduled task, remembers the last record id it sent for each log

$server = '172.19.10.41'
$port = 514

$client = New-Object System.Net.Sockets.TcpClient($server, $port)
$writer = New-Object System.IO.StreamWriter($client.GetStream())

foreach ($log in 'Security', 'System') {
    $statefile = "C:\c5\last-$log.txt"

    # first run, start from now instead of sending the whole log
    if (-not (Test-Path $statefile)) {
        $newest = Get-WinEvent -LogName $log -MaxEvents 1
        Set-Content $statefile $newest.RecordId
        continue
    }

    $last = [long](Get-Content $statefile)
    $events = Get-WinEvent -LogName $log -FilterXPath "*[System[EventRecordID>$last]]" -ErrorAction SilentlyContinue |
        Sort-Object RecordId

    foreach ($e in $events) {
        $time = $e.TimeCreated.ToUniversalTime().ToString('MMM dd HH:mm:ss')
        $msg = ($e.Message -replace '\s+', ' ')
        if ($msg.Length -gt 1500) { $msg = $msg.Substring(0, 1500) }
        $tag = 'win-' + $log.ToLower()
        # <14> is user.info in syslog
        $writer.Write("<14>$time c5-win ${tag}: EventID=$($e.Id) Source=$($e.ProviderName) $msg`n")
        $last = $e.RecordId
    }

    Set-Content $statefile $last
}

$writer.Flush()
$client.Close()
