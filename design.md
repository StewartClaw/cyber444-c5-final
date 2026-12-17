## How it fits together

Everything runs on three VMs on the class Proxmox cluster in 172.19.10.0/24. My proposal had c5-logs as an LXC but I made it a VM so both Rocky hosts build the same way. c5-docker at 172.19.10.40 runs Docker CE on Rocky 9.9 with the registry and the app. c5-logs at 172.19.10.41 is the rsyslog server. c5-win at 172.19.10.42 is Windows Server 2022 and it's the root CA and ships its own event logs to c5-logs. Ansible runs from c5-docker and sets up all three, the Windows box over WinRM.

The app is three containers. web is nginx and it's the only one with a port open to the network, 172.19.10.40:443, and it sends requests to app. app is a small Flask app running in gunicorn that queries the database. db is Postgres 16. web and app share frontnet. app and db share backnet, and backnet is internal so db cant reach anything outside of it and nothing outside can reach db.

Every container runs as a non root user, with a read only root filesystem, all capabilities dropped, no-new-privileges, and memory, CPU and PID limits. The secrets are the database password and the nginx cert and key. They live in ~/c5-secrets on c5-docker, outside the repo and outside the images, and compose mounts them in at /run/secrets.

The registry is registry:2 bound to 127.0.0.1:5000 on c5-docker. Docker and cosign allow plain http to localhost, so there's no insecure registries setting.

## Where the scan and signature get enforced

There are two points. build.sh builds each image, runs Trivy with HIGH and CRITICAL, --ignore-unfixed and --exit-code 1, and stops before the push if anything shows up. If the image is clean it pushes it and signs the pushed digest with cosign. The private key is in ~/c5-secrets and it has a password.

deploy.sh is the gate, and its the only way the app gets started. For every image in the compose file it runs Trivy again against the registry copy and then cosign verify with cosign.pub. If either one fails it prints BLOCKED, logs it to syslog with the tag c5-deploy and exits before docker compose up ever runs. So an image that was clean at build time but has a new CVE since then still gets stopped, and that actually happened, c5-app passed on Dec 4 and got blocked on Dec 15 for three new sqlite CVEs.

Plain Docker never checks signatures on its own, so if someone runs docker compose up by hand the check is skipped. Only root can run docker on this host, so that would take root, and I'm treating root as already game over.

cosign signs with --tlog-upload=false and verifies with --insecure-ignore-tlog. The lab network is private and I didnt want image names going to the public Rekor log. The trade off is there's no public record of when something was signed.

## Threat model

What I'm protecting is the app and its database, the signing key, and the host that runs them. The people I'm worried about are someone on the lab network, someone who gets code execution in the web or app container through a bug, and a bad or outdated image getting into the registry.

A vulnerable image getting deployed. Trivy runs at build and again at deploy, and the deploy one is what blocks. It can only catch known CVEs with a fix, so a zero day or an unfixed CVE gets through.

An image that wasnt built by me getting deployed. Anything without a valid signature from my key is refused by deploy.sh. If the cosign key and its password were both stolen this falls apart, which is why the key has a password and the folder is only readable by my user.

Someone breaking out of a container. Read only root, dropped capabilities and no-new-privileges make it hard to do anything once inside. userns-remap maps root in a container to a high unprivileged uid on the host, so even the registry, which runs as root, isn't real root on the host. Seccomp is the Docker default and it blocks mount, which I saw when I tested it.

Someone moving from web to the database. db is only on backnet and backnet is internal. web isnt on backnet at all so it has to go through app.

Someone listening on the network. Clients get TLS from nginx with a cert from C5 Root CA on c5-win. The logs going to c5-logs are plain TCP syslog though, I left TLS off there because its all inside the lab subnet. That's a real gap if the lab network isnt trusted.

Someone covering their tracks on c5-docker. Container logs, dockerd, the audit events and the deploy script all go to c5-logs as they happen, so deleting the local logs doesnt remove the copy.

A weak Windows CA. If c5-win gets taken over someone could issue certs that c5-docker trusts. That's why it got the 15 CIS controls. The CA also doesn't auto issue, every request sits pending until an admin approves it with certutil -resubmit.

## CIS Docker Benchmark v1.6.0 matrix

I used docker-bench-security 1.6.0, which is based on CIS Docker Benchmark v1.6.0. The before scan was on a stock Docker install and scored 2. The after scan with the whole stack running scored 55 across 117 checks. Both are in evidence/.

