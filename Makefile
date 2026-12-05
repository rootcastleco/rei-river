IVERILOG ?= iverilog
VVP ?= vvp
PYTHON ?= python3
YOSYS ?= yosys
.PHONY: test synth clean

build/river-tb: rtl/rei_river.sv tests/tb.sv
	mkdir -p build
	$(IVERILOG) -g2012 -Wall -s tb -o $@ $^

test: build/river-tb
	$(PYTHON) tests/check.py --vvp "$(VVP)" --sim $<

synth:
	mkdir -p build
	$(YOSYS) -Q -T -l build/synth.log -p 'read_verilog -sv rtl/rei_river.sv; hierarchy -check -top rei_river; synth -top rei_river -noabc; check -assert; stat'

clean:
	rm -rf build
