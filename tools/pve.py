# runs a command on a proxmox node as root, the passwords are in nodes.json (not in the repo)
import json
import pathlib
import paramiko

nodes = json.loads((pathlib.Path(__file__).parent / "nodes.json").read_text())


def run(name, cmd):
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(nodes[name]["host"], username="root", password=nodes[name]["password"], look_for_keys=False, allow_agent=False)
    _, out, err = c.exec_command(cmd, timeout=600, get_pty=True)
    o = out.read().decode(errors="replace")
    e = err.read().decode(errors="replace")
    rc = out.channel.recv_exit_status()
    c.close()
    return rc, o, e
