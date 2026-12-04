#include "gmuos.h"

/*
 * RUTHWIN OS - Week 6 SYSINFO
 *
 * C wrapper -> existing MikeOS API:
 * gmu_print()            -> 0x0003
 * gmu_clear()            -> 0x0009
 * gmu_newline()          -> 0x000F
 * gmu_wait_key()         -> 0x0012
 * gmu_get_time_string()  -> 0x0054
 * gmu_get_api_version()  -> 0x0057
 * gmu_get_date_string()  -> 0x005D
 */

static void print_number(gmu_u8 value)
{
    char tens;
    char ones;

    tens = (char)('0' + (value / 10));
    ones = (char)('0' + (value % 10));

    if (value >= 10)
        gmu_print((char[2]){tens, '\0'});

    gmu_print((char[2]){ones, '\0'});
}

__attribute__((used, noinline))
void gmu_main(void)
{
    char time_text[8];
    char date_text[16];
    gmu_u8 api_version;

    gmu_clear();

    gmu_get_time_string(time_text);
    gmu_get_date_string(date_text);
    api_version = gmu_get_api_version();

    gmu_print("========================================");
    gmu_newline();
    gmu_print("          RUTHWIN OS - SYSINFO");
    gmu_newline();
    gmu_print("             WEEK 6 C APP");
    gmu_newline();
    gmu_print("========================================");
    gmu_newline();

    gmu_print("OS Name      : RUTHWIN OS");
    gmu_newline();
    gmu_print("Base OS      : MikeOS 4.7.0");
    gmu_newline();
    gmu_print("Architecture : 16-bit x86");
    gmu_newline();
    gmu_print("Load Offset  : 0x8000");
    gmu_newline();
    gmu_print("API Version  : ");

    if (api_version == 18)
        gmu_print("18");
    else
        gmu_print("UNKNOWN");

    gmu_newline();

    gmu_print("Time         : ");
    gmu_print(time_text);
    gmu_newline();

    gmu_print("Date         : ");
    gmu_print(date_text);
    gmu_newline();

    gmu_print("C API -> OS SERVICE");
    gmu_newline();
    gmu_print("print ->0003 clear ->0009");
    gmu_newline();
    gmu_print("newline->000F wait ->0012");
    gmu_newline();
    gmu_print("time ->0054 api ->0057");
    gmu_newline();
    gmu_print("date ->005D");
    gmu_newline();

    gmu_print("Week 6: runtime OS API info");
    gmu_newline();
    gmu_print("read successfully from C.");
    gmu_newline();

    gmu_print("Press any key to return...");
    gmu_newline();

    (void)gmu_wait_key();
}

GMU_C_ENTRY(gmu_main)