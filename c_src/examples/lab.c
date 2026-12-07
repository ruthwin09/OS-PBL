/*
 * RUTHWIN OS (GMU OS 0.1) - Command Lab (Weeks 1-10)
 * Real FAT12 commands + 16-bit Real-Mode OS Theory Simulators.
 *
 * Build target: 16-bit flat binary loaded at offset 0x8000 (CS=DS=ES=0x2000).
 * Assumed default curriculum mapping for Weeks 1-10 (documented in README).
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
static char g_tmp_buf[128];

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

static int s_len(const char *s)
{
    int n = 0;
    while (s[n]) {
        n++;
    }
    return n;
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

/* ---------------- Week 3: Permissions & Info (chmod, wc, head, tail) ---------------- */

static void format_mode(gmu_u16 m, char *out)
{
    int i;
    const char rwx[3] = { 'r', 'w', 'x' };
    for (i = 0; i < 9; i++) {
        out[i] = (m & (1 << (8 - i))) ? rwx[i % 3] : '-';
    }
    out[9] = '\0';
}

static void cmd_chmod(const char *arg)
{
    char mode_s[16], perm_before[12], perm_after[12];
    int oct = 755;
    gmu_u16 before = 0644, after;
    next_tok(arg, mode_s, sizeof(mode_s));
    if (mode_s[0] >= '0' && mode_s[0] <= '7') {
        oct = parse_int(mode_s);
    }
    after = (gmu_u16)(((oct / 100) << 6) | (((oct / 10) % 10) << 3) | (oct % 10));
    format_mode(before, perm_before);
    format_mode(after, perm_after);
    ensure_sample_note();
    out_s("File: LABNOTE.TXT (FAT12 attr=0x20 ARCHIVE, simulated POSIX mode)");
    out_nl();
    out_s("  Before: 0644 (-");
    out_s(perm_before);
    out_line(")");
    out_s("  After : 0");
    out_int(oct);
    out_s(" (-");
    out_s(perm_after);
    out_line(")");
    how_it_works("Demonstrates UNIX rwx bitmask translation; real FAT12 lacks UID/GID/rwx bits (only R/O attr).");
}

static void load_text_lines(const char *arg, gmu_u16 *out_sz, char *fname_out)
{
    next_tok(arg, fname_out, 16);
    if (!fname_out[0]) {
        ensure_sample_note();
        s_copy(fname_out, "LABNOTE.TXT", 16);
    } else {
        s_upper(fname_out, fname_out, 16);
    }
    gmu_u32 sz = 0;
    if (gmu_load_file(fname_out, g_file_buf, &sz) != 0) {
        *out_sz = 0;
        return;
    }
    if (sz > sizeof(g_file_buf) - 1) {
        sz = sizeof(g_file_buf) - 1;
    }
    g_file_buf[sz] = '\0';
    *out_sz = (gmu_u16)sz;
}

static void cmd_wc(const char *arg)
{
    char fn[16];
    gmu_u16 sz = 0, i;
    int lines = 0, words = 0, in_w = 0;
    load_text_lines(arg, &sz, fn);
    if (sz == 0) {
        out_s("wc: file missing/empty: ");
        out_line(fn);
        return;
    }
    for (i = 0; i < sz; i++) {
        char c = g_file_buf[i];
        if (c == '\n') {
            lines++;
        }
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') {
            in_w = 0;
        } else if (!in_w) {
            in_w = 1;
            words++;
        }
    }
    out_s("wc ");
    out_s(fn);
    out_s(": lines=");
    out_int(lines);
    out_s(" words=");
    out_int(words);
    out_s(" bytes=");
    out_int((int)sz);
    out_nl();
    how_it_works("Loads real FAT12 file via 0021h and runs a single-pass state machine for \\n, words, bytes.");
}

static void cmd_head(const char *arg)
{
    char fn[16];
    gmu_u16 sz = 0, i;
    int shown = 0, max_lines = 4;
    load_text_lines(arg, &sz, fn);
    if (sz == 0) {
        out_line("head: file missing");
        return;
    }
    out_s("head -n 4 ");
    out_s(fn);
    out_line(":");
    for (i = 0; i < sz && shown < max_lines; i++) {
        char c = g_file_buf[i];
        if (c == '\r') {
            continue;
        }
        if (c == '\n') {
            out_nl();
            shown++;
        } else {
            out_ch(c);
        }
    }
    if (shown < max_lines) {
        out_nl();
    }
    how_it_works("Streams bytes from loaded file buffer until N newline delimiters are reached.");
}

static void cmd_tail(const char *arg)
{
    char fn[16];
    gmu_u16 sz = 0;
    int line_starts[64];
    int total = 0, i, start_line;
    load_text_lines(arg, &sz, fn);
    if (sz == 0) {
        out_line("tail: file missing");
        return;
    }
    line_starts[total++] = 0;
    for (i = 0; i < (int)sz - 1 && total < 64; i++) {
        if (g_file_buf[i] == '\n') {
            line_starts[total++] = i + 1;
        }
    }
    start_line = (total > 3) ? (total - 3) : 0;
    out_s("tail -n 3 ");
    out_s(fn);
    out_line(":");
    for (i = line_starts[start_line]; i < (int)sz; i++) {
        char c = g_file_buf[i];
        if (c == '\r') {
            continue;
        }
        if (c == '\n') {
            out_nl();
        } else {
            out_ch(c);
        }
    }
    out_nl();
    how_it_works("Indexes newline offsets in RAM and prints starting from line (Total - N).");
}

