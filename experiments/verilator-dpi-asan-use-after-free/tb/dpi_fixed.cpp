#include "dpi_control.h"

#include <cstdint>
#include <cstdio>
#include <memory>

namespace {

struct Transaction {
    int token;
    int payload;
    int checksum;
};

// The owner and the registered callback each hold a reference. Releasing the
// owner therefore does not destroy a transaction that the callback may use.
std::shared_ptr<Transaction> g_owner;
std::shared_ptr<Transaction> g_callback;
int g_dispatches = 0;
int g_failures = 0;

int expected_checksum(int token, int payload) {
    return token ^ payload ^ 0x5a;
}

}  // namespace

extern "C" __attribute__((noinline))
void transaction_create(int token, int payload) {
    auto tx = std::make_shared<Transaction>();
    tx->token = token;
    tx->payload = payload;
    tx->checksum = expected_checksum(token, payload);

    g_owner = tx;
    g_callback = tx;
    void *address = tx.get();
    tx.reset();

    std::printf("DPI_ALLOC ptr=%p tx_id=%d payload=%d refs=%ld\n",
                address, token, payload, g_owner.use_count());
    std::fflush(stdout);
}

extern "C" __attribute__((noinline))
void transaction_release() {
    std::printf("DPI_RELEASE_BEGIN owner=%p callback=%p refs=%ld\n",
                static_cast<void *>(g_owner.get()),
                static_cast<void *>(g_callback.get()),
                g_owner.use_count());
    std::fflush(stdout);

    g_owner.reset();

    std::printf("DPI_RELEASE_END owner=%p callback=%p refs=%ld\n",
                static_cast<void *>(g_owner.get()),
                static_cast<void *>(g_callback.get()),
                g_callback.use_count());
    std::fflush(stdout);
}

extern "C" __attribute__((noinline))
void callback_dispatch(int cycle) {
    // Keep a local strong reference for the whole callback, even if another
    // owner drops its reference while this function is executing.
    std::shared_ptr<Transaction> tx = g_callback;
    if (!tx) {
        std::printf("CALLBACK_SKIP cycle=%d reason=no_registered_transaction\n",
                    cycle);
        std::fflush(stdout);
        return;
    }

    std::printf("CALLBACK_ENTER cycle=%d alias=%p refs=%ld\n",
                cycle, static_cast<void *>(tx.get()), tx.use_count());
    std::fflush(stdout);

    const int token = tx->token;
    const int payload = tx->payload;
    const int checksum = tx->checksum;
    ++g_dispatches;

    if (token != 41 || payload != 112 ||
        checksum != expected_checksum(token, payload)) {
        ++g_failures;
    }

    std::printf("CALLBACK_READ cycle=%d tx_id=%d payload=%d checksum=%d\n",
                cycle, token, payload, checksum);
    std::fflush(stdout);
}

extern "C"
int dpi_finish() {
    g_callback.reset();
    const int status = (g_dispatches == 2 && g_failures == 0) ? 0 : 1;
    std::printf("FIXED_VECTOR_%s dispatches=%d failures=%d\n",
                status == 0 ? "PASS" : "FAIL", g_dispatches, g_failures);
    std::fflush(stdout);
    return status;
}
