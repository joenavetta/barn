# Synology storage rebuild (SHR-2)

Checklist for rebuilding the DS420+ (`synology`, `synology.home.cowshed.cc`,
10.42.1.10) from one RAID 5 pool with three volumes into one SHR-2 pool with a
single Btrfs volume. Nothing here is applied by Terraform. It's all done by
hand in DSM, plus a few shell commands over SSH.

## Why

| | Now | After |
|---|---|---|
| Pool | RAID 5, 4 × 10 TB, ~27 TB | SHR-2 (RAID 6 equivalent), ~18 TB |
| Drive failures survived | 1 | 2 |
| Volumes | vol1 1 TB, vol2 1 TB, vol3 9.8 TB, 15.5 TB unallocated | one Btrfs volume, all of the pool |
| Data | ~343 GB to keep | same |

A RAID 5 rebuild of a 10 TB drive takes a day or more, and a second failure
(or an unreadable sector) during it loses the pool. RAID 6 / SHR-2 survives
that. Separate volumes on one pool add no safety; they only split the free
space, so shares and quotas do the separating instead.

RAID 5 can't be converted to SHR-2 in place with all four bays full, so the
pool has to be wiped. With only 343 GB to keep, now is the cheapest time.

**What survives:** only Volume 1 (Joe's original photos and videos).
Volume 2 (Proxmox VM backups) is empty and Volume 3 (Surveillance Station
recordings) is disposable. DSM itself lives on the system partitions on every
disk (`md0`/`md1`), not on the pool, so it, users and network settings stay.

Plan for the cameras to not record from step 3 until Surveillance Station is
back in step 7.

## 1. Inventory (before touching anything)

- [ ] **What's on Volume 1.** Find which shares live on each volume and how big
  they are:

  ```sh
  for s in backup homes NetBackup personal-backups surveillance vm-backups; do
    printf '%-18s ' "$s"; sudo synoshare --get "$s" | grep -i path
  done
  sudo du -sh /volume1/* 2>/dev/null
  ```

  Everything under `/volume1` (except `@`-prefixed system folders and
  packages) is what steps 2 and 6 must copy and restore.
- [ ] **Decide which shares to recreate.** The rebuild creates `photos`,
  `vm-backups` and `surveillance`. For the others, decide keep or drop:
  - `backup`: what writes to it?
  - `homes`: created by the user home service. Keep if anyone uses their home
    folder (re-enable the service in step 5).
  - `NetBackup`: created when the rsync service is enabled, as a destination
    for other devices. Drop unless something sends rsync backups here.
  - `personal-backups`: Time Machine or other device backups? If it's
    on Volume 1 and worth keeping, it gets copied too.
- [ ] **Packages.** Package Center > Installed: note each package and which
  volume it's on (Hyper Backup, Surveillance Station, Synology Photos, Snapshot
  Replication, etc.). Packages on a deleted volume are removed with it.
- [ ] **Share settings.** For each share to keep: permissions (users and
  groups), NFS/SMB settings, recycle bin, quota, encryption. Screenshots are
  fine.
- [ ] **Hyper Backup.** For the B2 task: which shares it covers, schedule,
  rotation, and whether client-side encryption is on. **If encryption is on,
  confirm the password and the encryption key file (`.pem`) are in 1Password
  (Home Infrastructure)**; without them the B2 copy can't be restored or
  relinked. Confirm the B2 application key is there too.
- [ ] **Surveillance Station.** Cameras (two Reolink E1 Pro), their accounts,
  recording schedules and retention. Export the configuration if offered
  (Surveillance Station > Settings > Advanced / Export), though reinstalling
  from scratch is fine.
- [ ] **DSM configuration backup.** Control Panel > Update & Restore >
  Configuration Backup > Back up configuration. Save the `.dss` file off the
  NAS (Mac or 1Password document). It covers users, groups, share
  definitions and service settings.

## 2. Make two good copies of Volume 1

- [ ] **B2 is current and healthy.** Hyper Backup > the B2 task > Back up now,
  wait for it to finish, then Action > Check backup integrity. Both must
  succeed.
- [ ] **Test-restore from B2.** Hyper Backup > Restore > Data, restore a few
  photos and a video to a temp folder (or browse with Backup Explorer) and
  open them.
