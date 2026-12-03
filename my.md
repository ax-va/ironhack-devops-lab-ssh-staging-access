### Part 0

```console
$ sudo ./setup.sh
BAD PASSWORD: The password contains the user name in some form
Staging server is up on 127.0.0.1 port 2222. User: deploy   Password: clippy-deploy
Server log: sudo tail -f /var/log/clippy-sshd.log
```

```console
$ sudo ss -ltnp '( sport = :22 or sport = :2222 or sport = :9000 )'
State          Recv-Q         Send-Q                  Local Address:Port                   Peer Address:Port         Process                                     
LISTEN         0              5                           127.0.0.2:9000                        0.0.0.0:*             users:(("python3",pid=13557,fd=3))         
LISTEN         0              128                         127.0.0.1:2222                        0.0.0.0:*             users:(("sshd",pid=13561,fd=7))            
LISTEN         0              4096                          0.0.0.0:22                          0.0.0.0:*             users:(("systemd",pid=1,fd=352))           
LISTEN         0              4096                             [::]:22                             [::]:*             users:(("systemd",pid=1,fd=353))
```

The SSH Client, SSH Server and Dashboard share the same network namespace and Loopback Interface.

In a real-world environment, the SSH Client and the Staging Server run on separate machines, 
each with its own network stack and Loopback Interface.

In this lab, both run on the same virtual machine 
and therefore share the same Loopback Interface.

To simulate a remote Staging Server, we run a separate SSH Server 
bound to the existing Loopback Address 127.0.0.1 on port 2222. 
The internal Dashboard listens on 127.0.0.2:9000.

This setup allows us to practice SSH authentication, server hardening, 
secure file transfer, and SSH tunneling without requiring a second virtual machine.

```
- Client Side:
    - SSH Client:
        - Ephemeral Port: ...
    - (Shared) Loopback: 127.0.0.1

- Server Side:
    - Staging SSH Server (for Staging Environment): 
        - Address: 127.0.0.1
        - Listening Port: 2222
        - User: deploy
        - Password: clippy-deploy
        - Configuration: /etc/clippy-ssh/sshd_config
        - PID: 13561
    - Python HTTP Server (for Dashboard HTTP Service):
        - Address: 127.0.0.2
        - Listening Port: 9000
    - (Shared) Loopback: 127.0.0.1
```

```
- SSH Tunneling:
  - SSH Client --Encrypted SSH Tunnel--> Staging Server [SSH Server --HTTP / TCP--> Dashboard]
```

### Part 1: Recon (the old way)
Terminal A: SSH Server Administrator
```console
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
256 SHA256:FC...yc root@dev-delorian-Ubuntu-24-04-PC-Q35-ICH9-2009 (ED25519)
```

Terminal B: SSH Server Administrator
```console
$ sudo tail -f /var/log/clippy-sshd.log
[sudo: authenticate] Password:       
Server listening on 127.0.0.1 port 2222.
```

Terminal A: SSH Client
```console
$ ssh -p 2222 deploy@127.0.0.1
The authenticity of host '[127.0.0.1]:2222 ([127.0.0.1]:2222)' can't be established.
ED25519 key fingerprint is: SHA256:FC...yc
This key is not known by any other names.
Are you sure you want to continue connecting (yes/no/[fingerprint])? yes
Warning: Permanently added '[127.0.0.1]:2222' (ED25519) to the list of known hosts.
(deploy@127.0.0.1) Password: 
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm


The programs included with the Ubuntu system are free software;
the exact distribution terms for each program are described in the
individual files in /usr/share/doc/*/copyright.

Ubuntu comes with ABSOLUTELY NO WARRANTY, to the extent permitted by
applicable law.

deploy@devlab:~$
```

#### Inspect SSH Directory Permissions

Terminal A: SSH Client
```console
$ ls -ld ~/.ssh
ls -l ~/.ssh/authorized_keys
drwxrwxrwx 2 deploy deploy 4096 Dec  3 14:20 /home/deploy/.ssh
-rw------- 1 deploy deploy 0 Dec  3 14:20 /home/deploy/.ssh/authorized_keys
```

