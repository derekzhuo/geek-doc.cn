#pragma once

extern "C" {
void transaction_create(int token, int payload);
void transaction_release();
void callback_dispatch(int cycle);
int dpi_finish();
}
