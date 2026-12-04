/*
 * GMUINFO.C - RUTHWIN OS Week 5 C application
 */
#include "gmuos.h"

__attribute__((used, noinline))
void gmu_main(void)
{
    gmu_clear();

    gmu_print("========================================");
    gmu_newline();
    gmu_print("              RUTHWIN OS");
    gmu_newline();
    gmu_print("        C Application - Week 5");
    gmu_newline();
    gmu_print("       UE25CS2304 - OS PBL");
    gmu_newline();
    gmu_print("========================================");
    gmu_newline();
    gmu_newline();

    gmu_print("C Application successfully started!");
    gmu_newline();
    gmu_print("This program demonstrates:");
    gmu_newline();
    gmu_print("  gmu_clear()");
    gmu_newline();
    gmu_print("  gmu_print()");
    gmu_newline();
    gmu_print("  gmu_newline()");
    gmu_newline();
    gmu_print("  gmu_wait_key()");
    gmu_newline();
    gmu_newline();

    gmu_print("RUTHWIN OS - Operating System PBL");
    gmu_newline();
    gmu_print("Press any key to return...");
    gmu_newline();

    (void)gmu_wait_key();
}

GMU_C_ENTRY(gmu_main)