`/home/deploy/.ssh`: 777

```console
$ exit
logout
Connection to 127.0.0.1 closed.
```

#### Inspect Server Configuration

Terminal A: SSH Server Administrator
```console
$ sudo sshd -T -f /etc/clippy-ssh/sshd_config | grep -Ei 'passwordauth|permitroot|allowusers|x11|kbdinteractive'
[sudo: authenticate] Password:       
x11displayoffset 10
permitrootlogin yes
passwordauthentication yes
kbdinteractiveauthentication yes
x11forwarding yes
x11uselocalhost yes
```

#### SSH Security Audit — Findings and Mitigations

| Directive / Setting | Current Value | Security Risk | Recommended Fix |
|---|---|---|---|
| PermitRootLogin | yes | Allows direct root login. A compromised root account gives an attacker full administrative privileges. | Set to `no`. |
| PasswordAuthentication | yes | Allows password-based authentication, which is vulnerable to brute-force attacks and stolen credentials. | Set to `no` and use public key authentication. |
| KbdInteractiveAuthentication | yes | Allows interactive authentication through PAM, which may permit password-based login even when PasswordAuthentication is disabled. | Set to `no` for key-only authentication. |
| X11Forwarding | yes | Enables unnecessary graphical application forwarding, increasing the attack surface. | Set to `no`. |
| AllowUsers | Not configured | No explicit restriction on which user accounts are eligible for SSH access. | Set to `deploy`. |
| .ssh permissions | 777 | Allows other users with directory access to modify or replace SSH-related files. StrictModes rejects public key authentication. | Set permissions to `700`. |

#### Security Principles

- **Least Privilege:** Grant only the permissions required.
- **Attack Surface Reduction:** Disable unnecessary features.
- **Strong Authentication:** Use cryptographic keys instead of passwords.
- **Allowlisting:** Explicitly define which users may connect.
- **Defense in Depth:** Combine multiple layers of security controls.

#### Important Notes

- Disabling PasswordAuthentication alone does not necessarily
  prevent password-based login through Keyboard-Interactive
  Authentication.
- Keyboard-Interactive Authentication is not inherently insecure
  and can be used for MFA.
- Disabling X11Forwarding does not disable TCP Port Forwarding.
- Always configure and verify public key authentication before
  disabling password-based access to avoid locking yourself out.


### Part 2: Public Key Authentication

#### Public Key and Fingerprint

Terminal A: SSH Client
```console
$ ls -l ~/.ssh/id_ed25519{,.pub}
-rw------- 1 dev-delorian dev-delorian 464 Dec  2 11:59 /home/dev-delorian/.ssh/id_ed25519
-rw-r--r-- 1 dev-delorian dev-delorian 101 Dec  2 11:59 /home/dev-delorian/.ssh/id_ed25519.pub
$ ssh-keygen -lf ~/.ssh/id_ed25519.pub
256 SHA256:Zk..EA dev-delorian@devlab (ED25519)
```

#### Install the Public Key

Terminal A: SSH Client
```console
$ ssh-copy-id -i ~/.ssh/id_ed25519.pub -p 2222 deploy@127.0.0.1
/usr/bin/ssh-copy-id: INFO: Source of key(s) to be installed: "/home/dev-delorian/.ssh/id_ed25519.pub"
/usr/bin/ssh-copy-id: INFO: attempting to log in with the new key(s), to filter out any that are already installed
/usr/bin/ssh-copy-id: INFO: 1 key(s) remain to be installed -- if you are prompted now it is to install the new keys
(deploy@127.0.0.1) Password: 

Number of key(s) added: 1

Now try logging into the machine, with: "ssh -i /home/dev-delorian/.ssh/id_ed25519 -p 2222 'deploy@127.0.0.1'"
and check to make sure that only the key(s) you wanted were added.

```

