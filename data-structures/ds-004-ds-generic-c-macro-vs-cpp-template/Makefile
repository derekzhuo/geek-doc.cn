CC ?= gcc
CXX ?= g++
CFLAGS ?= -O2 -std=c17 -Wall -Wextra -Werror -Wpedantic
CXXFLAGS ?= -O2 -std=c++17 -Wall -Wextra -Werror -Wpedantic

SCENARIOS := single multi lto-single lto-multi
IMPLS := macro void template

.SECONDARY:

.PHONY: all test sizes overview clean

all: $(foreach s,$(SCENARIOS),$(foreach i,$(IMPLS),build/$(s)/bench-$(i) build/$(s)/test-$(i)))

build/single build/multi build/lto-single build/lto-multi:
	mkdir -p $@

build/single/%: STACK_TYPE_COUNT := 1
build/multi/%: STACK_TYPE_COUNT := 3
build/lto-single/%: STACK_TYPE_COUNT := 1
build/lto-multi/%: STACK_TYPE_COUNT := 3
build/lto-single/%: EXTRA_FLAGS := -flto
build/lto-multi/%: EXTRA_FLAGS := -flto

build/%/macro_stack.o: src/macro_stack.c src/macro_stack.h src/stack_types.h | build/%
	$(CC) $(CFLAGS) $(EXTRA_FLAGS) -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) -c $< -o $@

build/%/void_stack.o: src/void_stack.c src/void_stack.h src/stack_types.h | build/%
	$(CC) $(CFLAGS) $(EXTRA_FLAGS) -c $< -o $@

build/%/template_stack.o: src/template_stack.cpp src/template_stack_impl.hpp src/template_stack.hpp src/stack_types.h | build/%
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) -c $< -o $@

build/%/bench-macro: src/benchmark.cpp src/adapters.hpp build/%/macro_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=1 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

build/%/bench-void: src/benchmark.cpp src/adapters.hpp build/%/void_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=2 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

build/%/bench-template: src/benchmark.cpp src/adapters.hpp build/%/template_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=3 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

build/%/test-macro: src/test_main.cpp src/adapters.hpp build/%/macro_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=1 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

build/%/test-void: src/test_main.cpp src/adapters.hpp build/%/void_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=2 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

build/%/test-template: src/test_main.cpp src/adapters.hpp build/%/template_stack.o
	$(CXX) $(CXXFLAGS) $(EXTRA_FLAGS) -DSTACK_IMPL=3 -DSTACK_TYPE_COUNT=$(STACK_TYPE_COUNT) $< $(filter %.o,$^) -o $@

test: all
	@for scenario in $(SCENARIOS); do \
		for impl in $(IMPLS); do \
			echo "TEST_BEGIN scenario=$$scenario impl=$$impl"; \
			./build/$$scenario/test-$$impl || exit 1; \
		done; \
	done

sizes: all
	python3 scripts/collect_sizes.py

overview:
	bash scripts/overview.sh results/benchmark.log > results/overview.log

clean:
	rm -rf build
