BUILD := build
INC := -Isrc
CFLAGS := -std=c11 -O2 -g -Wall -Wextra -Werror -Wpedantic $(INC)
CXXFLAGS := -std=c++17 -O2 -g -Wall -Wextra -Werror -Wpedantic $(INC)

.PHONY: all test sanitize clean

all: $(BUILD)/layout-gcc $(BUILD)/layout-g++ \
	$(BUILD)/bench-g++ $(BUILD)/test-layouts
	./$(BUILD)/test-layouts

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/layout-gcc: src/layout_check.c src/layouts.h | $(BUILD)
	gcc $(CFLAGS) $< -o $@

$(BUILD)/layout-g++: src/layout_check.c src/layouts.h | $(BUILD)
	g++ -x c++ $(CXXFLAGS) $< -o $@

$(BUILD)/layout-clang++: src/layout_check.c src/layouts.h | $(BUILD)
	clang++ -x c++ $(CXXFLAGS) $< -o $@

$(BUILD)/bench-g++: src/benchmark.cpp src/layouts.h | $(BUILD)
	g++ $(CXXFLAGS) $< -o $@

$(BUILD)/bench-clang++: src/benchmark.cpp src/layouts.h | $(BUILD)
	clang++ $(CXXFLAGS) $< -o $@

$(BUILD)/test-layouts: src/test_layouts.cpp src/layouts.h | $(BUILD)
	g++ $(CXXFLAGS) $< -o $@

test: all

sanitize: $(BUILD)/test-layouts-sanitize $(BUILD)/bench-sanitize
	./$(BUILD)/test-layouts-sanitize
	ASAN_OPTIONS=detect_leaks=1 ./$(BUILD)/bench-sanitize --n 1000 --rounds 1

$(BUILD)/test-layouts-sanitize: src/test_layouts.cpp src/layouts.h | $(BUILD)
	g++ -std=c++17 -O1 -g -fsanitize=address,undefined \
		-fno-omit-frame-pointer $(INC) $< -o $@

$(BUILD)/bench-sanitize: src/benchmark.cpp src/layouts.h | $(BUILD)
	g++ -std=c++17 -O1 -g -fsanitize=address,undefined \
		-fno-omit-frame-pointer $(INC) $< -o $@

clean:
	rm -rf $(BUILD)
