"""Write and compare an installer using the same exclusively opened disk."""

from array import array
import fcntl
import os
import stat
import subprocess
import sys


# Linux block-device ioctl requests from <linux/fs.h> on x86_64 and aarch64.
BLKGETDISKSEQ = 0x80081280  # _IOR(0x12, 128, __u64)
BLKRRPART = 0x125F  # _IO(0x12, 95)


def write_image(disk, expected_device, expected_sequence, image, image_bytes):
    flags = os.O_RDWR | os.O_EXCL | os.O_NOFOLLOW
    with os.fdopen(os.open(disk, flags), "r+b", buffering=0) as target:
        descriptor = target.fileno()
        device = os.fstat(descriptor)
        if not stat.S_ISBLK(device.st_mode):
            raise OSError("Flash target is not a block device.")

        sequence = array("Q", [0])
        try:
            fcntl.ioctl(descriptor, BLKGETDISKSEQ, sequence)
        except OSError as error:
            raise OSError(f"Cannot read Linux disk sequence on {disk}: {error}") from error

        device_number = f"{os.major(device.st_rdev)}:{os.minor(device.st_rdev)}"
        if device_number != expected_device or sequence[0] != expected_sequence:
            raise OSError("Disk identity changed; start again.")

        print(f"Writing {image} to {disk}…", flush=True)
        write = subprocess.run(
            ["dd", f"if={image}", "bs=4M", "iflag=fullblock", "conv=fsync", "status=progress"],
            stdout=descriptor,
            check=False,
        )
        if write.returncode != 0:
            raise OSError("Image write failed.")

        print("Comparing written bytes…", flush=True)
        os.lseek(descriptor, 0, os.SEEK_SET)
        compare = subprocess.run(
            ["cmp", "-n", str(image_bytes), "--", image, "-"],
            stdin=descriptor,
            check=False,
        )
        if compare.returncode != 0:
            raise OSError("Read-back comparison failed.")

        try:
            fcntl.ioctl(descriptor, BLKRRPART)
        except OSError as error:
            print(f"Warning: Cannot refresh partition table on {disk}: {error}", file=sys.stderr)


def main():
    if len(sys.argv) != 6:
        sys.exit("Usage: write_image.py DISK MAJOR:MINOR DISK_SEQUENCE IMAGE IMAGE_BYTES")

    disk, device_number, sequence, image, image_bytes = sys.argv[1:]
    try:
        write_image(disk, device_number, int(sequence), image, int(image_bytes))
    except (OSError, ValueError) as error:
        sys.exit(f"Error: {error}")


if __name__ == "__main__":
    main()
