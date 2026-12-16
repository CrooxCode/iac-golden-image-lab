# CIS AlmaLinux OS 10 Benchmark v1.0.0 - study cards

## Card 1: /tmp noexec
Rule:        1.1.2.1.4 Ensure noexec option set on /tmp partition
Profile:     Level 1 - Server , Level 1 - Workstation   Status: Automated
Why:         /tmp is writable by everyone, so attackers drop malware there and run it. noexec blocks running from /tmp even if they get written there
Risk/Impact: none listed. Real world: installers/scripts that run from /tmp can break.
Default:     /tmp is a systemd tmpfs with nosuid,nodev but NOT noexec
Check:       findmnt -kn /tmp | grep -v noexec    (prints a line = FAIL, nothing = PASS)
Fix:         add noexec to /tmp's mount options (fstab or a tmp.mount override), then: mount -o remount /tmp
My VM now:   FAIL - vm-a 2026-12-16: /tmp tmpfs rw,nosuid,nodev,seclabel,... (no noexec)
Fixed by:    Ansible Lockdown (Part 6)   Verified by: Goss (Part 7)

## Card 2: SSH root login 
Rule:        5.1.20 Ensure sshd PermitRootLogin is disabled 
Profile:     Level 1 - Server, Level 1 - Workstation   Status: Automated 
Why:         Forces admins to log in as a named user, then sudo. Attackers must guess a usernam too, and the logs show WHO became root (accountability)
Risk/Impact: none listed. Real world: you ned a non-root sudo user BEFORE applying, or you loseadmin access. 
Default:     PermitRootLogin prohibit-password (shown as "without-password"): root can log in with an SSH key, but not with a password
Check:       sudo sshd -T | grep -i permitrootlogin   (expect "no" = PASS)
Fix:         Edit the /etc/ssh/sshd_config file to set the PermitRootLogin parameter to no above any Include and Match entries
My VM now:   FAIL - vm-a 2026-12-16: permitrootlogin without-password 
Fixed by:    Ansible Lockdown (Part 6)   Verified by: Goss (Part 7)
