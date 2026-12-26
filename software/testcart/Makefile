# *******************************************************************************************
#
#       The test cartridge : testcart.asm (asl, cpu 1802) into ../testcart.st4, at $0800.
#
#       make        : assemble it and make the .st4
#       make run    : and run it in the PC emulator (make emulators, in the top directory, first)
#
# *******************************************************************************************

ROOT = ../..
BUILD = build

OUT = ../testcart.st4

all: $(OUT)

$(OUT): testcart.asm $(ROOT)/source/scripts/makest4.py
	mkdir -p $(BUILD)
	cp testcart.asm $(BUILD)/
	cd $(BUILD) && asl -q -L testcart.asm && p2bin -q testcart.p testcart.bin -r '$$0800-$$'
	python3 $(ROOT)/source/scripts/makest4.py -o $@ -t "Test cartridge" -a "Keypads, tone, colours 2026" $(BUILD)/testcart.bin@0800

run: all
	$(ROOT)/build/studio4 -cart $(OUT)

clean:
	rm -rf $(BUILD)

.PHONY: all run clean
