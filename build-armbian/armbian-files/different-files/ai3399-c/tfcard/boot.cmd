# AI3399-C TF recovery card boot script (self-contained: no files from eMMC)
#
# Loaded by U-Boot distro boot from the card's first (FAT32) partition:
#   /boot.scr  /Image  /initrd.gz  /board.dtb
# It always boots the recovery initramfs, which flashes /dev/mmcblk0 (eMMC).
# Pull the card and power on to boot the system installed on eMMC normally.

setenv bootargs "console=tty1 console=ttyS2,1500000 consoleblank=0 loglevel=4 ai3399c.bootsrc=tf"
setenv aic_dev "${devtype} ${devnum}:${distro_bootpart}"
echo "AI3399C TF recovery: booting from ${aic_dev}"

# One-shot bypass: when /SKIP exists on the card (written by the recovery web
# UI's "reboot into system"), boot the eMMC system instead.  The flag is
# removed here by U-Boot before booting, so it never stays on the card even
# if the eMMC system is an old image without ai3399c-tfcard-unsetskip.service.
# If the eMMC boot fails and returns, fall through to the recovery console.
if test -e ${aic_dev} /SKIP; then
	echo "AI3399C TF recovery: /SKIP found -> removing it and booting the eMMC system"
	fatrm ${aic_dev} /SKIP
	run bootcmd_mmc0
	echo "AI3399C TF recovery: eMMC boot failed, falling back to recovery"
fi

if load ${aic_dev} ${kernel_addr_r} /Image; then
	if load ${aic_dev} ${ramdisk_addr_r} /initrd.gz; then
		setenv rd_size ${filesize}
		if load ${aic_dev} ${fdt_addr_r} /board.dtb; then
			booti ${kernel_addr_r} ${ramdisk_addr_r}:${rd_size} ${fdt_addr_r}
		else
			echo "AI3399C TF recovery: failed to load /board.dtb"
		fi
	else
		echo "AI3399C TF recovery: failed to load /initrd.gz"
	fi
else
	echo "AI3399C TF recovery: failed to load /Image"
fi