#### Test Public Key Authentication

Predict:

  - Although the public key has been successfully installed in `authorized_keys`, 
  public key authentication will fail because the server's `.ssh` directory has insecure permissions (777).
  - With `StrictModes` enabled, sshd rejects authentication using keys stored in insecure locations.

Terminal A: SSH Client
```console
$ ssh -vv -p 2222 deploy@127.0.0.1
debug1: OpenSSH_10.2p1 Ubuntu-2ubuntu3.8, OpenSSL 3.5.5 27 Jan 2026
debug1: Reading configuration data /etc/ssh/ssh_config
debug1: Reading configuration data /etc/ssh/ssh_config.d/20-systemd-ssh-proxy.conf
debug1: /etc/ssh/ssh_config line 21: Applying options for *
debug2: resolve_canonicalize: hostname 127.0.0.1 is address
debug1: Connecting to 127.0.0.1 [127.0.0.1] port 2222.
debug1: Connection established.
debug1: no pubkey loaded from /home/dev-delorian/.ssh/id_rsa
debug1: identity file /home/dev-delorian/.ssh/id_rsa type -1
debug1: no identity pubkey loaded from /home/dev-delorian/.ssh/id_rsa
debug1: no pubkey loaded from /home/dev-delorian/.ssh/id_ecdsa
debug1: identity file /home/dev-delorian/.ssh/id_ecdsa type -1
debug1: no identity pubkey loaded from /home/dev-delorian/.ssh/id_ecdsa
debug1: no pubkey loaded from /home/dev-delorian/.ssh/id_ecdsa_sk
debug1: identity file /home/dev-delorian/.ssh/id_ecdsa_sk type -1
debug1: no identity pubkey loaded from /home/dev-delorian/.ssh/id_ecdsa_sk
debug1: loaded pubkey from /home/dev-delorian/.ssh/id_ed25519: ED25519 SHA256:Zk8C4GDJZlFN6yrwNGsFwiyFvdr3I4xTMPJIiSuSEEA
debug1: identity file /home/dev-delorian/.ssh/id_ed25519 type 2
debug1: no identity pubkey loaded from /home/dev-delorian/.ssh/id_ed25519
debug1: no pubkey loaded from /home/dev-delorian/.ssh/id_ed25519_sk
debug1: identity file /home/dev-delorian/.ssh/id_ed25519_sk type -1
debug1: no identity pubkey loaded from /home/dev-delorian/.ssh/id_ed25519_sk
debug1: Local version string SSH-2.0-OpenSSH_10.2p1 Ubuntu-2ubuntu3.8
debug1: Remote protocol version 2.0, remote software version OpenSSH_10.2p1 Ubuntu-2ubuntu3.8
debug1: compat_banner: match: OpenSSH_10.2p1 Ubuntu-2ubuntu3.8 pat OpenSSH* compat 0x04000000
debug2: fd 3 setting O_NONBLOCK
debug1: Authenticating to 127.0.0.1:2222 as 'deploy'
debug1: load_hostkeys: fopen /home/dev-delorian/.ssh/known_hosts2: No such file or directory
debug1: load_hostkeys: fopen /etc/ssh/ssh_known_hosts: No such file or directory
debug1: load_hostkeys: fopen /etc/ssh/ssh_known_hosts2: No such file or directory
debug1: SSH2_MSG_KEXINIT sent
debug1: SSH2_MSG_KEXINIT received
debug2: local client KEXINIT proposal
debug2: KEX algorithms: mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,ecdh-sha2-nistp256,ecdh-sha2-nistp384,ecdh-sha2-nistp521,diffie-hellman-group-exchange-sha256,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512,diffie-hellman-group14-sha256,ext-info-c,kex-strict-c-v00@openssh.com
debug2: host key algorithms: ssh-ed25519-cert-v01@openssh.com,ecdsa-sha2-nistp256-cert-v01@openssh.com,ecdsa-sha2-nistp384-cert-v01@openssh.com,ecdsa-sha2-nistp521-cert-v01@openssh.com,sk-ssh-ed25519-cert-v01@openssh.com,sk-ecdsa-sha2-nistp256-cert-v01@openssh.com,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-256-cert-v01@openssh.com,ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,sk-ssh-ed25519@openssh.com,sk-ecdsa-sha2-nistp256@openssh.com,rsa-sha2-512,rsa-sha2-256
debug2: ciphers ctos: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: ciphers stoc: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: MACs ctos: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: MACs stoc: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: compression ctos: none,zlib@openssh.com
debug2: compression stoc: none,zlib@openssh.com
debug2: languages ctos: 
debug2: languages stoc: 
debug2: first_kex_follows 0 
debug2: reserved 0 
debug2: peer server KEXINIT proposal
debug2: KEX algorithms: mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,ecdh-sha2-nistp256,ecdh-sha2-nistp384,ecdh-sha2-nistp521,ext-info-s,kex-strict-s-v00@openssh.com
debug2: host key algorithms: ssh-ed25519
debug2: ciphers ctos: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: ciphers stoc: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: MACs ctos: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: MACs stoc: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: compression ctos: none,zlib@openssh.com
debug2: compression stoc: none,zlib@openssh.com
debug2: languages ctos: 
debug2: languages stoc: 
debug2: first_kex_follows 0 
debug2: reserved 0 
debug1: kex: algorithm: mlkem768x25519-sha256
debug1: kex: host key algorithm: ssh-ed25519
debug1: kex: server->client cipher: chacha20-poly1305@openssh.com MAC: <implicit> compression: none
debug1: kex: client->server cipher: chacha20-poly1305@openssh.com MAC: <implicit> compression: none
debug1: expecting SSH2_MSG_KEX_ECDH_REPLY
debug1: SSH2_MSG_KEX_ECDH_REPLY received
debug1: Server host key: ssh-ed25519 SHA256:FCYaZzEpb1scpJWZlB7DW18/ZFHxHt56RStAZV5z4yc
debug1: load_hostkeys: fopen /home/dev-delorian/.ssh/known_hosts2: No such file or directory
debug1: load_hostkeys: fopen /etc/ssh/ssh_known_hosts: No such file or directory
debug1: load_hostkeys: fopen /etc/ssh/ssh_known_hosts2: No such file or directory
debug1: Host '[127.0.0.1]:2222' is known and matches the ED25519 host key.
debug1: Found key in /home/dev-delorian/.ssh/known_hosts:4
debug1: ssh_packet_send2_wrapped: resetting send seqnr 3
debug2: ssh_set_newkeys: mode 1
debug1: rekey out after 134217728 blocks
debug1: SSH2_MSG_NEWKEYS sent
debug1: Sending SSH2_MSG_EXT_INFO
debug1: expecting SSH2_MSG_NEWKEYS
debug1: ssh_packet_read_poll2: resetting read seqnr 3
debug1: SSH2_MSG_NEWKEYS received
debug2: ssh_set_newkeys: mode 0
debug1: rekey in after 134217728 blocks
debug2: KEX algorithms: mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com,curve25519-sha256,curve25519-sha256@libssh.org,ecdh-sha2-nistp256,ecdh-sha2-nistp384,ecdh-sha2-nistp521,diffie-hellman-group-exchange-sha256,diffie-hellman-group16-sha512,diffie-hellman-group18-sha512,diffie-hellman-group14-sha256,ext-info-c,kex-strict-c-v00@openssh.com
debug2: host key algorithms: ssh-ed25519-cert-v01@openssh.com,ecdsa-sha2-nistp256-cert-v01@openssh.com,ecdsa-sha2-nistp384-cert-v01@openssh.com,ecdsa-sha2-nistp521-cert-v01@openssh.com,sk-ssh-ed25519-cert-v01@openssh.com,sk-ecdsa-sha2-nistp256-cert-v01@openssh.com,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-256-cert-v01@openssh.com,ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,sk-ssh-ed25519@openssh.com,sk-ecdsa-sha2-nistp256@openssh.com,rsa-sha2-512,rsa-sha2-256
debug2: ciphers ctos: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: ciphers stoc: chacha20-poly1305@openssh.com,aes128-gcm@openssh.com,aes256-gcm@openssh.com,aes128-ctr,aes192-ctr,aes256-ctr
debug2: MACs ctos: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: MACs stoc: umac-64-etm@openssh.com,umac-128-etm@openssh.com,hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,hmac-sha1-etm@openssh.com,umac-64@openssh.com,umac-128@openssh.com,hmac-sha2-256,hmac-sha2-512,hmac-sha1
debug2: compression ctos: none,zlib@openssh.com
debug2: compression stoc: none,zlib@openssh.com
debug2: languages ctos: 
debug2: languages stoc: 
debug2: first_kex_follows 0 
debug2: reserved 0 
debug1: SSH2_MSG_EXT_INFO received
debug1: kex_ext_info_client_parse: server-sig-algs=<ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,sk-ssh-ed25519@openssh.com,sk-ecdsa-sha2-nistp256@openssh.com,rsa-sha2-512,rsa-sha2-256>
debug1: kex_ext_info_check_ver: publickey-hostbound@openssh.com=<0>
debug1: kex_ext_info_check_ver: ping@openssh.com=<0>
debug2: service_accept: ssh-userauth
debug1: SSH2_MSG_SERVICE_ACCEPT received
debug1: SSH2_MSG_EXT_INFO received
debug1: kex_ext_info_client_parse: server-sig-algs=<ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,sk-ssh-ed25519@openssh.com,sk-ecdsa-sha2-nistp256@openssh.com,rsa-sha2-512,rsa-sha2-256>
debug1: Authentications that can continue: publickey,password,keyboard-interactive
debug1: Next authentication method: publickey
debug1: get_agent_identities: bound agent to hostkey
debug1: get_agent_identities: agent returned 1 keys
debug1: Will attempt key: /home/dev-delorian/.ssh/id_ed25519 ED25519 SHA256:Zk8C4GDJZlFN6yrwNGsFwiyFvdr3I4xTMPJIiSuSEEA agent
debug1: Will attempt key: /home/dev-delorian/.ssh/id_rsa 
debug1: Will attempt key: /home/dev-delorian/.ssh/id_ecdsa 
debug1: Will attempt key: /home/dev-delorian/.ssh/id_ecdsa_sk 
debug1: Will attempt key: /home/dev-delorian/.ssh/id_ed25519_sk 
debug2: pubkey_prepare: done
debug1: Offering public key: /home/dev-delorian/.ssh/id_ed25519 ED25519 SHA256:Zk8C4GDJZlFN6yrwNGsFwiyFvdr3I4xTMPJIiSuSEEA agent
debug2: we sent a publickey packet, wait for reply
debug1: Authentications that can continue: publickey,password,keyboard-interactive
debug1: Trying private key: /home/dev-delorian/.ssh/id_rsa
debug1: Trying private key: /home/dev-delorian/.ssh/id_ecdsa
debug1: Trying private key: /home/dev-delorian/.ssh/id_ecdsa_sk
debug1: Trying private key: /home/dev-delorian/.ssh/id_ed25519_sk
debug2: we did not send a packet, disable method
debug1: Next authentication method: keyboard-interactive
debug2: userauth_kbdint
debug2: we sent a keyboard-interactive packet, wait for reply
debug2: input_userauth_info_req: entering
debug2: input_userauth_info_req: num_prompts 1
(deploy@127.0.0.1) Password:
```