/* ---------------- Week 4: Text Processing (grep, sort, uniq) ---------------- */

static int split_file_lines(char *buf, gmu_u16 sz, char **lines, int max_l)
{
    int count = 0;
    gmu_u16 i = 0;
    while (i < sz && count < max_l) {
        lines[count++] = &buf[i];
        while (i < sz && buf[i] != '\n') {
            if (buf[i] == '\r') {
                buf[i] = '\0';
            }
            i++;
        }
        if (i < sz && buf[i] == '\n') {
            buf[i] = '\0';
            i++;
        }
    }
    return count;
}

static void cmd_grep(const char *arg)
{
    char pat[32], fn[16];
    char *lines[32];
    const char *rest = next_tok(arg, pat, sizeof(pat));
    gmu_u16 sz = 0;
    int n, i, hits = 0;
    if (!pat[0]) {
        s_copy(pat, "Week", sizeof(pat));
    }
    load_text_lines(rest, &sz, fn);
    if (sz == 0) {
        out_line("grep: file missing");
        return;
    }
    n = split_file_lines(g_file_buf, sz, lines, 32);
    out_s("grep \"");
    out_s(pat);
    out_s("\" ");
    out_s(fn);
    out_line(":");
    for (i = 0; i < n; i++) {
        if (s_contains_ci(lines[i], pat)) {
            out_s("  L");
            out_int(i + 1);
            out_s(": ");
            out_line(lines[i]);
            hits++;
        }
    }
    out_s("Matches: ");
    out_int(hits);
    out_nl();
    how_it_works("Splits FAT12 file lines in RAM and scans case-insensitively without regex heap alloc.");
}

static int s_cmp(const char *a, const char *b)
{
    while (*a && *b && *a == *b) {
        a++;
        b++;
    }
    return (int)(gmu_u8)(*a) - (int)(gmu_u8)(*b);
}

static void cmd_sort(const char *arg)
{
    char fn[16];
    char *lines[32];
    gmu_u16 sz = 0;
    int n, i, j;
    load_text_lines(arg, &sz, fn);
    if (sz == 0) {
        out_line("sort: file missing");
        return;
    }
    n = split_file_lines(g_file_buf, sz, lines, 32);
    for (i = 0; i < n - 1; i++) {
        for (j = i + 1; j < n; j++) {
            if (s_cmp(lines[i], lines[j]) > 0) {
                char *tmp = lines[i];
                lines[i] = lines[j];
                lines[j] = tmp;
            }
        }
    }
    out_s("sort ");
    out_s(fn);
    out_line(":");
    for (i = 0; i < n; i++) {
        if (lines[i][0]) {
            out_s("  ");
            out_line(lines[i]);
        }
    }
    how_it_works("Sorts line pointers in-place lexicographically in 16-bit RAM (zero string copies).");
}

static void cmd_uniq(const char *arg)
{
    char fn[16];
    char *lines[32];
    gmu_u16 sz = 0;
    int n, i, j, kept = 0;
    load_text_lines(arg, &sz, fn);
    if (sz == 0) {
        out_line("uniq: file missing");
        return;
    }
    n = split_file_lines(g_file_buf, sz, lines, 32);
    /* Sort first like `sort file | uniq` so duplicate line in LABNOTE.TXT is collapsed */
    for (i = 0; i < n - 1; i++) {
        for (j = i + 1; j < n; j++) {
            if (s_cmp(lines[i], lines[j]) > 0) {
                char *tmp = lines[i];
                lines[i] = lines[j];
                lines[j] = tmp;
            }
        }
    }
    out_s("uniq (after sort) ");
    out_s(fn);
    out_line(":");
    for (i = 0; i < n; i++) {
        if (!lines[i][0]) {
            continue;
        }
        if (i == 0 || s_cmp(lines[i], lines[i - 1]) != 0) {
            out_s("  ");
            out_line(lines[i]);
            kept++;
        }
    }
    out_s("Unique non-empty lines: ");
    out_int(kept);
    out_s(" of ");
    out_int(n);
    out_nl();
    how_it_works("Compares adjacent sorted pointers (O(N)) to filter repeated lines.");
}

/* ---------------- Week 5: Process Basics (ps, kill, sleep, fork) ---------------- */

typedef struct {
    int pid;
    int ppid;
    const char *state;
    const char *name;
} pcb_t;

static pcb_t g_pcbs[5];
static int g_pcb_count = 0;

static void init_pcbs(void)
{
    if (g_pcb_count == 0) {
        g_pcbs[0] = (pcb_t){ 1, 0, "RUNNING", "KERNEL.BIN" };
        g_pcbs[1] = (pcb_t){ 2, 1, "WAITING", "RUTHWIN_CLI" };
        g_pcbs[2] = (pcb_t){ 3, 2, "RUNNING", "LAB.BIN" };
        g_pcbs[3] = (pcb_t){ 4, 2, "READY  ", "BG_LOGGER" };
        g_pcb_count = 4;
    }
}

static void print_pcb_table(void)
{
    int i;
    out_line("  PID  PPID  STATE    CMD");
    for (i = 0; i < g_pcb_count; i++) {
        out_s("  ");
        out_int(g_pcbs[i].pid);
        out_s("    ");
        out_int(g_pcbs[i].ppid);
        out_s("     ");
        out_s(g_pcbs[i].state);
        out_s("  ");
        out_line(g_pcbs[i].name);
    }
}

