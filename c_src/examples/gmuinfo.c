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

static void print_number(gmu_u16 value)
{
    char digits[6];
    gmu_u8 length = 0;

    do {
        digits[length++] = (char)('0' + (value % 10));
        value = (gmu_u16)(value / 10);
    } while (value != 0 && length < 5);

    digits[length] = '\0';
    for (gmu_u8 i = 0; i < length / 2; i++) {
        char tmp = digits[i];
        digits[i] = digits[length - 1 - i];
        digits[length - 1 - i] = tmp;
    }
    gmu_print(digits);
}

/* Print the comma-separated 8.3 names returned by os_get_file_list. */
static void print_file_list(const char *list, gmu_u16 *count)
{
    char name[13];
    gmu_u8 name_length = 0;
    gmu_u8 columns = 0;

    *count = 0;

    while (*list != '\0') {
        if (*list == ',') {
            name[name_length] = '\0';
            gmu_print("  ");
            gmu_print(name);
            ++(*count);
            ++columns;
            if (columns == 4) {
                gmu_newline();
                columns = 0;
            }
            name_length = 0;
        } else if (name_length < 12) {
            name[name_length++] = *list;
        }
        ++list;
    }

    if (name_length != 0) {
        name[name_length] = '\0';
        gmu_print("  ");
        gmu_print(name);
        ++(*count);
        ++columns;
    }

    if (columns != 0)
        gmu_newline();
}

__attribute__((used, noinline))
void gmu_main(void)
{
    char time_text[8];
    char date_text[16];
    static char file_list[1024];
    gmu_u8 api_version;
    gmu_u8 file_list_error;
    gmu_u16 file_count;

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

    gmu_print("Press any key for Week 8 API demo...");
    gmu_newline();
    (void)gmu_wait_key();

    gmu_clear();
    gmu_print("========================================");
    gmu_newline();
    gmu_print("       RUTHWIN OS - WEEK 8 C API");
    gmu_newline();
    gmu_print("========================================");
    gmu_newline();
    gmu_print("C wrapper: gmu_get_file_list()");
    gmu_newline();
    gmu_print("OS service: os_get_file_list (0x0042)");
    gmu_newline();
    gmu_print("Directory entries from the kernel:");
    gmu_newline();

    file_list_error = gmu_get_file_list(file_list);
    if (file_list_error != 0) {
        gmu_print("ERROR: kernel could not read directory.");
        gmu_newline();
    } else {
        if (file_list[0] == '\0') {
            gmu_print("(No files found)");
            gmu_newline();
            file_count = 0;
        } else {
            print_file_list(file_list, &file_count);
        }

        gmu_print("File count: ");
        print_number(file_count);
        gmu_newline();
    }

    gmu_print("API 0x0042 returned the disk file list to C.");
    gmu_newline();
    gmu_print("Press any key to return...");
    gmu_newline();

    (void)gmu_wait_key();
}

GMU_C_ENTRY(gmu_main)