Terminal B:
```
Connection from 127.0.0.1 port 46090 on 127.0.0.1 port 2222 rdomain ""
Authentication refused: bad ownership or modes for directory /home/deploy/.ssh
Failed publickey for deploy from 127.0.0.1 port 46090 ssh2: ED25519 SHA256:Zk...EA
Postponed keyboard-interactive for deploy from 127.0.0.1 port 46090 ssh2 [preauth]
```

#### Fix Directory Permissions

Terminal A: SSH Client
```console
$ ssh -p 2222 deploy@127.0.0.1
(deploy@127.0.0.1) Password: 
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 16:24:29 2026 from 127.0.0.1
deploy@devlab:~$
```

```console
$ chmod 700 ~/.ssh
$ chmod 600 ~/.ssh/authorized_keys
```

```console
$ ls -ld ~/.ssh ~/.ssh/authorized_keys
drwx------ 2 deploy deploy 4096 Dec  3 14:20 /home/deploy/.ssh
-rw------- 1 deploy deploy  101 Dec  3 16:20 /home/deploy/.ssh/authorized_keys
```

### Part 2: Verify Public Key Authentication

Terminal A: SSH Client
```console
$ ssh -p 2222 deploy@127.0.0.1
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 16:40:18 2026 from 127.0.0.1
deploy@devlab:~$
```

