# makes the 3 c5 vms on proxmox, skips any that are already there
import sys
sys.path.insert(0, "tools")
import pve

image = "/var/lib/vz/import/Rocky-9-GenericCloud-Base-9.9-20261112.0.x86_64.qcow2"
key = open("tools/lab_id_ed25519.pub").read().strip()

rocky = [
    (400, "c5-docker", "172.19.10.40", 4096, "30G"),
    (401, "c5-logs", "172.19.10.41", 1024, "12G"),
]


def run(node, cmd):
    rc, out, err = pve.run(node, cmd)
    if rc != 0:
        print(out, err)
        sys.exit("failed: " + cmd)
    return out + err


for vmid, name, ip, mem, disk in rocky:
    if "does not exist" not in run("pve1", f"qm status {vmid} 2>&1 || true"):
        print(name, "already there")
        continue
    print("making", name)
    run("pve1", f"qm create {vmid} --name {name} --memory {mem} --cores 2 --cpu x86-64-v2-AES "
                f"--ostype l26 --scsihw virtio-scsi-single --agent 1 --net0 virtio,bridge=vmbr0 "
                f"--serial0 socket --vga serial0")
    run("pve1", f"qm set {vmid} --scsi0 labstorage:0,import-from={image} --boot order=scsi0")
    run("pve1", f"qm disk resize {vmid} scsi0 {disk}")
    run("pve1", f"echo '{key}' > /tmp/c5.pub")
    run("pve1", f"qm set {vmid} --ide2 labstorage:cloudinit --ciuser stew222 --sshkeys /tmp/c5.pub "
                f"--ipconfig0 ip={ip}/24,gw=172.19.10.1 --nameserver 172.19.10.1")
    run("pve1", f"qm start {vmid}")

# windows gets a fresh install from the eval iso on pve2 so we set our own admin password
# sata disk and e1000 nic so setup doesnt need virtio drivers
if "does not exist" in run("pve2", "qm status 402 2>&1 || true"):
    print("making c5-win")
    run("pve2", "qm create 402 --name c5-win --memory 10240 --cores 4 --cpu x86-64-v2-AES --ostype win11 "
                "--sata0 labstorage:60 --net0 e1000,bridge=vmbr0 "
                "--ide2 local:iso/windows-server-eval.iso,media=cdrom --boot 'order=sata0;ide2'")
    run("pve2", "qm start 402")
else:
    print("c5-win already there")
