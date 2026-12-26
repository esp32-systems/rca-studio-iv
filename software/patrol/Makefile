# *******************************************************************************************
#
#       Planet Patrol : patrol.asm (asl, cpu 1802) into ../patrol.st4 : two blocks, the code
#       at $1000 (4K) and, at $8000 (8K), the mountains (terrain.inc, made by maketerrain.py), the
#       tables and the sprites.
#
#       make        : assemble it and make the .st4
#       make run    : and run it in the PC emulator (make emulators, in the top directory, first)
#
# *******************************************************************************************

ROOT = ../..
BUILD = build

OUT = ../patrol.st4

all: $(OUT)

$(OUT): patrol.asm maketerrain.py $(ROOT)/source/scripts/makest4.py
	mkdir -p $(BUILD)
	cp patrol.asm $(BUILD)/
	python3 maketerrain.py $(BUILD)/terrain.inc
	cd $(BUILD) && asl -q -L patrol.asm && p2bin -q patrol.p code.bin -r '$$1000-$$1FFF' && p2bin -q patrol.p terrain.bin -r '$$8000-$$9FFF'
	python3 $(ROOT)/source/scripts/makest4.py -o $@ -t "Planet Patrol" -a "Paul Robson and claude.ai 2026" $(BUILD)/code.bin@1000 $(BUILD)/terrain.bin@8000

run: all
	$(ROOT)/build/studio4 -cart $(OUT)

clean:
	rm -rf $(BUILD)

.PHONY: all run clean
