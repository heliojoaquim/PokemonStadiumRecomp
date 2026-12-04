#include "ultramodern/ps4_trace.hpp"
#include "ultramodern/scheduler_tick.hpp"
#include "trace_instrument.h"

using ultramodern::now_ms;

void psr_instrument_enter(const char* name, uint64_t ms) {
    psr_trace_now("[faint-diag] enter %s t=%llums", name,
                  (unsigned long long)ms);
}

void psr_instrument_exit(const char* name, uint64_t ms) {
    psr_trace_now("[faint-diag] exit %s t=%llums", name,
                  (unsigned long long)ms);
}

void psr_instrument_recvmesg_before(const char* name, uint64_t ms) {
    psr_trace_now("[faint-diag] recv-before %s t=%llums", name,
                  (unsigned long long)ms);
}

void psr_instrument_recvmesg_after(const char* name, uint64_t ms) {
    psr_trace_now("[faint-diag] recv-after %s t=%llums", name,
                  (unsigned long long)ms);
}

uint64_t psr_instrument_now_ms(void) {
    return now_ms();
}

void psr_instrument_trace(const char* fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof(buf) - 2, fmt, ap);
    va_end(ap);
    if (n <= 0) {
        return;
    }
    if ((size_t)n >= sizeof(buf) - 1) {
        n = (int)sizeof(buf) - 2;
    }
    buf[n] = '\n';
    ps4trace::emit(buf, (size_t)n + 1);
}
