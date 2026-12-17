## C5 secure container platform

This is my CYBER 444 final project, option C5. It's a Docker host on Rocky 9 that only runs images that passed a Trivy scan and have a good cosign signature. The app is three containers, nginx, a small Flask app and Postgres. A Windows Server 2022 box is the CA that signs the nginx cert and it ships its event logs to the same log server as the Docker host.

## What's in here

- [design.md](design.md) has the threat model and the CIS Docker Benchmark v1.6.0 compliance matrix with the exceptions
- [architecture.svg](architecture.svg) is the architecture diagram
- [evidence/](evidence/) has the before and after scans for the Docker host, the app image and the Windows server, plus the deploy gate blocking a bad image and an unsigned one
- [lessons-learned.md](lessons-learned.md)
- [c5/](c5/) is the automation, the Ansible playbooks and roles, the compose files, the Dockerfiles and the build and deploy scripts
- [00_create_hosts.py](00_create_hosts.py) and [tools/](tools/) make the VMs on Proxmox

## Hosts

- c5-docker, 172.19.10.40, Rocky 9.9 with Docker CE, the registry, the app and the Ansible controller
- c5-logs, 172.19.10.41, Rocky 9.9, rsyslog server for everything
- c5-win, 172.19.10.42, Windows Server 2022, root CA and event log shipping

## What you need first

- A Proxmox cluster with a storage called labstorage, and you need to be able to reach 172.19.10.0/24. I use the class WireGuard tunnel.
- The Rocky 9.9 GenericCloud qcow2 in /var/lib/vz/import on pve1 and the Windows Server 2022 eval ISO as local:iso/windows-server-eval.iso on pve2.
- Python with paramiko on your computer, tools/nodes.json filled in from tools/nodes.example.json, and your SSH public key at tools/lab_id_ed25519.pub.
- An SSH config entry for c5-docker and c5-logs with user stew222 and that key.

## Rebuilding it

All the commands are run from the repo folder on your own computer unless it says otherwise.

### 1. Make the VMs

```
python 00_create_hosts.py
```

This makes c5-docker and c5-logs from the cloud image with cloud-init and starts the Windows install. The Rocky VMs come up on their own. For Windows, open the console in Proxmox, install Standard Evaluation with Desktop Experience, log in as Administrator and run this in PowerShell.

```
New-NetIPAddress -InterfaceAlias Ethernet -IPAddress 172.19.10.42 -PrefixLength 24 -DefaultGateway 172.19.10.1
Set-DnsClientServerAddress -InterfaceAlias Ethernet -ServerAddresses 172.19.10.1
Rename-Computer c5-win -Restart
```

WinRM is already on in Server 2022 and it allows the local subnet, so Ansible on c5-docker can reach it without anything else.

### 2. Set up the Ansible controller on c5-docker

```
ssh c5-docker 'sudo dnf install -y ansible-core git python3-pip'
ssh -t c5-docker ssh-keygen -t ed25519
ssh c5-docker 'cat ~/.ssh/id_ed25519.pub' | ssh c5-logs 'cat >> ~/.ssh/authorized_keys'
scp -r c5 c5-docker:~/
ssh c5-docker 'pip3 install --user pywinrm && cd c5 && ansible-galaxy collection install -r requirements.yml'
```

The Windows Administrator password goes in a file only your user can read, it isn't in the repo. Type the password, press Enter then Ctrl+D.

```
ssh -t c5-docker 'umask 077; cat > ~/.c5-winpass'
```

### 3. Linux side

```
ssh -t c5-docker 'cd c5 && ansible-playbook site.yml'
```

This sets up rsyslog on c5-logs, then on c5-docker it installs and hardens Docker, installs Trivy and cosign, starts the registry on 127.0.0.1:5000, makes the secrets in ~/c5-secrets and forwards the logs and audit events to c5-logs.

### 4. Signing key, build and deploy

Pick a password for the key when it asks.

```
ssh -t c5-docker 'cosign generate-key-pair --output-key-prefix c5-secrets/cosign'
ssh c5-docker 'cp c5-secrets/cosign.pub c5/app/'
ssh -t c5-docker 'sudo c5/app/build.sh'
ssh -t c5-docker 'sudo c5/app/deploy.sh'
```

build.sh builds the three images, scans them with Trivy, pushes them and signs the ones that pass. deploy.sh scans and verifies the signature of every image in the compose file again and only runs docker compose up if all of them pass.

### 5. Windows side and the real cert

```
ssh -t c5-docker 'cd c5 && ansible-playbook win_check.yml -e stage=before'
ssh -t c5-docker 'cd c5 && ansible-playbook win.yml'
ssh -t c5-docker 'cd c5 && ansible-playbook cert.yml'
```

win.yml hardens the 15 CIS controls, sets up the root CA and the scheduled task that ships the Security and System logs to c5-logs. cert.yml makes a key and CSR on c5-docker, gets it signed by the CA on c5-win and swaps it into nginx. After that this should work with no -k.

```
ssh c5-docker 'curl -s https://172.19.10.40/'
```

### 6. Scans

```
ssh c5-docker 'git clone https://github.com/docker/docker-bench-security.git'
ssh -t c5-docker 'cd docker-bench-security && sudo sh docker-bench-security.sh -l /home/stew222/bench-after.log'
ssh -t c5-docker 'cd c5 && ansible-playbook win_check.yml -e stage=after'
```

win_check.yml saves its output in c5/evidence on c5-docker.

### 7. Checking the deploy gate

c5-vuln is the old nginx:1.16 image and c5-unsigned is the web image pushed without signing it. deploy.sh should block both.

```
ssh -t c5-docker 'sudo docker pull nginx:1.16 && sudo docker tag nginx:1.16 localhost:5000/c5-vuln:1.0 && sudo docker push localhost:5000/c5-vuln:1.0'
ssh -t c5-docker 'sudo WEB_IMAGE=localhost:5000/c5-vuln:1.0 c5/app/deploy.sh'
ssh -t c5-docker 'sudo docker build --label unsigned=yes -t localhost:5000/c5-unsigned:1.0 c5/app/web && sudo docker push localhost:5000/c5-unsigned:1.0'
ssh -t c5-docker 'sudo WEB_IMAGE=localhost:5000/c5-unsigned:1.0 c5/app/deploy.sh'
```
