import json

admin = "adeci"
curl = f"curl -fsS --unix-socket {socket}"
api = "http://forgejo/api/v1"
signed_in = f"{curl} --user {admin}:$(cat {password_file})"
ci_signed_in = f"{curl} --user $(cat {ci_username_file}):$(cat {ci_password_file})"
repository = f"{api}/repos/{admin}/probe"
git_ssh = "GIT_SSH_COMMAND='ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null'"


def post_json(path, body):
    return json.loads(sequoia.succeed(f"{signed_in} --json '{json.dumps(body)}' {api}{path}"))


def cloned_note():
    sequoia.succeed(f"rm -rf /tmp/clone && {git_ssh} git clone -q {clone_url} /tmp/clone")
    return sequoia.succeed("cat /tmp/clone/note").strip()


def key_count():
    return len(json.loads(sequoia.succeed(f"{signed_in} {api}/user/keys")))


start_all()
sequoia.wait_for_unit("forgejo-account.service")
sequoia.wait_for_open_port(ssh_port)
sequoia.succeed(f"install -D -m 0600 {private_key} /root/.ssh/id_ed25519")

with subtest("the generated password signs the admin in, who creates repositories"):
    # The SSH address Forgejo shows on the repository's page.
    clone_url = post_json("/user/repos", {"name": "probe", "private": True})["ssh_url"]
    post_json("/user/repos", {"name": "open", "private": False})

with subtest("without an account git reads the public repository, not the private one"):
    refs = "info/refs?service=git-upload-pack"
    sequoia.succeed(f"{curl} 'http://forgejo/{admin}/open.git/{refs}'")
    sequoia.succeed(f"{signed_in} 'http://forgejo/{admin}/probe.git/{refs}'")
    sequoia.fail(f"{curl} 'http://forgejo/{admin}/probe.git/{refs}'")
    sequoia.fail(f"{curl} {repository}")

with subtest("nixbot's login reads a private repository only once it is a collaborator"):
    ci = sequoia.succeed(f"cat {ci_username_file}")
    sequoia.succeed(f"{ci_signed_in} {api}/user")
    sequoia.fail(f"{ci_signed_in} 'http://forgejo/{admin}/probe.git/{refs}'")
    sequoia.succeed(f"{signed_in} --request PUT --json '{{\"permission\": \"read\"}}' {repository}/collaborators/{ci}")
    sequoia.succeed(f"{ci_signed_in} 'http://forgejo/{admin}/probe.git/{refs}'")

with subtest("a key inventory/users gives alex pushes and clones at the address Forgejo shows"):
    assert key_count() == declared_keys
    sequoia.succeed(
        "git init -q -b main /tmp/work && echo forged > /tmp/work/note && git -C /tmp/work add note"
        " && git -C /tmp/work -c user.name=test -c user.email=test@example.com commit -q -m note"
    )
    sequoia.succeed(f"{git_ssh} git -C /tmp/work push -q {clone_url} main")
    assert cloned_note() == "forged"

with subtest("a key added in the web UI is gone after a restart, the declared ones are not"):
    sequoia.succeed('ssh-keygen -q -t ed25519 -N "" -f /tmp/undeclared')
    post_json("/user/keys", {"title": "undeclared", "key": sequoia.succeed("cat /tmp/undeclared.pub").strip()})
    assert key_count() == declared_keys + 1
    sequoia.succeed("systemctl restart forgejo.service")
    sequoia.wait_for_unit("forgejo-account.service")
    assert key_count() == declared_keys
    assert cloned_note() == "forged"

with subtest("the unit the timer starts takes a snapshot"):
    unit = sequoia.succeed(f"systemctl show --property=Triggers --value {timer}").strip()
    sequoia.succeed(f"systemctl start {unit}")
    snapshots = json.loads(sequoia.succeed(list_backups))
    assert len(snapshots) == 1, snapshots

with subtest("a forge that starts from nothing has the accounts but not the repository"):
    sequoia.succeed("systemctl stop forgejo.service forgejo-secrets.service")
    sequoia.succeed(f"rm -rf {' '.join(folders)}")
    sequoia.succeed("systemd-tmpfiles --create")
    sequoia.succeed("systemctl start forgejo.service")
    sequoia.wait_for_unit("forgejo-account.service")
    sequoia.succeed(f"{signed_in} {api}/users/{admin}")
    sequoia.succeed(f"{ci_signed_in} {api}/user")
    sequoia.fail(f"{signed_in} {repository}")

with subtest("restoring like `clan backups restore` brings back the repository and the key"):
    # clan backups restore runs these on the machine for each state, with NAME and FOLDERS set.
    env = f"NAME={snapshots[0]['name']} FOLDERS={':'.join(folders)}"
    for command in [pre_restore, restore, post_restore]:
        sequoia.succeed(f"{env} {command}")
    sequoia.wait_for_unit("forgejo-account.service")
    sequoia.succeed(f"{signed_in} {repository}")
    assert cloned_note() == "forged"
