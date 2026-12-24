/*
 * sim.c -- the editor in a simulated world (deterministic simulation
 * testing, 23 December 2026)
 *
 * A random walk (tests/fuzz-editor.sh) chooses the keys, but the world
 * around them stays real: the clock, how the terminal hands the keys over,
 * when the window is resized.  A bug that needs auto-save to fire between
 * C-x and 2 is then found once in a while and never again.  Here the world
 * is simulated, and one number, the seed, decides all of it:
 *
 *   keys    from the file $CHEZWEB_SIM_KEYS, byte for byte, never from the
 *           terminal (which only shows the screen)
 *   clock   fe_now_ms() is a simulated clock: a few ms pass between typed
 *           bytes; auto-save, the meters and (current-jiffy) read it
 *   idle    while the editor waits for a key (editor_is_idle), the person
 *           may stop typing: 0.1 to 3 s, or 30 to 60 s, which fires the
 *           auto-save of 30 s without a key, between any two bytes, even
 *           inside C-x 2 or a character of four bytes
 *   resize  the window may change size before any byte
 *           ($CHEZWEB_SIM_RESIZE=0 turns it off): SCR_KEY_RESIZE, as
 *           curses gives it
 *   paste   a terminal paste arrives in pieces of random sizes
 *   disk    with $CHEZWEB_SIM_DISK=1 (24 December 2026), the calls that
 *           save and read files (fe_open, fe_write, fe_fsync, fe_close,
 *           fe_rename, fe_link, fe_fopen, fe_fwrite, fe_fread, fe_fclose)
 *           fail now and then, as a full disk, a folder without
 *           permission, a failing drive or a file that shrank since its
 *           size was read do: an error, or a write or read of half the
 *           bytes.  And the editor checks, as CHEZWEB_CHECK does:
 *             unchanged  after every key, a buffer of a file, not
 *                        modified, has the file's text
 *             save       after a save (C-x C-s, C-x C-w), the file has the
 *                        new text, or, when the save failed, the old one
 *                        or the new one, never a mixture, and the buffer is
 *                        still marked modified
 *             auto-save  likewise for the auto-save file
 *           And another program changes the files now and then, while
 *           the person pauses: it adds a line, rewrites the file,
 *           deletes it, or only touches it.  Then a buffer not modified
 *           may show the older text, and a save must ask before it writes
 *           over the other program's text ("changed on disk; save over
 *           it?"): a save that writes over it without asking breaks.
 *           $CHEZWEB_SIM_FAULTS="fsync:1 write:2" fails those calls
 *           instead (the first fsync, the second write), and no other;
 *           "rewrite-before-key:3": the other program rewrites the file
 *           before the third key.  The regressions of tests/disk-faults.sh
 *
 * The same seed and keys give the same run, byte for byte: the file
 * $CHEZWEB_SIM_TRACE has a line per byte (the simulated time, point, size
 * and a hash of the text before it) and a line per event of the world and
 * per new message.  tests/sim-editor.sh runs a seed twice and compares the
 * traces.  When the keys run out, the run ends (exit 0).
 *
 * Without $CHEZWEB_SIM_KEYS the editor pays a test of an int per key, and
 * fe_now_ms() is the real monotonic clock.
 */
#include "header.h"
#include "sim.h"
#include <time.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <sys/stat.h>

