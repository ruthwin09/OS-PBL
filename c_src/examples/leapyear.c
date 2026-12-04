#include "gmuos.h"

static unsigned char bios_getchar(void)
{
    unsigned short ax;

    __asm__ volatile (
        "xor %%ah, %%ah\n\t"
        "int $0x16"
        : "=a"(ax)
        :
        : "cc"
    );

    return (unsigned char)(ax & 0x00FF);
}

static void bios_putchar(unsigned char ch)
{
    unsigned short ax = (unsigned short)(0x0E00u | ch);

    __asm__ volatile (
        "int $0x10"
        : "+a"(ax)
        :
        : "cc"
    );
}

static void read_year(char *buffer, unsigned int max_digits)
{
    unsigned int length = 0;
    unsigned char ch;

    while (1)
    {
        ch = bios_getchar();

        if (ch == '\r' || ch == '\n')
        {
            buffer[length] = '\0';
            gmu_newline();
            return;
        }

        if ((ch == 8 || ch == 127) && length > 0)
        {
            length--;
            buffer[length] = '\0';

            bios_putchar(8);
            bios_putchar(' ');
            bios_putchar(8);
            continue;
        }

        if (ch >= '0' && ch <= '9' && length < max_digits)
        {
            buffer[length] = (char)ch;
            length++;
            buffer[length] = '\0';

            bios_putchar(ch);
        }
    }
}

/* Returns 1 when the two decimal digits form a number divisible by 4. */
static int pair_divisible_by_4(char tens, char ones)
{
    if (tens == '0' || tens == '2' || tens == '4' ||
        tens == '6' || tens == '8')
    {
        return ones == '0' || ones == '4' || ones == '8';
    }

    if (tens == '1' || tens == '3' || tens == '5' ||
        tens == '7' || tens == '9')
    {
        return ones == '2' || ones == '6';
    }

    return 0;
}

/*
 * Leap-year test using decimal digits.
 *
 * For a normal year, the last two digits determine divisibility by 4.
 * For a century year ending in 00, the two digits immediately before
 * 00 determine divisibility by 400.
 */
static int is_leap_year_text(const char *text)
{
    unsigned int length = 0;

    while (text[length] != '\0')
        length++;

    if (length == 0)
        return 0;

    /* One-digit years: 0, 4, 8 */
    if (length == 1)
    {
        return text[0] == '0' ||
               text[0] == '4' ||
               text[0] == '8';
    }

    /* Normal year: use last two digits. */
    if (text[length - 1] != '0' || text[length - 2] != '0')
    {
        return pair_divisible_by_4(
            text[length - 2],
            text[length - 1]
        );
    }

    /* 100, 200, ..., 900 etc. */
    if (length == 3)
    {
        return text[0] == '0' ||
               text[0] == '4' ||
               text[0] == '8';
    }

    /* Year 00 -> treat as divisible by 400. */
    if (length == 2)
        return 1;

    /* For ...00, check the two digits immediately before 00. */
    return pair_divisible_by_4(
        text[length - 4],
        text[length - 3]
    );
}

__attribute__((used, noinline))
void gmu_main(void)
{
    char year_text[10];

    gmu_clear();

    gmu_print("========================================");
    gmu_newline();
    gmu_print("       RUTHWIN OS - LEAP YEAR");
    gmu_newline();
    gmu_print("       Interactive C Application");
    gmu_newline();
    gmu_print("========================================");
    gmu_newline();
    gmu_newline();

    gmu_print("Enter any year: ");
    read_year(year_text, 9);

    gmu_print("Year entered : ");
    gmu_print(year_text);
    gmu_newline();

    gmu_print("Result       : ");

    if (is_leap_year_text(year_text))
        gmu_print("LEAP YEAR");
    else
        gmu_print("NOT A LEAP YEAR");

    gmu_newline();
    gmu_newline();

    gmu_print("Press any key to return...");
    gmu_newline();

    (void)gmu_wait_key();
}

GMU_C_ENTRY(gmu_main)