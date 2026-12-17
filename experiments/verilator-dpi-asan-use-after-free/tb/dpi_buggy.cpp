#include "dpi_control.h"

#include <cstdio>

namespace {

struct Transaction {
    int token;
    int payload;
    int checksum;
};

Transaction *g_owner = nullptr;
Transaction *g_callback = nullptr;
int g_dispatches = 0;
int g_failures = 0;

int expected_checksum(int token, int payload) {
    return token ^ payload ^ 0x5a;
}

}  // namespace

extern "C" __attribute__((noinline))
void transaction_create(int token, int payload) {
    auto *tx = new Transaction{};
    tx->token = token;
    tx->payload = payload;
    tx->checksum = expected_checksum(token, payload);

    g_owner = tx;
    g_callback = tx;

    std::printf("DPI_ALLOC ptr=%p tx_id=%d payload=%d\n",
                static_cast<void *>(tx), token, payload);
    std::fflush(stdout);
}

extern "C" __attribute__((noinline))
void transaction_release() {
    std::printf("DPI_RELEASE_BEGIN owner=%p callback_alias=%p\n",
                static_cast<void *>(g_owner),
                static_cast<void *>(g_callback));
    std::fflush(stdout);

    delete g_owner;
    g_owner = nullptr;

    std::printf("DPI_RELEASE_END owner=%p callback_alias=%p\n",
                static_cast<void *>(g_owner),
                static_cast<void *>(g_callback));
    std::fflush(stdout);
}

extern "C" __attribute__((noinline))
void callback_dispatch(int cycle) {
    Transaction *tx = g_callback;
    std::printf("CALLBACK_ENTER cycle=%d alias=%p\n",
                cycle, static_cast<void *>(tx));
    std::fflush(stdout);

    const int token = tx->token;
    const int payload = tx->payload;
    const int checksum = tx->checksum;
    ++g_dispatches;

    if (checksum != expected_checksum(token, payload)) {
        ++g_failures;
    }

    std::printf("CALLBACK_READ cycle=%d tx_id=%d payload=%d checksum=%d\n",
                cycle, token, payload, checksum);
    std::fflush(stdout);
}

extern "C"
int dpi_finish() {
#ifdef PLAIN_CONTROL
    std::printf("UNINSTRUMENTED_CONTROL_END dispatches=%d failures=%d "
                "note=no_ASan_diagnostic_and_no_crash_guarantee\n",
                g_dispatches, g_failures);
#else
    std::printf("BUGGY_RUN_END dispatches=%d failures=%d\n",
                g_dispatches, g_failures);
#endif
    std::fflush(stdout);
    return g_failures == 0 ? 0 : 1;
}
