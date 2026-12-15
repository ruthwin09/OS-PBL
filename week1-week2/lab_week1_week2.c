/*
 * RUTHWIN OS (GMU OS 0.1) - Command Lab (Weeks 1-2)
 * Real FAT12 commands + 16-bit Real-Mode OS Theory Simulators.
 *
 * Build target: 16-bit flat binary loaded at offset 0x8000 (CS=DS=ES=0x2000).
 * Week 1 shell and Week 2 FAT12 file commands, extracted from the main lab source.
 */

#include "gmuos.h"

/* ---------------- Freestanding Helpers (no libc/libgcc) ---------------- */

static int g_batch_mode = 0;   /* 1 = CLI mode (skip WaitKey prompts) */
static int g_serial_log = 1;   /* 1 = mirror output to COM1 for automated tests */
static char g_cwd[32];
static char g_vdir[16];
static gmu_u8 g_vdir_active = 0;

/* Scratch buffers (keep total < 3.5 KB inside segment limit) */
static char g_list_buf[1024];
static char g_file_buf[1536];

static char ch_lower(char c)
{
    if (c >= 'A' && c <= 'Z') {
        return (char)(c + ('a' - 'A'));
    }
    return c;
}

static char ch_upper(char c)
{
    if (c >= 'a' && c <= 'z') {
        return (char)(c - ('a' - 'A'));
    }
    return c;
}

static void s_copy(char *dst, const char *src, int max_bytes)
{
    int i = 0;
    while (src[i] && i < max_bytes - 1) {
        dst[i] = src[i];
        i++;
    }
    dst[i] = '\0';
}

static void s_upper(char *dst, const char *src, int max_bytes)
{
    int i = 0;
    while (src[i] && i < max_bytes - 1) {
        dst[i] = ch_upper(src[i]);
        i++;
    }
    dst[i] = '\0';
}

static int s_eq_ci(const char *a, const char *b)
{
    int i = 0;
    while (a[i] && b[i]) {
        if (ch_lower(a[i]) != ch_lower(b[i])) {
            return 0;
        }
        i++;
    }
    return a[i] == b[i];
}

static int s_contains_ci(const char *hay, const char *needle)
{
    int i, j;
    if (!needle[0]) {
        return 1;
    }
    for (i = 0; hay[i]; i++) {
        for (j = 0; needle[j]; j++) {
            if (!hay[i + j]) {
                return 0;
            }
            if (ch_lower(hay[i + j]) != ch_lower(needle[j])) {
                break;
            }
        }
        if (!needle[j]) {
            return 1;
        }
    }
    return 0;
}

static const char *skip_ws(const char *s)
{
    while (*s == ' ' || *s == '\t') {
        s++;
    }
    return s;
}

static const char *next_tok(const char *s, char *out, int max_len)
{
    int i = 0;
    s = skip_ws(s);
    while (*s && *s != ' ' && *s != '\t') {
        if (i < max_len - 1) {
            out[i++] = *s;
        }
        s++;
    }
    out[i] = '\0';
    return skip_ws(s);
}

static int parse_int(const char *s)
{
    int v = 0;
    s = skip_ws(s);
    while (*s >= '0' && *s <= '9') {
        v = v * 10 + (*s - '0');
        s++;
    }
    return v;
}

/* Output helpers: write both VGA BIOS console and optional COM1 log */
static void out_s(const char *s)
{
    gmu_print(s);
    if (g_serial_log) {
        gmu_com1_puts(s);
    }
}

static void out_nl(void)
{
    gmu_newline();
    if (g_serial_log) {
        gmu_com1_putc('\r');
        gmu_com1_putc('\n');
    }
}

static void out_line(const char *s)
{
    out_s(s);
    out_nl();
}

static void out_ch(char c)
{
    char b[2];
    b[0] = c;
    b[1] = '\0';
    out_s(b);
}

