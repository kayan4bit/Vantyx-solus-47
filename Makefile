# VANTYX LINUX 47 (Solus Edition) - build orchestration.
# All real work happens in scripts/*.sh, engine/ and the docker wrapper;
# this file only makes the common paths convenient.
#
# FLAVORS (GNOME is the primary line since 2026-11-27):
#   make remaster          -> GNOME flavor: VANTYX-SOLUS-47-GNOME-x86_64.iso
#                              (remasters the official Solus GNOME ISO)
#   make remaster-xfce     -> Xfce flavor: VANTYX-SOLUS-47-x86_64.iso
#                              (remasters the official Solus Xfce ISO)
# The flavor is selected by VANTYX_DESKTOP (gnome|xfce) everywhere.

ISO_NAME = VANTYX-SOLUS-47-GNOME-x86_64.iso
ISO_NAME_XFCE = VANTYX-SOLUS-47-x86_64.iso
OUT      = vantyx-iso-out
ISO      = $(OUT)/$(ISO_NAME)
QEMU_TIMEOUT ?= 300

.PHONY: all remaster remaster-gnome remaster-xfce verify verify-xfce \
        test-qemu-uefi test-qemu-legacy verify-source qa \
        doctor apply apply-gnome apply-xfce engine-selftest gui help clean

all: remaster verify

help:
	@echo "VANTYX LINUX 47 (Solus Edition) build targets:"
	@echo "  make all              full build: remaster + verify (docker required)"
	@echo "  make remaster         build the GNOME ISO via build-vantyx-solus.sh (docker)"
	@echo "  make remaster-gnome   alias of remaster (GNOME is the primary line)"
	@echo "  make remaster-xfce    build the Xfce ISO (original flavor)"
	@echo "  make verify           verify the produced GNOME ISO with xorriso"
	@echo "  make verify-xfce      verify the produced Xfce ISO"
	@echo "  make test-qemu-uefi   UEFI boot smoke test (needs qemu-system-x86 + ovmf)"
	@echo "  make test-qemu-legacy legacy BIOS boot smoke test (needs qemu-system-x86)"
	@echo "  make verify-source    source tree contract check (tests/verify-source.sh)"
	@echo "  make qa               run the 20 QA rounds (tests/run-18-rounds.sh)"
	@echo "  make doctor           probe this system (sudo not required)"
	@echo "  make apply            GNOME flavor transform of THIS system (sudo)"
	@echo "  make apply-xfce       Xfce flavor transform of THIS system (sudo)"
	@echo "  make engine-selftest  asset generator self-tests (no writes)"
	@echo "  make gui              launch the VANTYX Control GUI (needs python3-gobject)"
	@echo "  make clean            remove outputs and work dirs"
	@echo "Variables: OUT=$(OUT) ISO=$(ISO) QEMU_TIMEOUT=$(QEMU_TIMEOUT)"

remaster remaster-gnome:
	VANTYX_DESKTOP=gnome bash build-vantyx-solus.sh

remaster-xfce:
	VANTYX_DESKTOP=xfce bash build-vantyx-solus.sh

verify:
	VANTYX_ISO_FLAVOR=gnome bash scripts/verify-iso.sh "$(ISO)"

verify-xfce:
	VANTYX_ISO_FLAVOR=xfce bash scripts/verify-iso.sh "$(OUT)/$(ISO_NAME_XFCE)"

test-qemu-uefi:
	VANTYX_QEMU_TIMEOUT=$(QEMU_TIMEOUT) VANTYX_QEMU_CDLABEL=SolusLiveGNOME \
	    bash scripts/boot-qemu-uefi.sh "$(ISO)"

test-qemu-legacy:
	VANTYX_QEMU_TIMEOUT=$(QEMU_TIMEOUT) VANTYX_QEMU_CDLABEL=SolusLiveGNOME \
	    bash scripts/boot-qemu-legacy.sh "$(ISO)"

verify-source:
	bash tests/verify-source.sh 1

qa:
	bash tests/run-18-rounds.sh

doctor:
	bash engine/vantyx doctor

apply apply-gnome:
	bash engine/vantyx apply --desktop gnome

apply-xfce:
	bash engine/vantyx apply --desktop xfce

engine-selftest:
	python3 assets/generate.py --out /tmp/vantyx-selftest-assets --self-test
	rm -rf /tmp/vantyx-selftest-assets
	python3 assets/generate-theme.py --self-test

gui:
	python3 gui/vantyx-gui.py

clean:
	rm -rf "$(OUT)" /var/tmp/vantyx-work