| Section | What it checks | Status | How |
|---|---|---|---|
| 1.1.1 | separate partition for containers | Exception | see below |
| 1.1.3 to 1.1.18 | audit rules for Docker files | Pass | docker.rules, the INFO ones are files Rocky doesnt have |
| 2.2 | no traffic between containers on the default bridge | Pass | icc false in daemon.json |
| 2.5 | no insecure registries | Pass | registry only on 127.0.0.1 |
| 2.9 | user namespaces | Pass | userns-remap default |
| 2.12 | authorization plugin | Exception | see below |
| 2.13 | remote logging | Pass | journald log driver, rsyslog forwards to c5-logs |
| 2.14 | no new privileges | Pass | daemon.json and compose |
| 2.15 | live restore | Pass | daemon.json |
| 2.16 | userland proxy off | Pass | daemon.json |
| 4.1 | containers have a non root user | Exception for the registry | web 101, app 1000, db postgres |
| 4.4 | images scanned and rebuilt | Manual, done | Trivy in build.sh and deploy.sh, apk upgrade in every Dockerfile |
| 4.5 | Docker Content Trust | Exception | see below |
| 4.6 | HEALTHCHECK in images | Exception for registry and c5-vuln | web, app and db have one |
| 4.10 | no secrets in Dockerfiles | Manual, done | compose secrets from ~/c5-secrets |
| 4.12 | signed artifacts validated | Manual, done | cosign verify in deploy.sh |
| 5.2 | AppArmor profile | Exception | see below |
| 5.3 | SELinux options | Pass | |
| 5.4 | capabilities restricted | Pass | cap_drop ALL |
| 5.8, 5.9 | privileged and needed ports | Exception | see below |
| 5.11, 5.12, 5.29 | memory, CPU and PID limits | Pass | compose |
| 5.13 | read only root filesystem | Pass | read_only true plus tmpfs where needed |
| 5.14 | bind to a specific interface | Pass | 172.19.10.40:443 |
| 5.15 | restart on-failure 5 | Pass | compose |
| 5.22, 5.26 | seccomp on, no new privileges | Pass | default seccomp, no-new-privileges |
| 5.27 | health checked at runtime | Pass | registry healthcheck added in compose |
| 5.31, 5.32 | no host user namespace, no Docker socket in containers | Pass | |

### Exceptions

1.1.1, separate partition. The VMs come from one cloud image disk, so /var/lib/docker is on the root disk. On a real server I would add a second disk for it so a container filling up the disk cant fill up the host.

2.12, authorization plugin. Only root can run docker here, through sudo, and the docker group is empty. An authz plugin would make sense if more people had access but for one admin I think it would just be another thing to break.

4.5, Docker Content Trust. DCT is based on Notary which is pretty much dead. cosign does the same job and deploy.sh checks it, which also covers 4.12.

5.2, AppArmor. Rocky uses SELinux, AppArmor isnt on the host at all. 5.3 for SELinux passes.

5.8 and 5.9, ports. 443 is the HTTPS front door so it has to be open. nginx itself listens on 8443 inside the container as a non root user, only the host side is 443.

4.1 and 4.6, the registry and c5-vuln. registry:2 runs as root and doesnt have a healthcheck in the image. userns-remap means its root is not root on the host, it only listens on localhost, and I added a healthcheck in compose so 5.27 passes. c5-vuln is the old nginx:1.16 image I keep only for testing the scan gate, it never gets past deploy.sh.

## Windows controls

c5-win is hardened to these 15 controls from the CIS Microsoft Windows Server 2022 Benchmark v5.1.1, Level 1 Member Server. The first ten are the ones in my proposal. Five of those were already right on a fresh install so I added five more that weren't, so the before and after would show a real change. roles/win_hardening sets all 15 and windows/check_controls.ps1 checks them.

- 1.1.1 password history 24
- 1.1.4 minimum password length 14
- 1.1.5 password complexity on
- 1.2.1 lockout duration 15 minutes, and the 1.2.4 reset counter gets set to 15 with it
- 1.2.2 lockout after 5 bad tries
- 2.3.1.1 guest account disabled
- 2.3.7.2 don't show the last signed in user
- 2.3.9.2 SMB server always signs
- 2.3.11.7 NTLMv2 only, refuse LM and NTLM
- 9.1.1, 9.2.1 and 9.3.1 firewall on for domain, private and public
- 17.1.1 audit credential validation, success and failure
- 17.3.2 audit process creation, success
- 17.5.4 audit logon, success and failure
- 18.4.3 SMBv1 server off
- 18.10.26.2.2 Security log 192 MB or bigger

The Security log size is set with wevtutil on the live log, not through the group policy key, so a CIS scanner that reads the policy key would still flag it even though the log really is 192 MB.

Before hardening 5 of the proposal's 10 passed and 0 of the extra 5 passed. After, 15 of 15 pass.