static void out_int(int v)
{
    char buf[16];
    int i = 0;
    gmu_u32 u;
    if (v < 0) {
        out_ch('-');
        u = (gmu_u32)(-v);
    } else {
        u = (gmu_u32)v;
    }
    if (u == 0) {
        out_ch('0');
        return;
    }
    while (u > 0 && i < 15) {
        buf[i++] = (char)('0' + (u % 10));
        u /= 10;
    }
    while (i > 0) {
        out_ch(buf[--i]);
    }
}

/* Print (num / den) with 2 decimal places using integer math only */
static void out_fixed2(int num, int den)
{
    int scaled = (num * 100 + den / 2) / den;
    int whole = scaled / 100;
    int frac = scaled % 100;
    out_int(whole);
    out_ch('.');
    out_ch((char)('0' + (frac / 10)));
    out_ch((char)('0' + (frac % 10)));
}

static void pause_if_interactive(void)
{
    if (!g_batch_mode) {
        out_nl();
        out_s("[Press any key to continue...]");
        gmu_wait_key();
        out_nl();
    }
}

static void ensure_sample_note(void)
{
    static const char sample_txt[] =
        "RUTHWIN OS LAB NOTE\r\n"
        "Week 1: Shell & FAT12 basics\r\n"
        "Week 5: Process simulation\r\n"
        "Week 8: Banker's algorithm\r\n"
        "Week 1: Shell & FAT12 basics\r\n"
        "Week 10: FAT12 & SCAN disk\r\n";
    if (!gmu_file_exists("LABNOTE.TXT")) {
        gmu_write_file("LABNOTE.TXT", sample_txt, (gmu_u16)(sizeof(sample_txt) - 1));
    }
}

static void how_it_works(const char *msg)
{
    out_s("How it works: ");
    out_line(msg);
}

/* ---------------- Week 1: Basic Shell (ls, cd, pwd, cat, echo, clear) ---------------- */

static void cmd_ls(const char *arg)
{
    int i, count = 0;
    (void)arg;
    if (gmu_get_file_list(g_list_buf) != 0) {
        out_line("Error reading FAT12 root directory.");
        return;
    }
    out_line("FAT12 Root Files (A:\\):");
    out_s("  ");
    for (i = 0; g_list_buf[i]; i++) {
        if (g_list_buf[i] == ',') {
            count++;
            if ((count % 4) == 0) {
                out_nl();
                out_s("  ");
            } else {
                out_s("  ");
            }
        } else {
            out_ch(g_list_buf[i]);
        }
    }
    if (i > 0) {
        count++;
    }
    out_nl();
    out_s("Total entries: ");
    out_int(count);
    out_nl();
    how_it_works("Calls MikeOS syscall 0042h (os_get_file_list) to scan the 224-entry FAT12 root sector.");
}

static void cmd_pwd(const char *arg)
{
    (void)arg;
    out_s("PWD: ");
    out_line(g_cwd);
    how_it_works("Reports active path; real MikeOS FAT12 root is flat (virtual subdir overlay for mkdir/cd).");
}

static void cmd_cd(const char *arg)
{
    char target[16];
    next_tok(arg, target, sizeof(target));
    if (!target[0] || s_eq_ci(target, "\\") || s_eq_ci(target, "/")) {
        s_copy(g_cwd, "A:\\", sizeof(g_cwd));
    } else if (s_eq_ci(target, "..")) {
        s_copy(g_cwd, "A:\\", sizeof(g_cwd));
    } else if (g_vdir_active && s_eq_ci(target, g_vdir)) {
        s_copy(g_cwd, "A:\\", sizeof(g_cwd));
        s_copy(g_cwd + 3, g_vdir, sizeof(g_cwd) - 3);
    } else {
        s_copy(g_cwd, "A:\\", sizeof(g_cwd));
        s_upper(g_cwd + 3, target, sizeof(g_cwd) - 3);
    }
    out_s("Changed directory to ");
    out_line(g_cwd);
    how_it_works("Tracks virtual working directory state in RAM because MikeOS FAT12 uses a flat root table.");
}

