TB    ?= tb_aes_gcm_core
TESTS  = tb_aes_top tb_aes_gcm_core tb_macsec_tx

.PHONY: all run vsim vectors clean

all:
	@for t in $(TESTS); do $(MAKE) --no-print-directory run TB=$$t; done

run:
	iverilog -g2012 -I ../tb -o $(TB).vvp -f rtl.f ../tb/$(TB).sv
	vvp -n $(TB).vvp

vsim:
	vlib work
	vlog -sv +incdir+../tb -f rtl.f ../tb/$(TB).sv
	vsim -c $(TB) -do "run -all; quit -f"

vectors:
	python3 ../tb/gen_vectors.py ../tb

clean:
	rm -rf *.vvp work transcript vsim.wlf