Terminal B
```console
Accepted publickey for deploy from 127.0.0.1 port 58622 ssh2: ED25519 SHA256:Zk...EA
```

Terminal A: SSH Server Administrator
```console
$ nano ~/.ssh/config
```

Add

```
Host clippy-staging
    HostName 127.0.0.1
    Port 2222
    User deploy
    IdentityFile ~/.ssh/id_ed25519
    IdentitiesOnly yes
```

```console
$ chmod 600 ~/.ssh/config
```

Prepare for `verify.sh`

```console
$ cp ~/.ssh/config ssh_config_snippet
```

Check
```console
$ ssh clippy-staging
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 16:47:06 2026 from 127.0.0.1
deploy@devlab:~$ exit
```

### Part 3: SSH Server Hardening

#### Modify Server Configuration

Terminal A: SSH Server Administrator
```console
$ sudo nano /etc/clippy-ssh/sshd_config
```

Change to
```
PasswordAuthentication no
PermitRootLogin no
X11Forwarding no
```

Add
```
AllowUsers deploy
```

#### Keep a Lifeline Session

Keep an existing SSH session open as a lifeline 
and verify that a new connection works before closing it.

Terminal C
```console
$ ssh clippy-staging
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 16:55:31 2026 from 127.0.0.1
deploy@devlab:~$
```