#ifdef __EMSCRIPTEN__
/* the browser: no simulation (its keys come from the page); the real clock */
int sim_active(void) { return 0; }
long long fe_now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (long long) t.tv_sec * 1000 + t.tv_nsec / 1000000;
}
int sim_getch(int *rows, int *cols) { (void) rows; (void) cols; return -1; }
int sim_key_waiting(int ms) { (void) ms; return 0; }
int sim_read_keys(unsigned char *buf, int max) { (void) buf; (void) max; return -1; }
/* the browser saves through its page: the plain calls */
int sim_disk(void) { return 0; }
int fe_fault(const char *call, int err) { (void) call; (void) err; return 0; }
int fe_open(const char *path, int flags, int mode) { return open(path, flags, mode); }
long fe_write(int fd, const void *buf, size_t n) { return (long) write(fd, buf, n); }
int fe_close(int fd) { return close(fd); }
int fe_rename(const char *from, const char *to) { return rename(from, to); }
int fe_link(const char *from, const char *to) { return link(from, to); }
FILE *fe_fopen(const char *path, const char *mode) { return fopen(path, mode); }
size_t fe_fwrite(const void *b, size_t size, size_t n, FILE *f) { return fwrite(b, size, n, f); }
size_t fe_fread(void *b, size_t size, size_t n, FILE *f) { return fread(b, size, n, f); }
int fe_fclose(FILE *f) { return fclose(f); }
char *sim_snapshot(const char *path, long *len) { (void) path; *len = -1; return NULL; }
void sim_file_check(buffer_t *bp, const char *path, const char *what, char *old, long oldlen, int ok, int was_modified)
{ (void) bp; (void) path; (void) what; free(old); (void) oldlen; (void) ok; (void) was_modified; }
void sim_check_disk(void) { }
void sim_asked(void) { }
int sim_questions(void) { return 0; }
int sim_foreign(const char *path) { (void) path; return 0; }
void sim_file_read(const char *path) { (void) path; }
void sim_save_asked_check(buffer_t *bp, const char *fn, int foreign, int questions, int ok)
{ (void) bp; (void) fn; (void) foreign; (void) questions; (void) ok; }
#else

static int state = -1;          /* -1 not looked at; 0 off; 1 on */
static unsigned char *keys;
static long nkeys, at;
static unsigned long long rng;
static long long clock_ms;
static FILE *trace;
static int resizing = 1;
static int disk = 0;            /* $CHEZWEB_SIM_DISK=1: the disk fails too */
static const char *scripted;    /* $CHEZWEB_SIM_FAULTS: these calls fail, no other */
static char last_msg[TEMPBUF];

static unsigned long long next(void)    /* splitmix64 */
{
	unsigned long long z = (rng += 0x9e3779b97f4a7c15ULL);
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
	z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
	return z ^ (z >> 31);
}
static long pick(long n) { return (long) (next() % (unsigned long long) n); }
static int chance(int per_mille) { return pick(1000) < per_mille; }

int sim_active(void)
{
	const char *path, *seed;
	FILE *f;
	long cap = 0;
	int c;

	if (state >= 0) return state;
	state = 0;
	path = getenv("CHEZWEB_SIM_KEYS");
	if (path == NULL || *path == 0) return 0;
	if ((f = fopen(path, "rb")) == NULL) { perror(path); exit(2); }
	while ((c = getc(f)) != EOF) {
		if (nkeys == cap) {
			cap = cap ? cap * 2 : 4096;
			keys = realloc(keys, (size_t) cap);
			if (keys == NULL) exit(2);
		}
		keys[nkeys++] = (unsigned char) c;
	}
	fclose(f);
	seed = getenv("CHEZWEB_SIM_SEED");
	rng = seed ? strtoull(seed, NULL, 10) : 1;
	resizing = !(getenv("CHEZWEB_SIM_RESIZE") && strcmp(getenv("CHEZWEB_SIM_RESIZE"), "0") == 0);
	if (getenv("CHEZWEB_SIM_TRACE") && (trace = fopen(getenv("CHEZWEB_SIM_TRACE"), "w")) == NULL) {
		perror(getenv("CHEZWEB_SIM_TRACE"));
		exit(2);
	}
	disk = getenv("CHEZWEB_SIM_DISK") && strcmp(getenv("CHEZWEB_SIM_DISK"), "1") == 0;
	scripted = getenv("CHEZWEB_SIM_FAULTS");
	if (scripted && *scripted) disk = 1;
	else scripted = NULL;
	if (trace) setvbuf(trace, NULL, _IOLBF, 0);    /* an abort keeps every line */
	clock_ms = 1000000;
	state = 1;
	if (trace) fprintf(trace, "sim seed %s, %ld key bytes, resize %s, disk faults %s\n",
	                   seed ? seed : "1", nkeys, resizing ? "on" : "off", disk ? "on" : "off");
	return 1;
}

