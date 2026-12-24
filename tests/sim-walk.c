/*
 * sim-walk.c -- the walks of tests/sim-editor.sh (23 December 2026)
 *
 *   sim-walk file SEED KIND     a disposable file of that kind (md org scm
 *                               txt), with text of every width
 *   sim-walk units SEED KEYS    KEYS random keys, one a line, in hex, and a
 *                               CHECK line every 40 keys (a checkpoint)
 *   sim-walk bytes UNITS        the bytes the editor reads ($CHEZWEB_SIM_KEYS):
 *                               C-c 8 first, ^G C-c 9 for each CHECK
 *
 * In C, not awk: the awks of Linux and macOS differ on bytes above 127.
 * The keys include the commands of 1.42-3.2: normal mode (C-]), its keys,
 * the colon, C-u, C-o, C-s with C-y, and U+00DA, whose second byte is the
 * byte curses gives for a resize (0x9a).  And C-x C-s, twice as often as
 * another command, for the faults of the disk (src/sim.c).  And (24
 * December 2026) the prompts: C-x C-f t. TAB (the same file), C-x C-f u.txt
 * (a second), C-x b, C-x C-v (the file again), M-% a z !, M-x
 * recover-file; Org's C-c C-c; y and n for their questions.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned long long rng;
static unsigned long long next(void)    /* splitmix64, as src/sim.c */
{
	unsigned long long z = (rng += 0x9e3779b97f4a7c15ULL);
	z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
	z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
	return z ^ (z >> 31);
}
static int pick(int n) { return (int) (next() % (unsigned long long) n); }

static const char *texts[] = {
	"Ol\xc3\xa1, mundo.", "\xce\xb1\xce\xb2\xce\xb3 \xce\xb4\xce\xb5\xce\xb6",
	"\xea\xb0\x80\xeb\x82\x98\xeb\x8b\xa4 \xed\x95\x9c\xea\xb5\xad\xec\x96\xb4",
	"\xe4\xb8\xad\xe6\x96\x87 \xe5\xad\x97\xe7\xac\xa6", "\xf0\x9f\x99\x82 \xf0\x9f\x8c\x8d emoji",
	"e\xcc\x81 n\xcc\x83 accents", "plain ascii line", "(paren (pairs) [and] {braces})"
};
#define NTEXTS (int) (sizeof texts / sizeof texts[0])

/* typed text: one character, or a byte that is not UTF-8 */
static const char *typed[] = {
	"a", "z", " ", "\r", "\xce\xb1", "\xcf\x89", "\xea\xb0\x80", "\xed\x9e\xa3",
	"\xe4\xb8\xad", "\xe6\x96\x87", "\xf0\x9f\x99\x82", "\xcc\x81", "\xff", "\x80",
	"\xc3", "\xc3\x9a", "(", ")", "j", "k", "x", "%", "u", ":", "0", "$", "y", "n", "|"
};
/* commands: Emacs keys, then those of normal mode and 1.42-3.2 */
static const char *cmds[] = {
	"\x06", "\x02", "\x1b" "f", "\x1b" "b", "\x0e", "\x10", "\x01", "\x05",
	"\x1b<", "\x1b>", "\x04", "\x7f", "\x0b", "\x00", "\x17", "\x1bw", "\x19",
	"\x1f", "\x1b\x1f", "\x1bq", "\t", "\x18" "2", "\x18" "3", "\x18o", "\x18" "1",
	"\x07", "\x1d", "\x15", "\x15\x00", "\x0f", "\x13", "\x13\x19", "\x12", "\x1b",
	"\x18\x13", "\x18\x13",
	"\x18\x06t.\t\r", "\x18\x06u.txt\r", "\x18" "b\r", "\x18\x16\r",
	"\x1b%a\rz\r!", "\x1bxrecover-file\r", "\x03\x03"
};
#define N(a) (int) (sizeof a / sizeof a[0])

static void hex(const char *s, size_t n)
{
	size_t i;
	for (i = 0; i < n; i++) printf("%s%02x", i ? " " : "", (unsigned char) s[i]);
	putchar('\n');
}

int main(int argc, char **argv)
{
	if (argc == 4 && strcmp(argv[1], "file") == 0) {
		const char *k = argv[3];
		int i;
		rng = strtoull(argv[2], NULL, 10) * 7919 + 1;
		for (i = 0; i < 12; i++) {
			if (strcmp(k, "org") == 0 && i % 4 == 0) printf("* Heading %d\n", i);
			else if (strcmp(k, "md") == 0 && i % 4 == 0) printf("## Heading %d\n", i);
			else if (strcmp(k, "scm") == 0 && i % 3 == 0)
				printf("(define (f%d x) ; %s\n  (+ x %d))\n", i, texts[pick(NTEXTS)], i);
			/* two picks, in this order: as arguments of one call their
			   order is the compiler's (GCC and clang differ), and the
			   files of Linux and macOS differed (tests/sim-compare.sh) */
			const char *first = texts[pick(NTEXTS)];
			const char *second = texts[pick(NTEXTS)];
			printf("%s %s\n", first, second);
		}
		return 0;
	}
	if (argc == 4 && strcmp(argv[1], "units") == 0) {
		long keys = atol(argv[3]), i;
		rng = strtoull(argv[2], NULL, 10);
		for (i = 0; i < keys; i++) {
			if (pick(100) < 45) { const char *t = typed[pick(N(typed))]; hex(t, strlen(t)); }
			else {
				int c = pick(N(cmds));
				hex(cmds[c], cmds[c][0] == 0 ? 1 : cmds[c][0] == 0x15 && cmds[c][1] == 0 ? 2 : strlen(cmds[c]));
			}
			if (i % 40 == 39 || i == keys - 1) puts("CHECK");
		}
		return 0;
	}
	if (argc == 3 && strcmp(argv[1], "bytes") == 0) {
		FILE *f = fopen(argv[2], "r");
		char line[256];
		if (f == NULL) { perror(argv[2]); return 2; }
		fputs("\x03" "8", stdout);
		while (fgets(line, sizeof line, f)) {
			char *p = line, *end;
			if (strncmp(line, "CHECK", 5) == 0) { fputs("\x07\x03" "9", stdout); continue; }
			for (;;) {
				long b = strtol(p, &end, 16);
				if (end == p) break;
				putchar((int) b);
				p = end;
			}
		}
		fclose(f);
		return 0;
	}
	fprintf(stderr, "usage: sim-walk file SEED KIND | units SEED KEYS | bytes UNITS\n");
	return 2;
}
