/*
 * filter.h -- driver for the AXI4-Lite Butterworth peripheral.
 *
 * CORRECTED ARCHITECTURE: AXI is used for exactly one thing -- writing the
 * coefficient registers.  The sample data path is a direct hardware
 * connection, UART RX -> filter -> UART TX, exactly like the original
 * adjipangestu7 design.  It runs continuously and is not touched by software
 * after boot.  There is no FILT_DATA_IN / FILT_DATA_OUT / filt_step() any
 * more -- that was last iteration's mistake (pushing samples through the CPU)
 * and has been removed along with the register offsets it used.
 */
#ifndef FILTER_H
#define FILTER_H

#include <stdint.h>
#include "filter_coeff.h"

#define FILT_BASE       0x00030000u

#define FILT_CTRL       (*(volatile uint32_t *)(FILT_BASE + 0x00))
#define FILT_STATUS     (*(volatile uint32_t *)(FILT_BASE + 0x04))
#define FILT_S1_B0      (  (volatile int32_t *)(FILT_BASE + 0x10))
#define FILT_S2_B0      (  (volatile int32_t *)(FILT_BASE + 0x24))
#define FILT_ID         (*(volatile uint32_t *)(FILT_BASE + 0x38))

#define FILT_ID_VALUE   0xF1170001u
#define FILT_CTRL_CLEAR 0x1u

/* Is the peripheral actually responding on the bus? */
static inline int filt_present(void)
{
    return FILT_ID == FILT_ID_VALUE;
}

/* Zero the delay line.  Always do this after changing coefficients --
 * otherwise stale state runs through the new transfer function and can
 * produce a large transient. */
static inline void filt_clear(void)
{
    FILT_CTRL = FILT_CTRL_CLEAR;
}

/* Load one of the generated Butterworth presets. Call once at boot (or
 * whenever the preset should change); the hardware datapath does the rest,
 * continuously, without further software involvement. */
static void filt_load(int preset)
{
    const filt_preset_t *p = &filt_presets[preset];
    volatile int32_t *s1 = FILT_S1_B0;
    volatile int32_t *s2 = FILT_S2_B0;

    s1[0] = p->stage[0].b0;  s1[1] = p->stage[0].b1;  s1[2] = p->stage[0].b2;
    s1[3] = p->stage[0].a1;  s1[4] = p->stage[0].a2;

    s2[0] = p->stage[1].b0;  s2[1] = p->stage[1].b1;  s2[2] = p->stage[1].b2;
    s2[3] = p->stage[1].a1;  s2[4] = p->stage[1].a2;

    filt_clear();
}

#endif /* FILTER_H */