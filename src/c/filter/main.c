/*
 * main.c
 *
 * CORRECTED ARCHITECTURE: the CPU's only job is to configure the filter's
 * coefficients once at boot.  From then on, samples flow entirely in
 * hardware: UART RX -> filter -> UART TX, continuously, with no CPU
 * involvement per sample -- exactly like the original adjipangestu7 design,
 * except the coefficients are now set from software instead of a physical
 * switch, over the AXI bus.
 *
 * A single status word is left at a fixed RAM address (0x1000_0000) so a
 * debugger or testbench can confirm boot succeeded without needing UART:
 *   0xF1170000 | preset  ->  coefficients loaded and verified
 *   0xDEAD0000            ->  filter peripheral not found on the bus
 *   0xBAD00000 | bitmask  ->  a coefficient read back different from what
 *                             was written (bit0 = b0 mismatch, bit1 = a1)
 */
#include <stdint.h>
#include "filter.h"

#define STATUS_ADDR 0x10000000u
static volatile uint32_t *const status = (volatile uint32_t *)STATUS_ADDR;

int main(void)
{
    uint32_t bad = 0;

    /* 1. Is the peripheral on the bus?  Catches a wrong address range or a
     *    mis-wired interconnect before anything else confuses you. */
    if (!filt_present()) {
        *status = 0xDEAD0000u;
        for (;;) { }
    }

    /* 2. Load the default Butterworth preset (500 Hz lowpass, fs = 8000 Hz).
     *    This also clears the delay line, so the hardware starts clean. */
    filt_load(FILT_DEFAULT);

    /* 3. Verify one coefficient per stage made it across the bus intact. */
    {
        volatile int32_t *s1 = FILT_S1_B0;
        if (s1[0] != (int32_t)filt_presets[FILT_DEFAULT].stage[0].b0)
            bad |= 0x1u;
        if (s1[3] != (int32_t)filt_presets[FILT_DEFAULT].stage[0].a1)
            bad |= 0x2u;
    }

    *status = bad ? (0xBAD00000u | bad) : (0xF1170000u | (uint32_t)FILT_DEFAULT);

    /* 4. Done.  The UART <-> filter <-> UART path is pure hardware from here
     *    on; there is nothing left for the CPU to do. */
    for (;;) { }

    return 0;
}