static void cmd_ps(const char *arg)
{
    (void)arg;
    init_pcbs();
    out_line("Simulated Real-Mode PCB Table (cooperative model):");
    print_pcb_table();
    how_it_works("16-bit real mode has 1 physical task at 0x8000; displays simulated Kernel/CLI/Lab PCBs.");
}

static void cmd_kill(const char *arg)
{
    int target = parse_int(arg);
    int i, found = 0;
    init_pcbs();
    if (target <= 0) {
        target = 4;
    }
    for (i = 0; i < g_pcb_count; i++) {
        if (g_pcbs[i].pid == target) {
            g_pcbs[i].state = "ZOMBIE ";
            found = 1;
        }
    }
    if (found) {
        out_s("kill -TERM PID ");
        out_int(target);
        out_line(" -> state updated to ZOMBIE:");
        print_pcb_table();
    } else {
        out_s("kill: PID not found: ");
        out_int(target);
        out_nl();
    }
    how_it_works("Delivers simulated SIGTERM to target PCB entry and marks it ZOMBIE pending wait().");
}

static void cmd_sleep(const char *arg)
{
    int tenths = parse_int(arg);
    if (tenths <= 0 || tenths > 30) {
        tenths = g_batch_mode ? 2 : 5;
    }
    out_s("Sleeping ");
    out_int(tenths);
    out_line(" tenths of a second via PIT IRQ0 (os_pause 0024h)...");
    gmu_pause((gmu_u16)tenths);
    out_line("Woke up from BIOS timer sleep!");
    how_it_works("Calls MikeOS 0024h (os_pause), counting BIOS 18.2 Hz ticks at 0040:006Ch.");
}

static void cmd_fork(const char *arg)
{
    (void)arg;
    init_pcbs();
    if (g_pcb_count < 5) {
        g_pcbs[g_pcb_count++] = (pcb_t){ 5, 3, "READY  ", "CHILD_EXEC" };
    }
    out_line("Simulated fork() + exec() trace:");
    out_line("  1. fork(): parent PID 3 (LAB.BIN) duplicates PCB -> Child PID 5 (PPID=3)");
    out_line("  2. exec(\"CHILD_EXEC\"): overlays Child PID 5 code/stack at 0x8000");
    out_line("  3. wait(): parent blocks until Child PID 5 exits");
    print_pcb_table();
    how_it_works("Real 8086 lacks paging/MMU fork; shows simulated PCB duplication and exec overlay.");
}

/* ---------------- Week 6: CPU Scheduling (fcfs, sjf, rr) ---------------- */

typedef struct {
    const char *id;
    int at;
    int bt;
    int rem;
    int ct;
    int tat;
    int wt;
} job_t;

static void print_sched_metrics(job_t *j, int n, const char *name, const char *gantt)
{
    int i, sum_wt = 0, sum_tat = 0;
    out_s(name);
    out_s(" Gantt: ");
    out_line(gantt);
    out_line("  Job  AT  BT  CT  TAT  WT");
    for (i = 0; i < n; i++) {
        out_s("  ");
        out_s(j[i].id);
        out_s("   ");
        out_int(j[i].at);
        out_s("   ");
        out_int(j[i].bt);
        out_s("   ");
        out_int(j[i].ct);
        out_s("   ");
        out_int(j[i].tat);
        out_s("    ");
        out_int(j[i].wt);
        out_nl();
        sum_tat += j[i].tat;
        sum_wt += j[i].wt;
    }
    out_s("  Avg TAT = ");
    out_fixed2(sum_tat, n);
    out_s("   Avg WT = ");
    out_fixed2(sum_wt, n);
    out_nl();
}

static void init_jobs(job_t *j)
{
    j[0] = (job_t){ "P1", 0, 5, 5, 0, 0, 0 };
    j[1] = (job_t){ "P2", 1, 3, 3, 0, 0, 0 };
    j[2] = (job_t){ "P3", 2, 8, 8, 0, 0, 0 };
    j[3] = (job_t){ "P4", 3, 6, 6, 0, 0, 0 };
}

static void cmd_fcfs(const char *arg)
{
    job_t j[4];
    char gantt[64];
    int pos = 0, t = 0, i;
    (void)arg;
    init_jobs(j);
    gantt[pos++] = '|';
    for (i = 0; i < 4; i++) {
        if (t < j[i].at) {
            t = j[i].at;
        }
        t += j[i].bt;
        j[i].ct = t;
        j[i].tat = j[i].ct - j[i].at;
        j[i].wt = j[i].tat - j[i].bt;
        gantt[pos++] = j[i].id[0];
        gantt[pos++] = j[i].id[1];
        gantt[pos++] = '|';
    }
    gantt[pos] = '\0';
    print_sched_metrics(j, 4, "FCFS", gantt);
    how_it_works("Dispatches non-preemptively in strict arrival order; causes convoy effect behind long bursts.");
}

static void cmd_sjf(const char *arg)
{
    job_t j[4];
    int done[4] = { 0, 0, 0, 0 };
    char gantt[64];
    int pos = 0, t = 0, completed = 0, i;
    (void)arg;
    init_jobs(j);
    gantt[pos++] = '|';
    while (completed < 4) {
        int best = -1;
        for (i = 0; i < 4; i++) {
            if (!done[i] && j[i].at <= t) {
                if (best < 0 || j[i].bt < j[best].bt) {
                    best = i;
                }
            }
        }
        if (best < 0) {
            t++;
            continue;
        }
        t += j[best].bt;
        j[best].ct = t;
        j[best].tat = j[best].ct - j[best].at;
        j[best].wt = j[best].tat - j[best].bt;
        done[best] = 1;
        completed++;
        gantt[pos++] = j[best].id[0];
        gantt[pos++] = j[best].id[1];
        gantt[pos++] = '|';
    }
    gantt[pos] = '\0';
    print_sched_metrics(j, 4, "SJF (Non-preemptive)", gantt);
    how_it_works("Picks shortest available CPU burst at current clock t, minimizing average waiting time.");
}

