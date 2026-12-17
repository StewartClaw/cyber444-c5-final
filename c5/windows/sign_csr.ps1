# signs C:\c5\c5-docker.csr with the c5 root ca
# a standalone ca leaves requests pending, so this approves it with certutil -resubmit
# which is the admin approval step, then pulls the issued cert

$config = 'c5-win\C5 Root CA'

$out = certreq -q -submit -config $config C:\c5\c5-docker.csr
$out
$id = ($out | Select-String 'RequestId: (\d+)').Matches[0].Groups[1].Value
Write-Output "request id is $id"

certutil -resubmit $id
certreq -q -retrieve -config $config $id C:\c5\c5-docker.crt
