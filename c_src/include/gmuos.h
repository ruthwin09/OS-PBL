/*
 * GMU OS - small C interface for the MikeOS 4.7.0 execution environment
 *
 * GMU modifications: 2026, GM University, Davanagere.
 * Base OS: MikeOS 4.7.0.
 *
 * Week 6:
 * Extend the C interface with existing MikeOS API services for
 * API version, current time and current date.
 */
#ifndef GMUOS_H
#define GMUOS_H

typedef unsigned char  gmu_u8;
typedef unsigned short gmu_u16;
typedef unsigned int   gmu_u32;

/* MikeOS API vector offsets (API v18). */
#define GMU_OS_PRINT_STRING   0x0003u
#define GMU_OS_CLEAR_SCREEN   0x0009u
#define GMU_OS_PRINT_NEWLINE  0x000Fu
#define GMU_OS_WAIT_FOR_KEY   0x0012u
#define GMU_OS_GET_TIME_STR   0x0054u
#define GMU_OS_GET_API_VER    0x0057u
#define GMU_OS_GET_DATE_STR   0x005Du
#define GMU_OS_GET_FILE_LIST  0x0042u

/* Convert a linked C pointer to its 16-bit program offset. */
static inline gmu_u16 gmu_offset(const void *p)
{
    return (gmu_u16)((gmu_u32)p & 0xFFFFu);
}

/* C wrapper -> API 0x0003 -> os_print_string */
static inline void gmu_print(const char *text)
{
    gmu_u16 off = gmu_offset(text);

    __asm__ volatile (
        "movw %0, %%si\n\t"
        "movw $0x0003, %%bx\n\t"
        "callw *%%bx"
        :
        : "rm" (off)
        : "ax", "bx", "cx", "dx", "si", "di", "cc", "memory"
    );
}

/* C wrapper -> API 0x000F -> os_print_newline */
static inline void gmu_newline(void)
{
    __asm__ volatile (
        "movw $0x000f, %%bx\n\t"
        "callw *%%bx"
        :
        :
        : "ax", "bx", "cx", "dx", "si", "di", "cc", "memory"
    );
}

/* C wrapper -> API 0x0009 -> os_clear_screen */
static inline void gmu_clear(void)
{
    __asm__ volatile (
        "movw $0x0009, %%bx\n\t"
        "callw *%%bx"
        :
        :
        : "ax", "bx", "cx", "dx", "si", "di", "cc", "memory"
    );
}

/*
 * C wrapper -> API 0x0054 -> os_get_time_string
 *
 * The OS expects BX = destination buffer.
 * Example format: HH:MM
 */
static inline void gmu_get_time_string(char *buffer)
{
    gmu_u16 off = gmu_offset(buffer);

    __asm__ volatile (
        "movw %0, %%bx\n\t"
        "movw $0x0054, %%dx\n\t"
        "callw *%%dx"
        :
        : "rm" (off)
        : "ax", "bx", "cx", "dx", "si", "di", "cc", "memory"
    );
}

/*
 * C wrapper -> API 0x0057 -> os_get_api_version
 *
 * The OS returns the API version in AL.
 */
static inline gmu_u8 gmu_get_api_version(void)
{
    gmu_u16 ax;

    __asm__ volatile (
        "movw $0x0057, %%bx\n\t"
        "callw *%%bx"
        : "=a" (ax)
        :
        : "bx", "cx", "dx", "si", "di", "cc", "memory"
    );

    return (gmu_u8)(ax & 0x00FFu);
}

/*
 * C wrapper -> API 0x005D -> os_get_date_string
 *
 * The OS expects BX = destination buffer.
 * Example format: MM/DD/YYYY
 */
static inline void gmu_get_date_string(char *buffer)
{
    gmu_u16 off = gmu_offset(buffer);

    __asm__ volatile (
        "movw %0, %%bx\n\t"
        "movw $0x005d, %%dx\n\t"
        "callw *%%dx"
        :
        : "rm" (off)
        : "ax", "bx", "cx", "dx", "si", "di", "cc", "memory"
    );
}

/*
 * C wrapper -> API 0x0042 -> os_get_file_list
 *
 * Input: AX = 16-bit offset of a destination buffer in the program segment.
 * MikeOS 4.7.0 writes a comma-separated list of 8.3 filenames and internally
 * initializes/uses a 1024-byte buffer; callers must provide at least 1024 bytes.
 * Carry flag is set on a disk-directory read error. Returns 0 on success,
 * nonzero on error. This wrapper exposes the existing kernel service; it
 * does not add or change the kernel vector table.
 */
static inline gmu_u8 gmu_get_file_list(char *buffer)
{
    gmu_u16 offset = gmu_offset(buffer);
    gmu_u16 ax_value = offset;
    gmu_u8 error;

    __asm__ volatile (
        "movw $0x0042, %%bx\n\t"
        "callw *%%bx\n\t"
        "setc %1"
        : "+a" (ax_value), "=m" (error)
        :
        : "bx", "cx", "dx", "si", "di", "cc", "memory"
    );

    return error;
}

/* C wrapper -> API 0x0012 -> os_wait_for_key */
static inline gmu_u16 gmu_wait_key(void)
{
    gmu_u16 key;

    __asm__ volatile (
        "movw $0x0012, %%bx\n\t"
        "callw *%%bx"
        : "=a" (key)
        :
        : "bx", "cx", "dx", "si", "di", "cc", "memory"
    );

    return key;
}

/*
 * C program entry helper.
 * Programs are loaded at offset 0x8000.
 */
#define GMU_C_ENTRY(main_function) \
    __attribute__((naked, section(".text.start"), used)) \
    void _start(void) { \
        __asm__ volatile ( \
            "movw %ss, %cx\n\t" \
            "movw %sp, %dx\n\t" \
            "movw %ds, %ax\n\t" \
            "movw %ax, %ss\n\t" \
            "movl $0x0000fff0, %esp\n\t" \
            "calll " #main_function "\n\t" \
            "movw %cx, %ss\n\t" \
            "movw %dx, %sp\n\t" \
            "retw\n\t" \
        ); \
    }

#endif /* GMUOS_H */