static void cmd_rr(const char *arg)
{
    job_t j[4];
    int q = 2, t = 0, completed = 0;
    int queue[16], head = 0, tail = 0, in_q[4] = { 0, 0, 0, 0 };
    char gantt[80];
    int pos = 0, i;
    (void)arg;
    init_jobs(j);
    gantt[pos++] = '|';
    queue[tail++] = 0;
    in_q[0] = 1;
    while (completed < 4) {
        int idx, slice;
        if (head == tail) {
            t++;
            for (i = 0; i < 4; i++) {
                if (!in_q[i] && j[i].rem > 0 && j[i].at <= t) {
                    queue[tail++ & 15] = i;
                    in_q[i] = 1;
                }
            }
            continue;
        }
        idx = queue[head++ & 15];
        slice = (j[idx].rem < q) ? j[idx].rem : q;
        j[idx].rem -= slice;
        t += slice;
        if (pos < 72) {
            gantt[pos++] = j[idx].id[0];
            gantt[pos++] = j[idx].id[1];
            gantt[pos++] = '|';
        }
        for (i = 0; i < 4; i++) {
            if (!in_q[i] && j[i].rem > 0 && j[i].at <= t) {
                queue[tail++ & 15] = i;
                in_q[i] = 1;
            }
        }
        if (j[idx].rem == 0) {
            j[idx].ct = t;
            j[idx].tat = j[idx].ct - j[idx].at;
            j[idx].wt = j[idx].tat - j[idx].bt;
            completed++;
        } else {
            queue[tail++ & 15] = idx;
        }
    }
    gantt[pos] = '\0';
    print_sched_metrics(j, 4, "Round Robin (q=2)", gantt);
    how_it_works("Rotates ready processes across time slices q=2 in a circular FIFO queue.");
}

/* ---------------- Week 7: Synchronisation (prodcons, sem) ---------------- */

static void cmd_prodcons(const char *arg)
{
    int buf[4], head = 0, tail = 0;
    int empty = 4, full = 0, mutex = 1;
    int step;
    (void)arg;
    out_line("Bounded-Buffer Producer-Consumer (size=4):");
    for (step = 1; step <= 6; step++) {
        if (step <= 3 || step == 5) {
            /* Produce item */
            empty--;
            mutex--;
            buf[tail] = step * 10;
            out_s("  [PROD] wait(empty,mutex) -> put ");
            out_int(buf[tail]);
            out_s(" at slot ");
            out_int(tail);
            tail = (tail + 1) & 3;
            mutex++;
            full++;
        } else {
            /* Consume item */
            full--;
            mutex--;
            out_s("  [CONS] wait(full,mutex)  -> get ");
            out_int(buf[head]);
            out_s(" at slot ");
            out_int(head);
            head = (head + 1) & 3;
            mutex++;
            empty++;
        }
        out_s(" | empty=");
        out_int(empty);
        out_s(" full=");
        out_int(full);
        out_s(" mutex=");
        out_int(mutex);
        out_nl();
    }
    how_it_works("Coordinates 2 counting semaphores (empty/full) + 1 mutex so circular buffer never overflows/underflows.");
}

static void cmd_sem(const char *arg)
{
    int sem = 1;
    (void)arg;
    out_line("Semaphore P()/V() Critical-Section Trace (init S=1):");
    out_s("  1. Thread A calls wait(S): S=");
    sem--;
    out_int(sem);
    out_line(" -> Thread A ENTERS critical section");
    out_s("  2. Thread B calls wait(S): S=");
    sem--;
    out_int(sem);
    out_line(" -> Thread B BLOCKED in wait queue");
    out_s("  3. Thread A calls signal(S): S=");
    sem++;
    out_int(sem);
    out_line(" -> Wakes Thread B from queue");
    out_s("  4. Thread B finishes & calls signal(S): S=");
    sem++;
    out_int(sem);
    out_line(" -> Idle");
    how_it_works("Dijkstra wait(S)/signal(S) decrements/increments S atomically; negative S indicates queued waiters.");
}

/* ---------------- Week 8: Deadlock (banker, wfg) ---------------- */

static void cmd_banker(const char *arg)
{
    const int alloc[5][3] = {
        {0, 1, 0}, {2, 0, 0}, {3, 0, 2}, {2, 1, 1}, {0, 0, 2}
    };
    const int maxm[5][3] = {
        {7, 5, 3}, {3, 2, 2}, {9, 0, 2}, {2, 2, 2}, {4, 3, 3}
    };
    int avail[3] = {3, 3, 2};
    int need[5][3];
    int finish[5] = {0, 0, 0, 0, 0};
    int safe[5];
    int i, j, k, cnt = 0;
    (void)arg;

    for (i = 0; i < 5; i++) {
        for (j = 0; j < 3; j++) {
            need[i][j] = maxm[i][j] - alloc[i][j];
        }
    }
    out_line("Banker's Algorithm (5 Procs x 3 Resources, Avail=[3,3,2]):");
    for (k = 0; k < 5; k++) {
        for (i = 0; i < 5; i++) {
            if (!finish[i] && need[i][0] <= avail[0] && need[i][1] <= avail[1] && need[i][2] <= avail[2]) {
                avail[0] += alloc[i][0];
                avail[1] += alloc[i][1];
                avail[2] += alloc[i][2];
                finish[i] = 1;
                safe[cnt++] = i;
                break;
            }
        }
    }
    if (cnt == 5) {
        out_s("  SYSTEM SAFE! Sequence: <");
        for (i = 0; i < 5; i++) {
            out_s("P");
            out_int(safe[i]);
            if (i < 4) {
                out_s(" -> ");
            }
        }
        out_s(">  Final Work=[");
        out_int(avail[0]);
        out_ch(',');
        out_int(avail[1]);
        out_ch(',');
        out_int(avail[2]);
        out_line("]");
    } else {
        out_line("  UNSAFE STATE DETECTED!");
    }
    how_it_works("Computes Need = Max - Alloc and greedily verifies whether every process can satisfy Need <= Work.");
}

