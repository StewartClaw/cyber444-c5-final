## What went well

Doing everything in Ansible from c5-docker paid off the most. Every time something broke I could fix the role and just run the playbook again, and once it was right a rerun of site.yml came back with changed=0. It also meant the Windows box got hardened, made into a CA and set up for logging from the same place as the Linux side, so I never had to click through Windows settings by hand except for the install and the IP.

Scanning again at deploy time instead of only at build time was the decision I'm happiest with. The c5-app image passed Trivy when I built it on Dec 4. When I redeployed on Dec 15 deploy.sh blocked it because three new HIGH sqlite CVEs had come out in between. If the only scan was in build.sh that image would have gone right back out.

Making the nginx key on c5-docker and only sending the CSR to Windows also worked out. The private key never leaves the Docker host and the CA still has to approve every request, so the cert on the front door actually means something.

## What failed or took longer

Windows took way longer than everything else put together. My first c5-win was a clone of a class template and I didnt check first if I knew its admin password, I didnt. I had to delete it and install fresh from the eval ISO. After that WinRM was slow, every Ansible task on Windows took a few minutes, so every mistake cost a lot of time.

A few Windows things didnt work the way the docs made it sound. Setting the lockout duration through secedit right after the threshold failed with The parameter is incorrect, I had to set all three lockout values at once with net accounts. The event log module said it changed the Security log size but the live log stayed at 20 MB until I used wevtutil. And certutil -ca.cert gets split into two arguments by PowerShell unless it's in quotes.

My plan was NXLog to ship the Windows logs, but the download now needs a business account, so I wrote a small PowerShell script that runs every minute as a scheduled task and sends new Security and System events to rsyslog over TCP. It works but it's my own code instead of a tool people already trust.

On the Linux side I planned the runtime test around a failed mount, but the mount audit rule never fired. Docker's default seccomp profile blocks mount before the syscall even runs so there's nothing for audit to see. I switched the test to writing to the read only filesystem, which does log. The CIS audit rules also slowed builds down a lot. A watch with no -p logs reads too, so building an image filled the audit backlog and processes had to wait on it. Changing them to -p wa fixed most of that.

## What I would do differently

I would start Windows first instead of last, since it's the slowest part and has the most surprises. And I'd check that I can log into anything before I clone it.

I'd also make deploy.sh use image digests instead of tags. Right now it checks localhost:5000/c5-web:1.0 and then compose pulls by that same tag, so if someone pushed a new image to the tag in between the check and the pull, the thing that runs isnt the thing that was checked.

## Recommendation for next year

Run your security check at the last step before anything goes live, not only when you build. Something that was fine last week might not be fine today, and you only find that out if the check runs again.
