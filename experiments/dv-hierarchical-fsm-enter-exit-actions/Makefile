PYTHON ?= python3.13

.PHONY: test negative clean

test:
	TESTCASE=test_normal_completion,test_parent_preemption,test_reentry_after_fault $(PYTHON) run.py

negative:
	TESTCASE=test_duplicate_exit_rejected $(PYTHON) run.py

clean:
	rm -rf build results __pycache__