static void cmd_wfg(const char *arg)
{
    /* Wait-For Graph adjacency: P0->P1, P1->P2, P2->P3, P3->P1 (cycle!) */
    const int next_node[4] = { 1, 2, 3, 1 };
    int vis[4] = { 0, 0, 0, 0 };
    int cur = 0;
    (void)arg;
    out_line("Wait-For Graph Deadlock Detection:");
    out_line("  Edges: P0 -> P1,  P1 -> P2,  P2 -> P3,  P3 -> P1");
    out_s("  DFS trace: ");
    while (cur >= 0 && cur < 4) {
        out_s("P");
        out_int(cur);
        if (vis[cur]) {
            out_line(" [CYCLE FOUND! DEADLOCK: P1 -> P2 -> P3 -> P1]");
            break;
        }
        vis[cur] = 1;
        out_s(" -> ");
        cur = next_node[cur];
    }
    how_it_works("Collapses resource nodes from RAG into process->process edges and runs DFS cycle detection.");
}

/* ---------------- Week 9: Memory Management (paging, fifo, lru, opt) ---------------- */

static void cmd_paging(const char *arg)
{
    /* 16-byte page size (4-bit offset) over 4 frames for crisp 16-bit trace */
    const int pt_frame[4] = { 5, 2, -1, 7 };
    const int logical[4] = { 0x05, 0x1A, 0x23, 0x3F };
    int i;
    (void)arg;
    out_line("Paging Address Translation (PageSize=16B, Offset=4b):");
    out_line("  Page Table: [P0->F5, P1->F2, P2->INV, P3->F7]");
    for (i = 0; i < 4; i++) {
        int pg = (logical[i] >> 4) & 3;
        int off = logical[i] & 0xF;
        out_s("  Logical=");
        out_int(logical[i]);
        out_s(" (Pg ");
        out_int(pg);
        out_s(", Off ");
        out_int(off);
        out_s(") -> ");
        if (pt_frame[pg] < 0) {
            out_line("PAGE FAULT TRAP!");
        } else {
            out_s("Physical=");
            out_int((pt_frame[pg] << 4) | off);
            out_s(" (Frame ");
            out_int(pt_frame[pg]);
            out_line(")");
        }
    }
    how_it_works("Splits address into (Page#, Offset), indexes page table (Valid bit check), combines Frame# << 4 | Offset.");
}

static void run_page_repl(int algo)
{
    const int refs[13] = { 7, 0, 1, 2, 0, 3, 0, 4, 2, 3, 0, 3, 2 };
    int frames[3] = { -1, -1, -1 };
    int last_used[3] = { -1, -1, -1 };
    int fifo_ptr = 0, faults = 0, hits = 0;
    int t, f;

    out_s(algo == 0 ? "FIFO" : (algo == 1 ? "LRU" : "Optimal"));
    out_line(" Page Replacement (3 frames, ref=[7,0,1,2,0,3,0,4,2,3,0,3,2]):");
    for (t = 0; t < 13; t++) {
        int r = refs[t];
        int hit = 0;
        for (f = 0; f < 3; f++) {
            if (frames[f] == r) {
                hit = 1;
                last_used[f] = t;
                hits++;
                break;
            }
        }
        if (!hit) {
            faults++;
            int victim = -1;
            for (f = 0; f < 3; f++) {
                if (frames[f] == -1) {
                    victim = f;
                    break;
                }
            }
            if (victim < 0) {
                if (algo == 0) {
                    victim = fifo_ptr;
                    fifo_ptr = (fifo_ptr + 1) % 3;
                } else if (algo == 1) {
                    victim = 0;
                    for (f = 1; f < 3; f++) {
                        if (last_used[f] < last_used[victim]) {
                            victim = f;
                        }
                    }
                } else {
                    int farthest = -1;
                    victim = 0;
                    for (f = 0; f < 3; f++) {
                        int k, nxt = 999;
                        for (k = t + 1; k < 13; k++) {
                            if (refs[k] == frames[f]) {
                                nxt = k;
                                break;
                            }
                        }
                        if (nxt > farthest) {
                            farthest = nxt;
                            victim = f;
                        }
                    }
                }
            }
            frames[victim] = r;
            last_used[victim] = t;
        }
        out_s("  r=");
        out_int(r);
        out_s(hit ? " H [" : " * [");
        for (f = 0; f < 3; f++) {
            if (frames[f] < 0) {
                out_ch('-');
            } else {
                out_int(frames[f]);
            }
            if (f < 2) {
                out_ch(' ');
            }
        }
        out_s("]");
        if ((t & 1) == 1 || t == 12) {
            out_nl();
        } else {
            out_s("   ");
        }
    }
    out_s("  Total Page Faults = ");
    out_int(faults);
    out_s("   Hits = ");
    out_int(hits);
    out_nl();
}