- [ ] **Checksum manifest.** Over SSH, hash every file in each share to keep
  (example for one share; repeat per share). Run it in `screen`/`tmux` or
  with `nohup`; 343 GB on the J4025 takes roughly an hour.

  ```sh
  cd /volume1/<share>
  sudo find . -type f -not -path '*/@eaDir/*' -not -path '*/#recycle/*' \
    -not -path '*/#snapshot/*' -print0 | sort -z \
    | sudo xargs -0 sha256sum > ~/<share>.sha256
  wc -l ~/<share>.sha256    # file count, note it down
  ```
- [ ] **Local copy on USB.** Plug a USB drive (≥ 500 GB, exFAT or ext4) into
  the NAS; DSM mounts it at `/volumeUSB1/usbshare`. Copy each share and the
  manifest, then verify:

  ```sh
  sudo rsync -a --info=progress2 --exclude '@eaDir' --exclude '#recycle' \
    /volume1/<share>/ /volumeUSB1/usbshare/<share>/
  cp ~/<share>.sha256 /volumeUSB1/usbshare/
  cd /volumeUSB1/usbshare/<share> && sudo sha256sum -c --quiet ../<share>.sha256
  ```

  No output from `sha256sum -c --quiet` means every file matched.
- [ ] **Manifests off the NAS too.** Copy the `.sha256` files to the Mac; the
  home folder they're in is about to be wiped.
- [ ] Eject the USB drive (Control Panel > External Devices > Eject) and keep it
  unplugged during step 3.

Don't continue until the USB copy verifies **and** the B2 integrity check
passes.

## 3. Tear down

- [ ] Stop Surveillance Station and disable the Hyper Backup schedule.
- [ ] Storage Manager > Volume 3 > ⋯ > Remove. Then Volume 2, then Volume 1.
  DSM warns about the packages and shares on each; that's expected.
- [ ] Storage Manager > Storage Pool 1 > ⋯ > Remove.
- [ ] Check `cat /proc/mdstat` shows only `md0` and `md1`.

## 4. Build the new pool

- [ ] Storage Manager > Create > Storage pool: **SHR-2**, all four drives.
  Skip the drive check if offered (the drives are in use and healthy). Expect
  ~18 TB.
- [ ] Create one volume on it: **Btrfs**, maximum size. No volume encryption
  unless Joe wants it (it needs its own key in 1Password).
- [ ] The pool then runs a background parity consistency check that can take a
  day or more on 10 TB drives. The volume is usable during it, just slower.
  The restore in step 6 can run in parallel.

## 5. Shares, packages and services

All shares on Volume 1. **Turn on "Enable data checksum for advanced data
integrity" at creation**; it can't be turned on later.

- [ ] `photos`: checksum on, recycle bin on. Snapshots (step 8).
- [ ] `vm-backups`: checksum on. Used by Proxmox Backup Server (step 9).
- [ ] `surveillance`: checksum off is fine (large append-only files), quota
  **2 TB** (Edit > Advanced > Enable shared folder quota).
- [ ] Any shares kept from step 1 (`homes` via Control Panel > User & Group >
  Advanced > Enable user home service; `backup`, `personal-backups`,
  `NetBackup` only if kept).
- [ ] Reapply permissions from step 1.
- [ ] Reinstall packages on Volume 1: Hyper Backup, Snapshot Replication,
  Surveillance Station, plus any others from step 1.

## 6. Restore and verify the photos

- [ ] Plug the USB drive back in, copy each share back:

  ```sh
  sudo rsync -a --info=progress2 /volumeUSB1/usbshare/<share>/ /volume1/<share>/
  cd /volume1/<share> && sudo sha256sum -c --quiet /volumeUSB1/usbshare/<share>.sha256
  sudo find . -type f -not -path '*/@eaDir/*' -not -path '*/#recycle/*' | wc -l
  ```

  The count should match step 2. If the USB copy is unusable, restore from B2
  instead (Hyper Backup > Restore, after relinking in step 7).
- [ ] Fix ownership if rsync left files root-owned: Control Panel > Shared
  Folder > Edit > Permissions > Advanced > Apply to this folder, subfolders
  and files.
- [ ] Spot-check a few photos and videos from the Mac over SMB.
- [ ] Keep the USB copy untouched until the first new B2 backup has
  succeeded.

