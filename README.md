# Shared files between Windows and CachyOS

Two systems, one folder, no copying back and forth.

**What this does:** Windows cannot read the CachyOS partition (btrfs/ext4 has no Windows driver), and
CachyOS reading Windows' NTFS only solves one direction. So this creates one extra partition in a
format both systems read and write natively — exFAT — and points both at it, automatically, every boot.

- 30 GB taken from Windows `C:` (change it with `-SizeGB`)
- Appears as drive **S:** on Windows, `~/Shared` in Linux
- Your Windows files are also readable from Linux at `/mnt/windows`
- One-time setup, about 3 minutes per system

**Download:** grab `dual-boot-share-1.0.0.zip` from
[Releases](https://github.com/nk12Kumar/dual-boot-share-public/releases/latest), or clone this repo.

---

## Do this once

### Step 1 — Windows (2 minutes)

1. Unzip the download.
2. Double-click **`1-Setup-Windows.cmd`**.
3. Click **Yes** on the administrator prompt (the file asks for it itself).
4. Read the plan it prints, type `yes`, wait ~1 minute.
5. Restart Windows.

It turns off Fast Startup **and** hibernation — both are unsafe on a dual-boot machine (add
`-KeepHibernate` if you really want hibernation). Then it creates drive **S:**, a desktop shortcut and
a Quick access pin, and copies the Linux half onto the drive.

If the window flashes and closes without a prompt, right-click `1-Setup-Windows.cmd` → **Run as
administrator**.

### Step 2 — CachyOS (1 minute)

Boot Linux, open Konsole, paste three lines:

```bash
sudo mkdir -p /mnt/shared
sudo mount /dev/disk/by-label/Shared /mnt/shared
cp /mnt/shared/setup/2-setup-cachyos.sh /tmp/ && sudo bash /tmp/2-setup-cachyos.sh
```

The script finds the partition by label, adds one line to `/etc/fstab` (backing the old file up),
mounts it, and creates `~/Shared`.

### Step 3 — check it

Save a file in `S:\Documents` on Windows → reboot into CachyOS → open `~/Shared/Documents`.
Save something there → reboot into Windows → look in `S:\Documents`.

---

## Everyday use

| | Where it lives |
|---|---|
| Windows | `S:\` — Documents, Media, Projects |
| CachyOS | `~/Shared/` — the same folders |
| Windows files from Linux | `/mnt/windows` (read-only) |

**One rule:** always **Shut down** Windows before starting CachyOS — never Hibernate or Sleep. (The
setup already turns Fast Startup off, which is what makes shutting down safe.)

---

## Honest limits

- **Files already inside the Linux partition** can't be opened from Windows. Windows has no btrfs/ext4
  driver; the free tools are read-only and unreliable, and the working one (Paragon Linux File System)
  is paid. Move what you need into `~/Shared` — from then on both systems see it.
- **Windows files** are the easy direction: Linux reads `C:` fine, mounted read-only at `/mnt/windows`.
  Want write access? Change `ro` to `rw` in `/etc/fstab` — but then never leave Windows hibernated.
- **exFAT** has no Linux permissions or symlinks. Fine for documents, photos, video, music, code. Not a
  place for a git repo with symlinks, and not a place to run a Linux system from.
- **BitLocker/device-encrypted** Windows volumes won't mount on the Linux side at all. The script says so
  and the boot is unaffected (`nofail`).

## If something goes wrong

| Symptom | Fix |
|---|---|
| The script can't shrink `C:` | `defrag C: /X` in an admin prompt, reboot, run it again |
| Setup window flashed and closed | Right-click `1-Setup-Windows.cmd` → **Run as administrator** |
| Linux doesn't see the drive | `lsblk -f` — look for the partition labelled `Shared` |
| Windows sees it but Linux won't write | Re-run step 2, then check `dmesg \| tail -20` |
| Setup says the drive already exists | It reuses it; only folders and shortcuts are refreshed |
| Want to undo | Windows: Disk Management → delete the Shared volume → extend `C:` back. Linux: remove the two `Shared`/`/mnt/windows` lines from `/etc/fstab`, delete `/mnt/shared` |

Logs: `setup-windows.log` next to the Windows script; `/etc/fstab.backup.*` on the Linux side (the three
newest are kept).

## Options

```
1-Setup-Windows.cmd                     default: 30 GB, letters S–Z
1-Setup-Windows.cmd -SizeGB 60          take more space
1-Setup-Windows.cmd -DryRun             show the plan, change nothing
1-Setup-Windows.cmd -KeepHibernate      leave hibernation alone
2-setup-cachyos.sh --dry-run            show, change nothing
2-setup-cachyos.sh --no-windows         skip the read-only Windows mount
```

## Licence

MIT. Shrinking a partition is normally safe but is never risk-free — back up anything you cannot
re-download before running this.