#### Validate Configuration

Always validate the configuration before reloading the SSH server. 

Terminal A
```console
$ sudo sshd -t -f /etc/clippy-ssh/sshd_config
```

Send the SIGHUP signal to reload the changed SSH configuration.

```console
$ sudo kill -HUP $(sudo cat /run/clippy-sshd.pid)
```

#### Verify Access After Reload

Terminal A
```console
$ ssh clippy-staging
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 17:00:41 2026 from 127.0.0.1
deploy@devlab:~$ exit
logout
Connection to 127.0.0.1 closed.
```

#### Test Password Authentication

Terminal A

```console
$ ssh -o PreferredAuthentications=password \
    -o PubkeyAuthentication=no \
    -p 2222 deploy@127.0.0.1
deploy@127.0.0.1: Permission denied (publickey,keyboard-interactive).
```

#### Disable Keyboard-Interactive Authentication

Terminal A: SSH Server Administrator

```console
$ sudo nano /etc/clippy-ssh/sshd_config
```

Add

```
KbdInteractiveAuthentication no
```

Check the configuration

```console
$ sudo sshd -t -f /etc/clippy-ssh/sshd_config
```

Reload the configuration

```console
$ sudo kill -HUP $(sudo cat /run/clippy-sshd.pid)
```

#### Final Authentication Test

```console
$ ssh -o PreferredAuthentications=password \
    -o PubkeyAuthentication=no \
    -p 2222 deploy@127.0.0.1
deploy@127.0.0.1: Permission denied (publickey).
```