## 7. Reconnect backups and cameras

- [ ] **Hyper Backup.** Create > Data backup task > the same B2 destination
  and bucket > choose **Relink to an existing task** and pick the old task.
  This keeps the backup history in B2 instead of starting a new copy. Point it
  at the new `photos` share (and other kept shares), restore the schedule and
  rotation, run it once, then run an integrity check.
- [ ] **Surveillance Station.** Recording folder on the `surveillance` share.
  Re-add the two cameras, recording schedules and retention. Also set a
  storage limit in Surveillance Station (below the 2 TB share quota, e.g.
  1.8 TB, so it rotates old footage before the quota blocks writes).
- [ ] Confirm recordings appear and Hyper Backup does **not** include
  `surveillance`.

## 8. Routine checks

- [ ] **Snapshots.** Snapshot Replication > Snapshots > `photos` > Settings:
  daily, keep e.g. 30 daily + 12 monthly. Make the snapshot folder visible if
  handy for self-service restores.
- [ ] **Data scrubbing.** Storage Manager > Storage Pool > Data Scrubbing >
  schedule monthly (e.g. first Sunday, overnight). This uses the Btrfs
  checksums to find and repair bad data.
- [ ] **SMART.** Storage Manager > HDD/SSD > Settings: quick test weekly,
  extended test monthly (offset from the scrub).
- [ ] **Notifications.** Control Panel > Notification > Email, so scrub, SMART
  and disk failures reach Joe. Use the Postfix relay
  (`smtp.home.cowshed.cc`) once it exists on pve-02; until then, Proton SMTP
  directly or the DSM push notifications.

## 9. Proxmox backups through Proxmox Backup Server

Decided (Joe, 2026-11-30): Proxmox doesn't write backups to the NAS directly.
Proxmox VE backs up to **Proxmox Backup Server on pve-02**, and PBS copies to
the NAS. **PBS on pve-02 isn't built yet**, so this section waits for it. Until
then, `vm-backups` just sits empty.

Why: PBS deduplicates and does incremental backups (vzdump to a share writes a
full archive each time), verifies its chunks, and does file-level restores.

Shape of it:

- PBS on pve-02 with a **local datastore** on the 500 GB SATA SSD (`vg01`) for
  fast backups and restores.
- A **second PBS datastore on the NAS** `vm-backups` share over NFS.
- A **PBS sync job** (local, datastore to datastore) copies the local
  datastore to the NAS one after each backup window. Verify jobs and prune
  settings run on both.
- pve-01 and pve-02 add PBS as storage (`pbs` type) and back up to the local
  datastore. Terraform: the bpg provider's storage resources for the PVE side.

NAS side, when PBS exists:

- [ ] Control Panel > File Services > NFS: enable, max protocol NFSv4.1.
- [ ] `vm-backups` > Edit > NFS Permissions: host pve-02 only (10.42.1.22, or
  its Servers VLAN address after the move), read/write, **Squash: No
  mapping** (PBS needs to `chown` its chunk store to the `backup` user),
  security `sys`, async on.
- [ ] Firewall: allow NFS from pve-02 to the NAS if they end up on different
  VLANs (both are on Management today).
- [ ] Leave `vm-backups` out of Hyper Backup at first (a PBS chunk store is
  millions of small files). Off-site copies of VM backups are a separate
  decision: either Hyper Backup of `vm-backups` to B2, or a PBS S3 datastore
  pointed at B2.

Open questions for later:

- 500 GB may be tight for the local datastore once there are more VMs; dedup
  helps, but check usage after the first week.
- Retention on each datastore (e.g. local: 7 daily, 4 weekly; NAS: adds
  monthlies).

## 10. Optional: RAM to 6 GB

The DS420+ has 2 GB soldered and one empty SO-DIMM slot, and it's nearly out
of free memory (about 100 MB free of 1.7 GB). Add a **4 GB DDR4-2666
non-ECC SO-DIMM** (Synology's part is D4NESO-2666-4G; others usually work but
aren't supported) for 6 GB, the official max. Btrfs, Hyper Backup and
Surveillance Station all benefit. This can be done any time; doing it before
step 4 makes the rebuild and the restore faster. Shut down from DSM first, and
run Synology Assistant's or DSM's memory test after.
