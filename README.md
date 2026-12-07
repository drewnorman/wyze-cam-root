# Thingino installer cards for Wyze cameras

Use this repository to prepare a microSD installer for a supported camera running factory Wyze firmware. Complete first-boot provisioning and subsequent firmware updates in Thingino’s web UI.

| Model ID | Camera | Installer image |
| --- | --- | ---: |
| `wyze-cam-v3` | Wyze Cam v3 with WYZEC3-compatible hardware | 120 MiB |
| `wyze-cam-pan-v2` | Wyze Cam Pan v2, model WYZECP2, with T31X / GC2053 / ATBM6031 | 256 MiB |

Confirm the model on each physical camera before flashing. The v3 has a square face and the v4 a circular one. A swappable base can carry a WYZEC3 label on different hardware. Use the Pan v2 profile for a unit identified as WYZECP2. [Thingino v3 guide](https://github.com/themactep/thingino-firmware/wiki/Camera:-Wyze-v3) · [Thingino Pan v2 hardware](https://thingino.com/cameras/66)

The [installer catalog](models.tsv) records the pins and SHA-256 hashes. Both ZIPs contain a single `sd.img` with an MBR and one FAT32 LBA partition. Add future models using this workflow by adding a catalog row and documenting hardware identification, initial setup, and recovery for the pin. Keep each pin tied to an immutable upstream commit.

## Prepare and verify the card

Run `direnv allow` or enter the pinned environment with `nix develop`. List available models and connected disks.

```sh
just models
just devices
```

Identify the removable USB reader and set `DISK` to its whole-disk `/dev/disk/by-id/` path. A whole-disk path has no `-partN` suffix. Check the capacity and device identity each time you insert a card. Use a card at least as large as the selected image.

```sh
MODEL=wyze-cam-pan-v2
DISK=/dev/disk/by-id/usb-YOUR_READER_ID
just fetch "$MODEL"
sudo just flash "$MODEL" "$DISK"
sudo just verify "$MODEL" "$DISK"
```

Set `MODEL=wyze-cam-v3` for a compatible Wyze Cam v3. `just fetch` validates the ZIP hash, CRC, archive member, image size, and image hash before publishing to `downloads/<model>/<commit>/`. Fetch once with the model argument to populate that cache even if a previous checkout already has installer files directly in `downloads/`.

The flash command displays the model, disk, and mounts before asking you to type `ERASE /dev/sdX` for the resolved disk. It rechecks identity before unmounting, then opens the disk exclusively and confirms its identity on the open device. It uses that same handle to write and compare every installer byte. Flashing requires Python 3 and a kernel that exposes the Linux block-device sequence number (available upstream since Linux 5.15). `just verify` independently performs a read-only comparison. Eject the verified card before first boot. Archive the factory backup and reimage the card before each additional camera, including cameras of the same model.

## First boot and factory backup

1. Power off the stock camera, insert the installer card, and power it on. Allow about 3–4 minutes for the provisioning Wi-Fi network to appear. [Pinned v3 installer guide](https://github.com/wltechblog/thingino-installers/blob/d3017aff4989a6b63cef6d680993b08b42261675/wyze-cam-3/README.md) · [Pinned Pan v2 installer guide](https://github.com/wltechblog/thingino-installers/blob/2a48818d6304c4bae4e14b59119333ec802813d5/wyze-cam-pan-v2/README.md)
2. Join the provisioning network. In the Thingino web UI, give the camera a distinct hostname, configure the existing camera Wi-Fi, and set its credentials. Find its lease on the camera network and confirm that its web UI is reachable. Set a unique streaming password before adding the camera to a client. [Thingino first-boot and credential guide](https://github.com/WLTB-Gino/thingino-users-manual/blob/main/manual.md#provisioning)
3. Power the camera down and mount the installer card on the computer. Use `lsblk -f` to find the mount point and locate `WYZE_BACKUP_*/combined_backup.bin`. Copy the file with a distinct ID for each physical camera. The following example uses `pan-v2-1`.

   ```sh
   just backup pan-v2-1 "/run/media/$USER/INSTALLER/WYZE_BACKUP_xxxxx/combined_backup.bin"
   (cd backups/pan-v2-1 && sha256sum --check combined_backup.bin.sha256)
   ```

4. Keep a second copy of the backup and checksum outside this repository before updating the camera or reimaging the card. Each backup belongs to the physical camera that generated it. If the backup is missing, preserve the card and its logs until you have diagnosed the first boot.

## Update firmware and verify operation

Boot Thingino with the installer card removed. Test the bundled build first and note its version. Use **Tools → Flash Operations** for a full firmware update. For a v3, select the firmware build that matches its exact hardware profile. [Thingino hardware profiles](https://github.com/themactep/thingino-firmware/blob/master/docs/hardware/supported-hardware.md#wyze)

For a Pan v2 running an older build, `firmware-2026-11-05` is the pinned build for retesting the video regression. Download the exact Pan v2 firmware and run this check in the download directory before uploading it in **Flash Operations**. Proceed only if the checksum reports `OK`. [Pinned Pan v2 firmware](https://github.com/themactep/thingino-firmware/releases/download/firmware-2026-11-05/thingino-wyze_campan2_t31x_gc2053_atbm6031.bin) · [Upstream retest recommendation](https://github.com/themactep/thingino-firmware/issues/1784)

```sh
printf '%s  %s\n' \
  e9b48fbbde39a2b7577f49d75fae5a844e26680be3e60c505bfc6976c557c859 \
  thingino-wyze_campan2_t31x_gc2053_atbm6031.bin | sha256sum --check
```

After reboot, verify the web UI and both RTSP streams (`/ch0` and `/ch1`) in the intended client. For the Pan v2, check that ONVIF moves both pan and tilt in the expected directions. Record the firmware build that passes. If the Pan v2 boots but video is blank after updating, capture the build, stream behavior, and diagnostics before recovery. [Pan v2 video regression report](https://github.com/themactep/thingino-firmware/issues/1784)

## Restore factory firmware

For either model, verify that unit’s archived `combined_backup.bin` against its checksum. Copy it to the root of a clean FAT32 card as `autoupdate-full.bin`. Use that as the only file on the card. Insert it with the camera powered off, then power on and allow a few minutes for restoration. Press **Setup** and listen for the Wyze “Ready to connect” prompt. [v3 recovery](https://github.com/wltechblog/thingino-installers/blob/d3017aff4989a6b63cef6d680993b08b42261675/wyze-cam-3/README.md#reversal-steps) · [Pan v2 recovery](https://github.com/wltechblog/thingino-installers/blob/2a48818d6304c4bae4e14b59119333ec802813d5/wyze-cam-pan-v2/README.md#reversal-steps)

## Diagnostics

- If the reader or card is missing, check `just devices` and `journalctl -k -n 80 --no-pager` for reader or filesystem errors. Before first camera boot, inspect the partition layout with `sudo fdisk -l "$DISK"` and recheck the card with `sudo just verify "$MODEL" "$DISK"`.
- If the provisioning network is missing, rescan for it and check the router’s DHCP leases in case the camera already joined. If the camera boots stock and says “Ready to connect,” recheck the camera identification. Mount the card and inspect the `WYZE_BACKUP_*` directory and installer logs before retrying. The ignored `logs/` directory can hold local diagnostic copies.

## License

The scripts and documentation are available under the [MIT License](LICENSE). The downloaded installers are subject to their upstream license.
