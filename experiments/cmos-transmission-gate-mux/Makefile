# Reproduce all ngspice cases for CMOS transmission-gate MUX.
# Self-contained LEVEL=1 teaching model; no external model files needed.
NGSPICE ?= ngspice
CIRCUITS = pass-level pass-vtc tg-ron-sweep tg-mux-tran

.PHONY: run all summary clean
run: results/run1.log
all: run
summary: results/run1.log
	@cat results/run1.log

results/%.log: %.cir
	@mkdir -p results
	$(NGSPICE) -b $< > $@ 2>&1
	@if grep -qi '^Error' $@; then echo "FAIL: $<=="; grep -i '^Error' $@; exit 1; fi

results/ron-summary.txt: results/tg-ron-sweep.csv
	@awk 'BEGIN{first=1} \
	  {vcm=$$2; rt=$$4; if(first){vfirst=vcm; rmin=rt; rmax=rt; vmin=vcm; vmax=vcm; first=0} \
	   if(rt<rmin){rmin=rt; vmin=vcm} if(rt>rmax){rmax=rt; vmax=vcm} vlast=vcm} \
	  END{printf "sweep_points=%d\nvcm_start=%.3f V\nvcm_end=%.3f V\nron_tg_min=%.3f ohm at Vcm=%.3f V\nron_tg_max=%.3f ohm at Vcm=%.3f V\nron_tg_max_over_min=%.4f\n", NR, vfirst, vlast, rmin, vmin, rmax, vmax, rmax/rmin}' $< > $@

results/run1.log: $(addprefix results/,$(addsuffix .log,$(CIRCUITS))) results/ron-summary.txt
	@printf '=== CMOS transmission-gate MUX / ngspice reproduction ===\n' > $@
	@printf 'ngspice version: %s\n' "$$($(NGSPICE) --version | grep 'ngspice-')" >> $@
	@printf 'model: LEVEL=1 NMOS VTO=0.7 KP=120u GAMMA=0.4 PHI=0.7 LAMBDA=0.02; PMOS VTO=-0.7 KP=60u GAMMA=0.4 PHI=0.7 LAMBDA=0.02\n' >> $@
	@printf 'VDD=3.3 V, T=27 C, NMOS W/L=10u/1u, PMOS W/L=20u/1u, CL=1p, Rload=10Meg; Ron test deltaV=4mV\n\n' >> $@
	@for c in $(CIRCUITS); do \
	  printf '%s\n' "--- $$ ngspice -b $$c.cir ---" >> $@; \
	  grep -iE '^(voh_|vol_|loss_|vtg_|vgate_|tsel_|trise_|ron_tg\[)' "results/$$c.log" | awk '!seen[$$0]++' >> $@; \
	  printf '\n' >> $@; \
	done
	@printf '%s\n' '--- Ron sweep summary (from results/tg-ron-sweep.csv) ---' >> $@
	@cat results/ron-summary.txt >> $@
	@cat $@

clean:
	rm -f results/*.log results/*.csv results/*.txt