long long fe_now_ms(void)
{
	struct timespec t;
	if (sim_active()) return clock_ms;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (long long) t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* FNV-1a of the text of BP, gap left out */
static unsigned long text_hash(buffer_t *bp)
{
	unsigned long h = 2166136261UL;
	char_t *p;
	if (bp == NULL || bp->b_buf == NULL) return 0;
	for (p = bp->b_buf; p < bp->b_gap; p++) h = (h ^ *p) * 16777619UL;
	for (p = bp->b_egap; p < bp->b_ebuf; p++) h = (h ^ *p) * 16777619UL;
	return h & 0xffffffffUL;
}

static void note_message(void)
{
	if (trace == NULL || strcmp(msgline, last_msg) == 0) return;
	snprintf(last_msg, sizeof last_msg, "%s", msgline);
	fprintf(trace, "msg %s\n", last_msg);
}

static void finish(void)
{
	note_message();
	if (trace) {
		fprintf(trace, "end at %lld ms: the keys ran out\n", clock_ms - 1000000);
		fclose(trace);
		trace = NULL;
	}
	if (screen_active()) screen_end();
	exit(0);
}

static void other_program(int kind);
static int scripted_fault(const char *call);

/* the person stops typing for a while: the editor's idle work runs */
static void idle_gap(void)
{
	long long gap, step;
	int polls, i;

	if (!editor_is_idle()) return;
	if (chance(20)) gap = 30000 + pick(30000);      /* auto-save fires */
	else if (chance(80)) gap = 100 + pick(2900);
	else return;
	polls = gap > 5000 ? 8 : 3;
	step = gap / polls;
	if (trace) fprintf(trace, "idle %lld ms\n", gap);
	if (disk && !scripted && chance(150)) other_program((int) pick(100));
	for (i = 0; i < polls; i++) {
		clock_ms += step;
		editor_idle_poll();
	}
}

static int deliver(void)
{
	int c;
	if (at >= nkeys) finish();
	note_message();
	c = keys[at++];
	clock_ms += 1 + pick(60);
	if (scripted && scripted_fault("rewrite-before-key")) other_program(60);   /* tests/disk-faults.sh */
	if (trace)
		fprintf(trace, "key %ld %02x t=%lld pt=%ld sz=%ld h=%08lx %s\n", at, c,
		        clock_ms - 1000000, (long) curbp->b_point, (long) document_size(curbp),
		        text_hash(curbp), curbp->b_bname);
	return c;
}

int sim_getch(int *rows, int *cols)
{
	note_message();                 /* before the idle work says something */
	if (resizing && chance(4)) {
		*rows = 8 + (int) pick(17);     /* within the 24 x 80 of the test's terminal */
		*cols = 20 + (int) pick(61);
		if (trace) fprintf(trace, "resize %d %d\n", *rows, *cols);
		return SIM_RESIZE;
	}
	idle_gap();
	return deliver();
}

int sim_key_waiting(int ms)
{
	if (at >= nkeys) return 0;
	if (chance(100)) {              /* the rest has not come yet */
		clock_ms += ms;
		if (trace) fprintf(trace, "late %d ms\n", ms);
		return 0;
	}
	return 1;
}

int sim_read_keys(unsigned char *buf, int max)
{
	long left = nkeys - at, n;
	int i;
	if (left <= 0) finish();
	n = 1 + pick(left < max ? left : max);
	if (trace) fprintf(trace, "piece %ld\n", n);
	for (i = 0; i < n; i++) buf[i] = (unsigned char) deliver();
	return (int) n;
}

/* ------------------------------------------------------------------ */
/* The disk                                                            */
/* ------------------------------------------------------------------ */

int sim_disk(void) { return sim_active() && disk; }
static int is_foreign(const char *path, const char *b, long n);

/* the Nth call of CALL, counted: is "CALL:N" in $CHEZWEB_SIM_FAULTS? */
static int scripted_fault(const char *call)
{
	static const char *names[16];
	static int counts[16], n;
	char want[64];
	int i;
	for (i = 0; i < n && strcmp(names[i], call) != 0; i++) ;
	if (i == n) { if (n == 16) return 0; names[n] = call; counts[n++] = 0; }
	snprintf(want, sizeof want, "%s:%d", call, ++counts[i]);
	{
		const char *p = scripted;
		size_t len = strlen(want);
		while ((p = strstr(p, want)) != NULL) {
			if ((p == scripted || p[-1] == ' ') && (p[len] == ' ' || p[len] == 0)) return 1;
			p += len;
		}
	}
	return 0;
}

/* Does CALL fail now?  Then errno is ERR.  One call in 12, or as
 * $CHEZWEB_SIM_FAULTS says. */
int fe_fault(const char *call, int err)
{
	if (!sim_disk()) return 0;
	if (scripted ? !scripted_fault(call) : !chance(83)) return 0;
	if (trace) fprintf(trace, "fault %s: %s\n", call, strerror(err));
	errno = err;
	return 1;
}

int fe_open(const char *path, int flags, int mode)
{
	if ((flags & (O_WRONLY | O_RDWR)) && fe_fault("open", pick(2) ? ENOSPC : EACCES)) return -1;
	return open(path, flags, mode);
}

/* a write that fails, or writes half (the caller must write the rest) */
long fe_write(int fd, const void *buf, size_t n)
{
	if (n > 1 && sim_disk() && (scripted ? scripted_fault("half-write") : chance(40))) {
		if (trace) fprintf(trace, "fault write: %ld of %ld bytes\n", (long) (n / 2), (long) n);
		return (long) write(fd, buf, n / 2);
	}
	if (n > 0 && fe_fault("write", ENOSPC)) return -1;
	return (long) write(fd, buf, n);
}

/* the descriptor is closed, but an error is said (a network disk does) */
int fe_close(int fd)
{
	int r = close(fd);
	if (r == 0 && fe_fault("close", EIO)) return -1;
	return r;
}

int fe_rename(const char *from, const char *to)
{
	if (fe_fault("rename", pick(2) ? EXDEV : EIO)) return -1;
	return rename(from, to);
}

int fe_link(const char *from, const char *to)
{
	if (fe_fault("link", EXDEV)) return -1;
	return link(from, to);
}

FILE *fe_fopen(const char *path, const char *mode)
{
	if (strchr(mode, 'w') && fe_fault("fopen", ENOSPC)) return NULL;
	return fopen(path, mode);
}

size_t fe_fwrite(const void *b, size_t size, size_t n, FILE *f)
{
	if (size == 1 && n > 1 && fe_fault("fwrite", ENOSPC)) return fwrite(b, 1, n / 2, f);
	return fwrite(b, size, n, f);
}

/* half of the bytes: the file shrank since its size was read, or the
 * drive failed */
size_t fe_fread(void *b, size_t size, size_t n, FILE *f)
{
	if (size == 1 && n > 1 && fe_fault("fread", EIO)) return fread(b, 1, n / 2, f);
	return fread(b, size, n, f);
}

int fe_fclose(FILE *f)
{
	int r = fclose(f);
	if (r == 0 && fe_fault("fclose", EIO)) return EOF;
	return r;
}

/* the checks: the file's bytes, read without faults */
char *sim_snapshot(const char *path, long *len)
{
	FILE *f = fopen(path, "rb");
	char *b = NULL;
	long cap = 0, n = 0;
	int c;
	*len = -1;
	if (f == NULL) return NULL;
	while ((c = getc(f)) != EOF) {
		if (n == cap) {
			char *more = realloc(b, (size_t) (cap = cap ? cap * 2 : 4096));
			if (more == NULL) { free(b); fclose(f); return NULL; }
			b = more;
		}
		b[n++] = (char) c;
	}
	fclose(f);
	*len = n;
	return b ? b : malloc(1);
}

static int is_text(buffer_t *bp, const char *b, long n)
{
	long a = (long) (bp->b_gap - bp->b_buf), z = (long) (bp->b_ebuf - bp->b_egap);
	return b != NULL && n == a + z && memcmp(b, bp->b_buf, (size_t) a) == 0 &&
	       memcmp(b + a, bp->b_egap, (size_t) z) == 0;
}

static void broken(buffer_t *bp, const char *path, const char *what)
{
	char line[1024];
	const char *file = getenv("CHEZWEB_CHECK_FILE");
	snprintf(line, sizeof line, "CHEZWEB_CHECK: %s (buffer %s, file %s, size %ld)\n",
	         what, bp->b_bname, path, (long) document_size(bp));
	if (trace) fputs(line, trace);
	if (file && *file) {
		FILE *f = fopen(file, "a");
		if (f) { fputs(line, f); fclose(f); }
	}
	if (screen_active()) screen_end();
	fputs(line, stderr);
	abort();
}

/* after a save or an auto-save of BP to PATH (OK: it said it worked);
 * OLD, OLDLEN: the file before (-1: there was none); frees OLD */
void sim_file_check(buffer_t *bp, const char *path, const char *what, char *old, long oldlen, int ok, int was_modified)
{
	long n;
	char *now;
	if (bp->b_shard) { free(old); return; }
	now = sim_snapshot(path, &n);
	if (trace) fprintf(trace, "%s %s\n", what, ok ? "done" : "failed");   /* no path: it names the run's folder */
	if (ok && !is_text(bp, now, n))
		broken(bp, path, "save: said saved, but the file is not the text");
	if (!ok && !is_text(bp, now, n) &&
	    !(n == oldlen && (n < 0 || memcmp(now, old, (size_t) n) == 0)))
		broken(bp, path, "save: failed, and the file is neither the old text nor the new");
	if (!ok && was_modified && strcmp(what, "save") == 0 && !(bp->b_flags & B_MODIFIED))
		broken(bp, path, "save: failed, but the buffer is no longer marked modified");
	free(now);
	free(old);
}

/* main.c, after every key: a buffer of a file, not modified, is the file */
void sim_check_disk(void)
{
	buffer_t *bp;
	if (!sim_disk()) return;
	for (bp = bheadp; bp != NULL; bp = bp->b_next) {
		long n;
		char *now;
		if (!bp->b_fname[0] || bp->b_disk != 1 || (bp->b_flags & (B_MODIFIED | B_SPECIAL)) ||
		    bp->b_shard || document_size(bp) > 1048576) continue;
		now = sim_snapshot(bp->b_fname, &n);
		if (!is_text(bp, now, n) && !is_foreign(bp->b_fname, now, n))
			broken(bp, bp->b_fname, "unchanged: the buffer is not modified, but its file has another text");
		free(now);
	}
}

/* ------------------------------------------------------------------ */
/* Another program                                                     */
/* ------------------------------------------------------------------ */

/* The files another program changed: their text then (len -1: deleted),
 * until the editor reads the file again or saves it. */
#define NFOREIGN 8
static struct { char path[NAME_MAX + 1]; char *text; long len; int on; } foreign[NFOREIGN];
static int questions;

static int foreign_index(const char *path, int make)
{
	int i, free_slot = -1;
	for (i = 0; i < NFOREIGN; i++) {
		if (foreign[i].path[0] && strcmp(foreign[i].path, path) == 0) return i;
		if (!foreign[i].path[0] && free_slot < 0) free_slot = i;
	}
	if (!make || free_slot < 0) return -1;
	snprintf(foreign[free_slot].path, sizeof foreign[free_slot].path, "%s", path);
	return free_slot;
}

static void forget_foreign(const char *path)
{
	int i = foreign_index(path, 0);
	if (i < 0) return;
	free(foreign[i].text);
	memset(&foreign[i], 0, sizeof foreign[i]);
}

int sim_foreign(const char *path) { int i = foreign_index(path, 0); return i >= 0 && foreign[i].on; }
void sim_file_read(const char *path) { if (sim_disk()) forget_foreign(path); }
void sim_asked(void) { questions++; if (trace) fprintf(trace, "asked\n"); }
int sim_questions(void) { return questions; }

/* is the file of BP the text another program left? */
static int is_foreign(const char *path, const char *b, long n)
{
	int i = foreign_index(path, 0);
	return i >= 0 && foreign[i].on && n == foreign[i].len &&
	       (n < 0 || memcmp(b, foreign[i].text, (size_t) n) == 0);
}

/* the file of a buffer (a name in the walk's folder, never a path) */
static void other_program(int kind)
{
	buffer_t *bp, *pick_bp = NULL;
	char text[160];
	FILE *f;
	long n;
	int i;

	for (bp = bheadp; bp != NULL; bp = bp->b_next)
		if (bp->b_fname[0] && strchr(bp->b_fname, '/') == NULL && !(bp->b_flags & B_SPECIAL) &&
		    (pick_bp == NULL || bp == curbp)) pick_bp = bp;
	if (pick_bp == NULL) return;
	if (kind < 15) {                        /* touched: two seconds later, the same text */
		struct stat sb;
		struct timespec t[2];
		if (stat(pick_bp->b_fname, &sb) != 0) return;
		t[0].tv_sec = t[1].tv_sec = sb.st_mtime + 2;
		t[0].tv_nsec = t[1].tv_nsec = 0;
		(void) utimensat(AT_FDCWD, pick_bp->b_fname, t, 0);
		if (trace) fprintf(trace, "other program: touches %s\n", pick_bp->b_fname);
		return;
	}
	if (kind < 85) {                        /* a line added, or the file rewritten */
		long len;
		char *old = sim_snapshot(pick_bp->b_fname, &len);
		snprintf(text, sizeof text, kind < 50 ? "a line from another program, %ld\n"
		                                      : "rewritten by another program, %ld\n", scripted ? 0L : (long) pick(1000));
		if (kind >= 50 && len == (long) strlen(text)) strcat(text, "!");   /* the size changes */
		f = fopen(pick_bp->b_fname, kind < 50 ? "a" : "w");
		free(old);
		if (f == NULL) return;
		fputs(text, f);
		fclose(f);
		if (trace) fprintf(trace, "other program: %s %s\n", kind < 50 ? "adds a line to" : "rewrites", pick_bp->b_fname);
	} else {                                /* deleted */
		if (unlink(pick_bp->b_fname) != 0) return;
		if (trace) fprintf(trace, "other program: deletes %s\n", pick_bp->b_fname);
	}
	if ((i = foreign_index(pick_bp->b_fname, 1)) < 0) return;
	free(foreign[i].text);
	foreign[i].text = sim_snapshot(pick_bp->b_fname, &n);
	foreign[i].len = n;
	foreign[i].on = 1;
}

/* gap.c, after a save: one that wrote over another program's text must
 * have asked */
void sim_save_asked_check(buffer_t *bp, const char *fn, int was_foreign, int questions_before, int ok)
{
	int i = foreign_index(fn, 0);
	if (!sim_disk()) return;
	/* a file the other program deleted holds no text to lose: a save may
	   write it without asking, as Emacs does */
	if (i >= 0 && foreign[i].len < 0) was_foreign = 0;
	if (ok && was_foreign && questions == questions_before)
		broken(bp, fn, "save: wrote over another program's change without asking");
	if (ok) forget_foreign(fn);
}
#endif
