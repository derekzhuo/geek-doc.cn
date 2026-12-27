// GDB-031: catch throw / catch catch 捕获 C++ 异常抛出与传播
// 编译：g++ -g -O0 -std=c++17 -Wall -Wextra -fno-omit-frame-pointer
#include <cstdio>
#include <cstring>

// 自定义异常类型：带 int 字段与固定长度字符数组，便于在 catch throw 停点用 $_exception 读字段
struct Payload {
    int code;
    char msg[24];
    Payload(int c, const char* m) : code(c) {
        std::strncpy(msg, m, sizeof(msg) - 1);
        msg[sizeof(msg) - 1] = '\0';
    }
};

// 第二种异常类型：只用于 catch throw 过滤条件区分匹配/不匹配
struct OtherError {
    int id;
    explicit OtherError(int v) : id(v) {}
};

// 栈展开（unwinding）观察哨：析构时打印，证明经过该栈帧时对象被销毁
struct FrameGuard {
    const char* name;
    explicit FrameGuard(const char* n) : name(n) {}
    ~FrameGuard() {
        std::printf("UNWIND guard %s\n", name);
        std::fflush(stdout);
    }
};

__attribute__((noinline)) static void thrower(int code) {
    int local_marker = code * 10;
    (void)local_marker;
    std::printf("THROWER about to throw code=%d\n", code);
    std::fflush(stdout);
    throw Payload(code, "payload-from-thrower");
}

__attribute__((noinline)) static void middle() {
    FrameGuard guard("middle");
    thrower(42);
    std::printf("MIDDLE unreachable\n");
}

__attribute__((noinline)) static void catcher_outer() {
    try {
        middle();
    } catch (const Payload& e) {
        std::printf("CAUGHT Payload code=%d msg=%s\n", e.code, e.msg);
        std::fflush(stdout);
    }
}

__attribute__((noinline)) static void throw_other() {
    std::printf("THROW_OTHER about to throw id=7\n");
    std::fflush(stdout);
    throw OtherError(7);
}

__attribute__((noinline)) static void catch_other() {
    try {
        throw_other();
    } catch (const OtherError& e) {
        std::printf("CAUGHT OtherError id=%d\n", e.id);
        std::fflush(stdout);
    }
}

__attribute__((noinline)) static void rethrow_chain() {
    try {
        FrameGuard inner("rethrow-inner");
        try {
            throw Payload(9, "from-rethrow-inner");
        } catch (const Payload& e) {
            std::printf("INNER_CAUGHT code=%d msg=%s\n", e.code, e.msg);
            std::fflush(stdout);
            throw;
        }
    } catch (const Payload& e) {
        std::printf("OUTER_CAUGHT code=%d msg=%s\n", e.code, e.msg);
        std::fflush(stdout);
    }
}

__attribute__((noinline)) static void loop_throws() {
    for (int i = 0; i < 3; ++i) {
        try {
            throw Payload(i * 11, "loop");
        } catch (const Payload& e) {
            std::printf("LOOP_CAUGHT i=%d code=%d msg=%s\n", i, e.code, e.msg);
            std::fflush(stdout);
        }
    }
}

// noexcept 函数里抛出的异常无法被任何 catch 接住，必然走 std::terminate
__attribute__((noinline)) static void must_not_throw() noexcept {
    std::printf("NOEXCEPT about to throw\n");
    std::fflush(stdout);
    throw Payload(7, "from-noexcept");
}

__attribute__((noinline)) static void quiet_path() {
    std::printf("QUIET no exception here\n");
    std::fflush(stdout);
}

int main(int argc, char** argv) {
    const char* mode = (argc > 1) ? argv[1] : "throw";
    if (std::strcmp(mode, "throw") == 0) {
        catcher_outer();
    } else if (std::strcmp(mode, "other") == 0) {
        catch_other();
    } else if (std::strcmp(mode, "rethrow") == 0) {
        rethrow_chain();
    } else if (std::strcmp(mode, "loop") == 0) {
        loop_throws();
    } else if (std::strcmp(mode, "noexcept") == 0) {
        must_not_throw();
    } else if (std::strcmp(mode, "quiet") == 0) {
        quiet_path();
    } else {
        std::printf("UNKNOWN_MODE %s\n", mode);
        return 2;
    }
    std::printf("MAIN_DONE mode=%s\n", mode);
    return 0;
}