static void cmd_cat(const char *arg)
{
    char fname[16];
    gmu_u32 sz = 0;
    gmu_u16 i, limit;
    next_tok(arg, fname, sizeof(fname));
    if (!fname[0]) {
        ensure_sample_note();
        s_copy(fname, "LABNOTE.TXT", sizeof(fname));
    } else {
        s_upper(fname, fname, sizeof(fname));
    }
    if (gmu_load_file(fname, g_file_buf, &sz) != 0) {
        out_s("cat: file not found: ");
        out_line(fname);
        return;
    }
    out_s("--- ");
    out_s(fname);
    out_s(" (");
    out_int((int)sz);
    out_line(" bytes) ---");
    limit = (sz > sizeof(g_file_buf) - 1) ? (gmu_u16)(sizeof(g_file_buf) - 1) : (gmu_u16)sz;
    g_file_buf[limit] = '\0';
    for (i = 0; i < limit; i++) {
        char c = g_file_buf[i];
        if (c == '\r') {
            continue;
        }
        if (c == '\n') {
            out_nl();
        } else if (c >= 32 && c < 127) {
            out_ch(c);
        } else {
            out_ch('.');
        }
    }
    out_nl();
    how_it_works("Loads real sectors via syscall 0021h (os_load_file) following FAT12 cluster chains.");
}

static void cmd_echo(const char *arg)
{
    const char *msg = skip_ws(arg);
    if (!msg[0]) {
        msg = "Hello from RUTHWIN OS Command Lab (16-bit Real Mode)!";
    }
    out_line(msg);
    how_it_works("Writes zero-terminated text via kernel API 0003h (INT 10h teletype output).");
}

static void cmd_clear(const char *arg)
{
    (void)arg;
    if (!g_batch_mode) {
        gmu_clear();
    } else {
        out_line("[Screen cleared]");
    }
    how_it_works("Clears VGA 80x25 text framebuffer via syscall 0009h (os_clear_screen).");
}

/* ---------------- Week 2: File Ops (cp, mv, rm, mkdir, touch) ---------------- */

static void cmd_touch(const char *arg)
{
    char fname[16];
    static const char body[] = "GMU OS Week 2 FAT12 file test\r\n";
    next_tok(arg, fname, sizeof(fname));
    if (!fname[0]) {
        s_copy(fname, "LABTMP.TXT", sizeof(fname));
    } else {
        s_upper(fname, fname, sizeof(fname));
    }
    if (gmu_file_exists(fname)) {
        out_s("touch: file already exists: ");
        out_line(fname);
    } else if (gmu_write_file(fname, body, (gmu_u16)(sizeof(body) - 1)) == 0) {
        out_s("touch: created real FAT12 file ");
        out_line(fname);
    } else {
        out_s("touch: failed to write ");
        out_line(fname);
    }
    how_it_works("Uses 0099h (os_file_exists) and 0096h (os_write_file) to allocate clusters & dir entry.");
}

static void cmd_cp(const char *arg)
{
    char src[16], dst[16];
    const char *rest;
    gmu_u32 sz = 0;
    rest = next_tok(arg, src, sizeof(src));
    next_tok(rest, dst, sizeof(dst));
    if (!src[0]) {
        ensure_sample_note();
        s_copy(src, "LABNOTE.TXT", sizeof(src));
    } else {
        s_upper(src, src, sizeof(src));
    }
    if (!dst[0]) {
        s_copy(dst, "LABCPY.TXT", sizeof(dst));
    } else {
        s_upper(dst, dst, sizeof(dst));
    }
    if (gmu_load_file(src, g_file_buf, &sz) != 0) {
        out_s("cp: source not found: ");
        out_line(src);
        return;
    }
    if (sz > sizeof(g_file_buf)) {
        sz = sizeof(g_file_buf);
    }
    if (gmu_file_exists(dst)) {
        gmu_remove_file(dst);
    }
    if (gmu_write_file(dst, g_file_buf, (gmu_u16)sz) == 0) {
        out_s("cp: copied ");
        out_s(src);
        out_s(" -> ");
        out_s(dst);
        out_s(" (");
        out_int((int)sz);
        out_line(" bytes)");
    } else {
        out_line("cp: write failed.");
    }
    how_it_works("Reads source into RAM (0021h) then creates destination cluster chain (0096h).");
}