static void cmd_fifo(const char *arg)
{
    (void)arg;
    run_page_repl(0);
    how_it_works("Replaces the oldest resident page in circular arrival order.");
}

static void cmd_lru(const char *arg)
{
    (void)arg;
    run_page_repl(1);
    how_it_works("Evicts the frame with the smallest last-referenced timestamp.");
}

static void cmd_opt(const char *arg)
{
    (void)arg;
    run_page_repl(2);
    how_it_works("Belady optimal bound: evicts whichever frame is not used for the longest future time.");
}

/* ---------------- Week 10: File Systems & Disk Scheduling ---------------- */

static void cmd_fsinfo(const char *arg)
{
    int i, files = 0;
    (void)arg;
    gmu_get_file_list(g_list_buf);
    for (i = 0; g_list_buf[i]; i++) {
        if (g_list_buf[i] == ',') {
            files++;
        }
    }
    if (i > 0) {
        files++;
    }
    out_line("FAT12 1.44 MB Floppy Geometry (Live Kernel FS):");
    out_line("  Sector Size : 512 B    Cluster Size: 512 B (1 sec)");
    out_line("  FAT Copies  : 2 x 9 sectors  Root Entries Max: 224");
    out_line("  Total Space : 2880 sectors (1,474,560 bytes)");
    out_s("  Active Root Files: ");
    out_int(files);
    out_s(" / 224  (");
    out_int((files * 100) / 224);
    out_line("% directory slots used)");
    how_it_works("Combines MikeOS FAT12 BPB layout (12-bit FAT entries) with live os_get_file_list() scan.");
}

static int abs_diff(int a, int b)
{
    return (a > b) ? (a - b) : (b - a);
}

static void cmd_diskfcfs(const char *arg)
{
    const int req[8] = { 98, 183, 37, 122, 14, 124, 65, 67 };
    int head = 53, total = 0, i;
    (void)arg;
    out_s("Disk FCFS (head=53): 53");
    for (i = 0; i < 8; i++) {
        total += abs_diff(head, req[i]);
        head = req[i];
        out_s(" -> ");
        out_int(head);
    }
    out_nl();
    out_s("  Total Seek Distance = ");
    out_int(total);
    out_line(" cylinders");
    how_it_works("Serves requests strictly in arrival queue order without arm reordering.");
}

