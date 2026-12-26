# *******************************************************************************************
#
#       Star Swarm : starswarm.asm (asl, cpu 1802) into ../starswarm.st4, at $1000.
#
#       make        : assemble it and make the .st4
#       make run    : and run it in the PC emulator (make emulators, in the top directory, first)
#
# *******************************************************************************************

ROOT = ../..
BUILD = build

OUT = ../starswarm.st4

all: $(OUT)

$(OUT): starswarm.asm $(ROOT)/source/scripts/makest4.py
	mkdir -p $(BUILD)
	cp starswarm.asm $(BUILD)/
	cd $(BUILD) && asl -q -L starswarm.asm && p2bin -q starswarm.p starswarm.bin -r '$$1000-$$'
	python3 $(ROOT)/source/scripts/makest4.py -o $@ -t "Star Swarm" -a "Paul Robson and claude.ai 2026" $(BUILD)/starswarm.bin@1000

run: all
	$(ROOT)/build/studio4 -cart $(OUT)

clean:
	rm -rf $(BUILD)

.PHONY: all run clean