```console
$ ssh clippy-staging
Welcome to Ubuntu 26.04.1 LTS (GNU/Linux 7.0.0-44-generic x86_64)

 * Documentation:  https://docs.ubuntu.com
 * Management:     https://landscape.canonical.com
 * Support:        https://ubuntu.com/pro

Expanded Security Maintenance for Applications is not enabled.

2 updates can be applied immediately.
1 of these updates is a standard security update.
To see these additional updates run: apt list --upgradable

2 additional security updates can be applied with ESM Apps.
Learn more about enabling ESM Apps service at https://ubuntu.com/esm

Last login: Thu Dec  3 17:14:04 2026 from 127.0.0.1
deploy@devlab:~$ exit
logout
Connection to 127.0.0.1 closed.
```

### Part 4: Secure File Transfer - Ship the Release

#### Secure Copy (SCP) via Establish SSH Connection

Terminal A: SSH Client
```conosole
$ scp release/clippy-1.4.0.tar.gz clippy-staging:uploads/
```

#### Verify File Integrity

Compare SHA-256 Checksum on Client and Server Sides

```console
$ sha256sum release/clippy-1.4.0.tar.gz
2f65a2ca8d9e1fdd51ddb0c3e5a973ef796109ecd5bdcb19523ccae47c0bc2ef  release/clippy-1.4.0.tar.gz
```

```console
$ ssh clippy-staging 'sha256sum uploads/clippy-1.4.0.tar.gz'
2f65a2ca8d9e1fdd51ddb0c3e5a973ef796109ecd5bdcb19523ccae47c0bc2ef  uploads/clippy-1.4.0.tar.gz
```

#### Synchronize with Rsync (Remote Synchronization)

Different changing times leads to synchronization

```console
$ rsync -avz --progress release/clippy-1.4.0.tar.gz clippy-staging:uploads/
sending incremental file list
clippy-1.4.0.tar.gz
        300,000B 100%    299MB/s    0:00:00 (xfr#1, to-chk=0/1)

sent 121 bytes  received 2,609 bytes  1,820.00 bytes/sec
total size is 300,000  speedup is 109.89
$ rsync -avz --progress release/clippy-1.4.0.tar.gz clippy-staging:uploads/
sending incremental file list

sent 78 bytes  received 12 bytes  180.00 bytes/sec
total size is 300,000  speedup is 3,333.33
```

Rsync efficiently synchronizes files between local and remote systems over SSH. 
It can transfer only changed file blocks and skip unchanged files.

The first run sent 121 bytes and received 2,609 bytes.
The second run sent only 78 bytes and received 12 bytes,
without transferring the file again.

For large files, such as a 2 GB release archive, this
can significantly reduce network traffic and transfer time.

### Part 5: SSH Tunneling (Local Port Forwarding)

#### Create an SSH Tunnel

Terminal A: SSH Client
```console
$ ssh -f -N -L 8000:127.0.0.2:9000 clippy-staging
```

```
- Listening Port on Client Side: 8000
- Destination as seen from the SSH server: 127.0.0.2:9000
```

#### Access the Dashboard

```console
$ curl http://localhost:8000
Clippy internal dashboard. Secret token: dash-c8...23
```

#### Save the Evidence

```console
$ curl -s http://localhost:8000 > tunnel.txt
```

#### Inspect the Listening Port

```console
$ curl -s http://localhost:8000 > tunnel.txt
$ ss -ltnp | grep 8000
LISTEN 0      128        127.0.0.1:8000       0.0.0.0:*    users:(("ssh",pid=22474,fd=5)) 
LISTEN 0      128            [::1]:8000          [::]:*    users:(("ssh",pid=22474,fd=4))
```

```console
$ cat tunnel.txt
Clippy internal dashboard. Secret token: dash-c8...23
```

The curl command sends an HTTP request to the local forwarded port 
and saves the dashboard response in `tunnel.txt`.

The `ss` command confirms that the SSH client process (PID 22474) owns two listening sockets:

- IPv4: 127.0.0.1:8000 (FD 5)
- IPv6: [::1]:8000 (FD 4)

Both sockets belong to the same SSH process 
and provide local access to the same SSH tunnel.

The SSH client acts as a local TCP listener 
while forwarding traffic through the encrypted SSH connection.

#### Close Tunnel

```console
$ kill 22474
```

#### No Listening Sockets

```console
$ ss -ltnp | grep 8000
$ curl http://localhost:8000
curl: (7) Failed to connect to localhost port 8000 after 0 ms: Could not connect to server
```
### Final Verification

```console
$ sudo ./verify.sh
[sudo: authenticate] Password:       
== Key-based login ==
PASS  you have a key pair (ed25519 or rsa) in ~/.ssh
PASS  your private key is mode 600
PASS  ~/.ssh/config has the alias clippy-staging
PASS  you logged in to clippy-staging with your key, not a password
PASS  the server's .ssh directory is 700 and authorized_keys 600
== Hardening ==
PASS  password login is disabled in the config
PASS  keyboard-interactive login is disabled too (PAM can bring passwords back)
PASS  root login is disabled in the config
PASS  only deploy may log in (AllowUsers)
PASS  X11 forwarding is off
PASS  the RUNNING daemon refuses passwords (you reloaded it)
PASS  the config is valid (sshd -t)
== Transfer and tunnel (the tunnel is optional, Part 5: INFO only) ==
PASS  clippy-1.4.0.tar.gz arrived in ~deploy/uploads intact
INFO  yes: tunnel.txt contains the dashboard secret
== Hygiene ==
PASS  ssh_config_snippet has Host, HostName, Port 2222, User and IdentityFile
PASS  no private key was committed to this repository

ALL CHECKS PASSED (15/15)
```

```console
$ sudo ./verify.sh | tee verify.txt
== Key-based login ==
PASS  you have a key pair (ed25519 or rsa) in ~/.ssh
PASS  your private key is mode 600
PASS  ~/.ssh/config has the alias clippy-staging
PASS  you logged in to clippy-staging with your key, not a password
PASS  the server's .ssh directory is 700 and authorized_keys 600
== Hardening ==
PASS  password login is disabled in the config
PASS  keyboard-interactive login is disabled too (PAM can bring passwords back)
PASS  root login is disabled in the config
PASS  only deploy may log in (AllowUsers)
PASS  X11 forwarding is off
PASS  the RUNNING daemon refuses passwords (you reloaded it)
PASS  the config is valid (sshd -t)
== Transfer and tunnel (the tunnel is optional, Part 5: INFO only) ==
PASS  clippy-1.4.0.tar.gz arrived in ~deploy/uploads intact
INFO  yes: tunnel.txt contains the dashboard secret
== Hygiene ==
PASS  ssh_config_snippet has Host, HostName, Port 2222, User and IdentityFile
PASS  no private key was committed to this repository

ALL CHECKS PASSED (15/15)
```

### Teardown

```console
$ sudo ./teardown.sh
Lab environment removed. (Your own keys in ~/.ssh were not touched.)
$ nano ~/.ssh/config
$ ssh-keygen -R "[127.0.0.1]:2222"
# Host [127.0.0.1]:2222 found: line 4
/home/dev-delorian/.ssh/known_hosts updated.
Original contents retained as /home/dev-delorian/.ssh/known_hosts.old
$ sudo ./verify-teardown.sh
PASS  user deploy is gone
PASS  the lab SSH daemon is not running (port 2222 free)
PASS  the private dashboard is stopped
PASS  /etc/clippy-ssh is gone
PASS  /var/lib/clippy-ssh is gone
PASS  your ~/.ssh/config no longer has the clippy-staging block
PASS  your known_hosts no longer lists [127.0.0.1]:2222
PASS  no tunnel to the lab dashboard is left open (port 8000)

TEARDOWN VERIFIED (8/8)
```