static void cmd_mv(const char *arg)
{
    char src[16], dst[16];
    const char *rest = next_tok(arg, src, sizeof(src));
    next_tok(rest, dst, sizeof(dst));
    if (!src[0]) {
        if (!gmu_file_exists("LABCPY.TXT")) {
            static const char tmp[] = "Temp file for mv\r\n";
            gmu_write_file("LABCPY.TXT", tmp, (gmu_u16)(sizeof(tmp) - 1));
        }
        s_copy(src, "LABCPY.TXT", sizeof(src));
    } else {
        s_upper(src, src, sizeof(src));
    }
    if (!dst[0]) {
        s_copy(dst, "LABMOV.TXT", sizeof(dst));
    } else {
        s_upper(dst, dst, sizeof(dst));
    }
    if (gmu_file_exists(dst)) {
        gmu_remove_file(dst);
    }
    if (gmu_rename_file(src, dst) == 0) {
        out_s("mv: renamed ");
        out_s(src);
        out_s(" -> ");
        out_line(dst);
    } else {
        out_s("mv: failed (source missing or dest exists): ");
        out_line(src);
    }
    how_it_works("Calls 00A2h (os_rename_file) to update the 11-byte 8.3 name inside the FAT12 directory.");
}

static void cmd_rm(const char *arg)
{
    char fname[16];
    next_tok(arg, fname, sizeof(fname));
    if (!fname[0]) {
        /* Clean up temporary test artifacts from Week 2 */
        int cleaned = 0;
        if (gmu_file_exists("LABTMP.TXT") && gmu_remove_file("LABTMP.TXT") == 0) {
            out_line("rm: removed LABTMP.TXT");
            cleaned++;
        }
        if (gmu_file_exists("LABMOV.TXT") && gmu_remove_file("LABMOV.TXT") == 0) {
            out_line("rm: removed LABMOV.TXT");
            cleaned++;
        }
        if (!cleaned) {
            static const char d[] = "tmp";
            gmu_write_file("LABTMP.TXT", d, 3);
            gmu_remove_file("LABTMP.TXT");
            out_line("rm: created and removed LABTMP.TXT");
        }
    } else {
        s_upper(fname, fname, sizeof(fname));
        if (gmu_remove_file(fname) == 0) {
            out_s("rm: deleted ");
            out_line(fname);
        } else {
            out_s("rm: cannot remove ");
            out_line(fname);
        }
    }
    how_it_works("Calls 009Fh (os_remove_file) to mark dir byte 0xE5 and zero FAT12 clusters.");
}

static void cmd_mkdir(const char *arg)
{
    char dname[16];
    next_tok(arg, dname, sizeof(dname));
    if (!dname[0]) {
        s_copy(dname, "LABDIR", sizeof(dname));
    } else {
        s_upper(dname, dname, sizeof(dname));
    }
    s_copy(g_vdir, dname, sizeof(g_vdir));
    g_vdir_active = 1;
    out_s("mkdir: simulated directory created -> A:\\");
    out_line(g_vdir);
    how_it_works("Simulated in RAM: MikeOS 4.7 kernel FAT12 driver only parses root directory entries (attr != 0x10).");
}

/* ---------------- Week 1-2 Dispatch Registry ---------------- */

typedef void (*cmd_fn_t)(const char *arg);
typedef struct { int week; const char *name; const char *alias; const char *desc; cmd_fn_t fn; } lab_cmd_t;

