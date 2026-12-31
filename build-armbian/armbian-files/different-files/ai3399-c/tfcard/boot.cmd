# AI3399-C TF recovery card boot script (self-contained: no files from eMMC)
#
# Loaded by U-Boot distro boot from the card's first (FAT32) partition:
#   /boot.scr  /Image  /initrd.gz  /board.dtb
# It always boots the recovery initramfs, which flashes /dev/mmcblk0 (eMMC).
# Pull the card and power on to boot the system installed on eMMC normally.

setenv bootargs "console=tty1 console=ttyS2,1500000 consoleblank=0 loglevel=4 ai3399c.bootsrc=tf"
setenv aic_dev "${devtype} ${devnum}:${distro_bootpart}"
echo "AI3399C TF recovery: booting from ${aic_dev}"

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
