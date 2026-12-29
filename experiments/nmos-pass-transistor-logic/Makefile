# Reproduce all ngspice cases for NMOS pass-transistor logic.
# Requires ngspice in PATH; no external model files needed (self-contained LEVEL=1 model).
NGSPICE ?= ngspice
CIRCUITS = nmos-pass nmos-vtc-pass1 nmos-vtc-pass0 nmos-chain cmos-tg cmos-inverter-weak-high tg-vtc-pass1 tg-vtc-pass0

.PHONY: all summary clean
all: $(addprefix results/,$(addsuffix .log,$(CIRCUITS))) results/run1.log

results/%.log: %.cir
	@mkdir -p results
	$(NGSPICE) -b $< > $@ 2>&1
	@if grep -qi '^Error' $@; then echo "FAIL: $<=="; grep -i '^Error' $@; exit 1; fi

results/run1.log: $(addprefix results/,$(addsuffix .log,$(CIRCUITS)))
	@printf '=== NMOS pass-transistor logic / ngspice reproduction ===\n' > $@
	@printf 'ngspice version: %s\n' "$$($(NGSPICE) --version | grep 'ngspice-')" >> $@
	@printf 'model: LEVEL=1 NMOS VTO=0.7 KP=120u GAMMA=0.4 PHI=0.7 LAMBDA=0.02; PMOS VTO=-0.7 KP=60u\n' >> $@
	@printf 'VDD=3.3 V, T=27 C, NMOS W/L=10u/1u, PMOS W/L=20u/1u, C=1p, Rload=10Meg\n\n' >> $@
	@for c in $(CIRCUITS); do \
	  printf '%s\n' "--- $$ ngspice -b $$c.cir ---" >> $@; \
	  grep -iE '^(voh_|vol_|vin_|chain_n|loss_|i_weak_|i_ideal_|v\(vout)' "results/$$c.log" | awk '!seen[$$0]++' >> $@; \
	  printf '\n' >> $@; \
	done
	@cat $@

summary: results/run1.log

clean:
	rm -f results/*.log results/*.csv