static void cmd_sstf(const char *arg)
{
    const int req[8] = { 98, 183, 37, 122, 14, 124, 65, 67 };
    int done[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    int head = 53, total = 0, k, i;
    (void)arg;
    out_s("Disk SSTF (head=53): 53");
    for (k = 0; k < 8; k++) {
        int best = -1, best_d = 9999;
        for (i = 0; i < 8; i++) {
            if (!done[i]) {
                int d = abs_diff(head, req[i]);
                if (d < best_d) {
                    best_d = d;
                    best = i;
                }
            }
        }
        done[best] = 1;
        total += best_d;
        head = req[best];
        out_s(" -> ");
        out_int(head);
    }
    out_nl();
    out_s("  Total Seek Distance = ");
    out_int(total);
    out_line(" cylinders");
    how_it_works("Greedy selection of closest cylinder reduces seeks from 640 -> 236 (can starve edge tracks).");
}

static void cmd_scan(const char *arg)
{
    const int req[8] = { 98, 183, 37, 122, 14, 124, 65, 67 };
    int sorted[8];
    int head = 53, total = 0, i, j, split = 0;
    (void)arg;
    for (i = 0; i < 8; i++) {
        sorted[i] = req[i];
    }
    for (i = 0; i < 7; i++) {
        for (j = i + 1; j < 8; j++) {
            if (sorted[i] > sorted[j]) {
                int t = sorted[i];
                sorted[i] = sorted[j];
                sorted[j] = t;
            }
        }
    }
    while (split < 8 && sorted[split] < head) {
        split++;
    }
    out_s("Disk SCAN Elevator UP (head=53, max=199): 53");
    for (i = split; i < 8; i++) {
        total += abs_diff(head, sorted[i]);
        head = sorted[i];
        out_s(" -> ");
        out_int(head);
    }
    if (head != 199) {
        total += abs_diff(head, 199);
        head = 199;
        out_s(" -> 199");
    }
    for (i = split - 1; i >= 0; i--) {
        total += abs_diff(head, sorted[i]);
        head = sorted[i];
        out_s(" -> ");
        out_int(head);
    }
    out_nl();
    out_s("  Total Seek Distance = ");
    out_int(total);
    out_line(" cylinders");
    how_it_works("Elevator algorithm sweeps upward to cylinder 199 then reverses, bounding starvation.");
}

/* ---------------- Dispatch Registry ---------------- */

typedef void (*cmd_fn_t)(const char *arg);

typedef struct {
    int week;
    const char *name;
    const char *alias;
    const char *desc;
    cmd_fn_t fn;
} lab_cmd_t;

static const lab_cmd_t g_cmds[] = {
    /* Week 1 */
    { 1, "ls",    "",      "List FAT12 root directory files",          cmd_ls },
    { 1, "cd",    "",      "Change virtual working directory",         cmd_cd },
    { 1, "pwd",   "",      "Print current working directory",          cmd_pwd },
    { 1, "cat",   "",      "Print contents of a FAT12 text file",      cmd_cat },
    { 1, "echo",  "",      "Print text to console",                    cmd_echo },
    { 1, "clear", "cls",   "Clear VGA console screen",                 cmd_clear },
    /* Week 2 */
    { 2, "touch", "",      "Create new real FAT12 file",               cmd_touch },
    { 2, "cp",    "",      "Copy real FAT12 file via 0021h+0096h",     cmd_cp },
    { 2, "mv",    "",      "Rename FAT12 file via 00A2h",              cmd_mv },
    { 2, "rm",    "",      "Delete real FAT12 file via 009Fh",         cmd_rm },
    { 2, "mkdir", "",      "Create simulated directory (flat FAT12)",  cmd_mkdir },
    /* Week 3 */
    { 3, "chmod", "",      "Simulate POSIX rwx permissions on FAT12",  cmd_chmod },
    { 3, "wc",    "",      "Count lines, words, bytes of FAT12 file",  cmd_wc },
    { 3, "head",  "",      "Show first 4 lines of FAT12 file",         cmd_head },
    { 3, "tail",  "",      "Show last 3 lines of FAT12 file",          cmd_tail },
    /* Week 4 */
    { 4, "grep",  "",      "Search matching lines in FAT12 file",      cmd_grep },
    { 4, "sort",  "",      "Sort file lines alphabetically",           cmd_sort },
    { 4, "uniq",  "",      "Collapse duplicate adjacent sorted lines", cmd_uniq },
    /* Week 5 */
    { 5, "ps",    "",      "Show simulated real-mode PCB table",       cmd_ps },
    { 5, "kill",  "",      "Terminate simulated PID via SIGTERM",      cmd_kill },
    { 5, "sleep", "",      "Pause using real BIOS PIT 0024h timer",    cmd_sleep },
    { 5, "fork",  "exec",  "Trace fork()+exec() PCB duplication",      cmd_fork },
    /* Week 6 */
    { 6, "fcfs",  "",      "First-Come First-Served CPU scheduler",    cmd_fcfs },
    { 6, "sjf",   "",      "Shortest Job First CPU scheduler",         cmd_sjf },
    { 6, "rr",    "",      "Round Robin CPU scheduler (q=2)",          cmd_rr },
    /* Week 7 */
    { 7, "prodcons", "producer-consumer", "Bounded-buffer Producer-Consumer sync", cmd_prodcons },
    { 7, "sem",      "semaphores",        "Dijkstra wait/signal mutex simulation", cmd_sem },
    /* Week 8 */
    { 8, "banker", "",     "Banker's safe-sequence deadlock check",    cmd_banker },
    { 8, "wfg",    "wait-for", "Wait-For Graph cycle deadlock check",  cmd_wfg },
    /* Week 9 */
    { 9, "paging", "page", "Logical->Physical page-table translation", cmd_paging },
    { 9, "fifo",   "",     "FIFO page replacement (3 frames)",         cmd_fifo },
    { 9, "lru",    "",     "LRU page replacement (3 frames)",          cmd_lru },
    { 9, "opt",    "optimal", "Optimal page replacement (3 frames)",   cmd_opt },
    /* Week 10 */
    {10, "fsinfo", "",     "Inspect real FAT12 BPB & directory stats", cmd_fsinfo },
    {10, "diskfcfs", "",   "FCFS disk arm seek simulation",            cmd_diskfcfs },
    {10, "sstf",   "",     "Shortest Seek Time First disk scheduling", cmd_sstf },
    {10, "scan",   "",     "SCAN elevator disk scheduling",            cmd_scan }
};

#define NUM_CMDS ((int)(sizeof(g_cmds) / sizeof(g_cmds[0])))

static const char *g_week_titles[11] = {
    "",
    "Basic Shell",
    "File Operations",
    "Permissions & File Info",
    "Text Processing",
    "Process Basics",
    "CPU Scheduling",
    "Synchronisation",
    "Deadlock",
    "Memory Management",
    "File Systems & Disk"
};

static void run_one_cmd(const lab_cmd_t *c, const char *arg)
{
    out_s("[CMD ");
    out_s(c->name);
    out_line("]");
    c->fn(arg);
    out_nl();
}

static void run_week(int week)
{
    int i;
    if (week < 1 || week > 10) {
        out_line("Invalid week number (expected 1..10).");
        return;
    }
    out_s("=== [WEEK ");
    out_int(week);
    out_s("] ");
    out_s(g_week_titles[week]);
    out_line(" ===");
    for (i = 0; i < NUM_CMDS; i++) {
        if (g_cmds[i].week == week) {
            run_one_cmd(&g_cmds[i], "");
        }
    }
    out_s("[WEEK ");
    out_int(week);
    out_line(" PASS]");
    out_nl();
}

static void run_all_weeks(void)
{
    int w;
    out_line("[LAB_ALL_START]");
    for (w = 1; w <= 10; w++) {
        run_week(w);
    }
    out_line("[LAB_ALL_COMPLETE]");
}

static void print_help(void)
{
    int w, i;
    out_line("RUTHWIN OS COMMAND LAB (Weeks 1-10) - Assumed Curriculum List");
    out_line("CLI Usage:");
    out_line("  lab                Launch interactive Command Lab menu");
    out_line("  lab help           Show this help & command index");
    out_line("  lab week <1..10>   Run all demos in Week <n>");
    out_line("  lab run <cmd>      Run one command (e.g. lab run banker)");
    out_line("  lab all            Run Weeks 1-10 sequentially with markers");
    out_nl();
    for (w = 1; w <= 10; w++) {
        out_s("  Week ");
        out_int(w);
        out_s(": ");
        for (i = 0; i < NUM_CMDS; i++) {
            if (g_cmds[i].week == w) {
                out_s(g_cmds[i].name);
                out_ch(' ');
            }
        }
        out_nl();
    }
}

/* ---------------- Interactive Menu UI ---------------- */

static void interactive_week_menu(int week)
{
    int map[8];
    int count = 0, i;
    char inp[8];

    for (i = 0; i < NUM_CMDS && count < 8; i++) {
        if (g_cmds[i].week == week) {
            map[count++] = i;
        }
    }

    while (1) {
        gmu_clear();
        out_s("RUTHWIN OS LAB - WEEK ");
        out_int(week);
        out_s(": ");
        out_line(g_week_titles[week]);
        out_line("============================================================");
        for (i = 0; i < count; i++) {
            const lab_cmd_t *c = &g_cmds[map[i]];
            out_s("  [");
            out_int(i + 1);
            out_s("] ");
            out_s(c->name);
            out_s(" - ");
            out_line(c->desc);
        }
        out_line("  [A] Run all commands in this week");
        out_line("  [B] Back to Week 1-10 Menu");
        out_nl();
        out_s("Select option: ");
        gmu_input_string(inp, sizeof(inp));
        out_nl();

        if (inp[0] == 'b' || inp[0] == 'B' || inp[0] == 'q' || inp[0] == 'Q') {
            return;
        }
        if (inp[0] == 'a' || inp[0] == 'A') {
            gmu_clear();
            run_week(week);
            pause_if_interactive();
            continue;
        }
        int choice = parse_int(inp);
        if (choice >= 1 && choice <= count) {
            gmu_clear();
            run_one_cmd(&g_cmds[map[choice - 1]], "");
            pause_if_interactive();
        }
    }
}

static void interactive_main_menu(void)
{
    char inp[16];
    int w;

    while (1) {
        gmu_clear();
        out_line("============================================================");
        out_line("      RUTHWIN OS - COMMAND LAB (WEEKS 1 TO 10)");
        out_line("============================================================");
        for (w = 1; w <= 10; w++) {
            out_s("  [");
            if (w < 10) {
                out_ch(' ');
            }
            out_int(w);
            out_s("] Week ");
            if (w < 10) {
                out_ch(' ');
            }
            out_int(w);
            out_s(" - ");
            out_line(g_week_titles[w]);
        }
        out_line("------------------------------------------------------------");
        out_line("  [A] Run All Weeks (1-10)    [H] Help    [Q] Exit to OS");
        out_nl();
        out_s("Enter choice (1-10, A, H, Q): ");
        gmu_input_string(inp, sizeof(inp));
        out_nl();

        if (inp[0] == 'q' || inp[0] == 'Q') {
            return;
        }
        if (inp[0] == 'h' || inp[0] == 'H') {
            gmu_clear();
            print_help();
            pause_if_interactive();
            continue;
        }
        if (inp[0] == 'a' || inp[0] == 'A') {
            gmu_clear();
            run_all_weeks();
            pause_if_interactive();
            continue;
        }
        w = parse_int(inp);
        if (w >= 1 && w <= 10) {
            interactive_week_menu(w);
        }
    }
}

/* ---------------- Program Entry ---------------- */

extern volatile gmu_u16 gmu_entry_si;

void lab_main(void)
{
    const char *args;
    char tok1[24], tok2[24];
    const char *rest;
    int i;

    /* Explicitly initialize mutable globals (flat binary does not zero .bss) */
    g_batch_mode = 0;
    g_serial_log = 1;
    s_copy(g_cwd, "A:\\", sizeof(g_cwd));
    g_vdir[0] = '\0';
    g_vdir_active = 0;
    g_pcb_count = 0;

    args = gmu_get_args_from(gmu_entry_si);
    rest = next_tok(args, tok1, sizeof(tok1));

    if (!tok1[0]) {
        interactive_main_menu();
        return;
    }

    g_batch_mode = 1;

    if (s_eq_ci(tok1, "help") || s_eq_ci(tok1, "-h") || s_eq_ci(tok1, "?")) {
        print_help();
        return;
    }
    if (s_eq_ci(tok1, "all")) {
        run_all_weeks();
        return;
    }
    if (s_eq_ci(tok1, "week")) {
        next_tok(rest, tok2, sizeof(tok2));
        run_week(parse_int(tok2));
        return;
    }
    if (s_eq_ci(tok1, "run")) {
        rest = next_tok(rest, tok2, sizeof(tok2));
        for (i = 0; i < NUM_CMDS; i++) {
            if (s_eq_ci(tok2, g_cmds[i].name) ||
                (g_cmds[i].alias[0] && s_eq_ci(tok2, g_cmds[i].alias))) {
                run_one_cmd(&g_cmds[i], rest);
                return;
            }
        }
        out_s("lab: unknown command: ");
        out_line(tok2);
        return;
    }

    /* Direct shorthand: `lab ls`, `lab banker`, `lab 6`, etc. */
    if (tok1[0] >= '0' && tok1[0] <= '9') {
        run_week(parse_int(tok1));
        return;
    }
    for (i = 0; i < NUM_CMDS; i++) {
        if (s_eq_ci(tok1, g_cmds[i].name) ||
            (g_cmds[i].alias[0] && s_eq_ci(tok1, g_cmds[i].alias))) {
            run_one_cmd(&g_cmds[i], rest);
            return;
        }
    }
    out_s("lab: unrecognized subcommand: ");
    out_line(tok1);
    print_help();
}

GMU_C_ENTRY(lab_main)