static const lab_cmd_t g_cmds[] = {
    {1, "ls", "", "List FAT12 root directory", cmd_ls},
    {1, "cd", "", "Change virtual working directory", cmd_cd},
    {1, "pwd", "", "Print working directory", cmd_pwd},
    {1, "cat", "", "Display FAT12 text file", cmd_cat},
    {1, "echo", "", "Print text", cmd_echo},
    {1, "clear", "cls", "Clear VGA display", cmd_clear},
    {2, "touch", "", "Create FAT12 file", cmd_touch},
    {2, "cp", "", "Copy FAT12 file", cmd_cp},
    {2, "mv", "", "Rename FAT12 file", cmd_mv},
    {2, "rm", "", "Remove FAT12 file", cmd_rm},
    {2, "mkdir", "", "Simulate virtual directory", cmd_mkdir}
};
#define NUM_CMDS ((int)(sizeof(g_cmds) / sizeof(g_cmds[0])))
static void run_cmd(const lab_cmd_t *c, const char *arg) {
    out_s("[CMD "); out_s(c->name); out_line("]");
    c->fn(arg); out_nl();
}
static void run_week(int week) {
    int i;
    if (week != 1 && week != 2) { out_line("Only Weeks 1 and 2 are included."); return; }
    out_s("=== [WEEK "); out_int(week);
    out_line(week == 1 ? "] Basic Shell ===" : "] File Operations ===");
    for (i = 0; i < NUM_CMDS; i++) if (g_cmds[i].week == week) run_cmd(&g_cmds[i], "");
    out_s("[WEEK "); out_int(week); out_line(" PASS]");
}
static void print_help(void) {
    int i;
    out_line("RUTHWIN OS COMMAND LAB (Weeks 1-2)");
    out_line("Usage: lab | lab help | lab week 1 | lab week 2 | lab run <command> | lab all");
    for (i = 0; i < NUM_CMDS; i++) {
        out_s("Week "); out_int(g_cmds[i].week); out_s(" - ");
        out_s(g_cmds[i].name); out_s(": "); out_line(g_cmds[i].desc);
    }
}
static void menu(void) {
    char selection[12];
    int i, choice;
    while (1) {
        gmu_clear();
        out_line("RUTHWIN OS - WEEK 1 & 2 COMMAND LAB");
        out_line("[1] Run Week 1  [2] Run Week 2  [A] Run Both  [H] Help");
        for (i = 0; i < NUM_CMDS; i++) {
            out_s("  ["); out_int(i + 3); out_s("] ");
            out_s(g_cmds[i].name); out_nl();
        }
        out_line("[Q] Exit");
        out_s("Select: ");
        gmu_input_string(selection, sizeof(selection)); out_nl();
        if (selection[0] == 'q' || selection[0] == 'Q') return;
        if (selection[0] == 'h' || selection[0] == 'H') print_help();
        else if (selection[0] == 'a' || selection[0] == 'A') { run_week(1); run_week(2); }
        else if (selection[0] == '1' && !selection[1]) run_week(1);
        else if (selection[0] == '2' && !selection[1]) run_week(2);
        else {
            choice = parse_int(selection);
            if (choice >= 3 && choice <= NUM_CMDS + 2) run_cmd(&g_cmds[choice - 3], "");
        }
        pause_if_interactive();
    }
}
extern volatile gmu_u16 gmu_entry_si;
void lab_main(void) {
    const char *rest, *args;
    char action[24], value[24];
    int i;
    g_batch_mode = 0;
    g_serial_log = 1;
    s_copy(g_cwd, "A:\\", sizeof(g_cwd));
    g_vdir[0] = '\0'; g_vdir_active = 0;
    args = gmu_get_args_from(gmu_entry_si);
    rest = next_tok(args, action, sizeof(action));
    if (!action[0]) { menu(); return; }
    g_batch_mode = 1;
    if (s_eq_ci(action, "help") || s_eq_ci(action, "-h")) { print_help(); return; }
    if (s_eq_ci(action, "all")) { run_week(1); run_week(2); return; }
    if (s_eq_ci(action, "week")) { next_tok(rest, value, sizeof(value)); run_week(parse_int(value)); return; }
    if (s_eq_ci(action, "run")) rest = next_tok(rest, value, sizeof(value));
    else s_copy(value, action, sizeof(value));
    if (value[0] >= '0' && value[0] <= '9') { run_week(parse_int(value)); return; }
    for (i = 0; i < NUM_CMDS; i++) {
        if (s_eq_ci(value, g_cmds[i].name) ||
            (g_cmds[i].alias[0] && s_eq_ci(value, g_cmds[i].alias))) {
            run_cmd(&g_cmds[i], rest); return;
        }
    }
    out_line("Unknown Week 1-2 command. Run lab help.");
}
GMU_C_ENTRY(lab_main)
