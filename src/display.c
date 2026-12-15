/*
 * display.c, Femto Emacs, Hugh Barney, Public Domain, 2016
 * Derived from: Anthony's Editor January 93, (Public Domain 1991, 1993 by Anthony Howe)
 */

#include "header.h"

/* Lisp chooses display-only row boundaries; 0 opts out of word wrapping.
 * The bounded copy also works when a row crosses the gap. */
typedef int (*fe_wrap_hook_t)(const char *, const char_t *, int, int);
static fe_wrap_hook_t wrap_hook = NULL;

void fe_set_wrap_hook(fe_wrap_hook_t hook)
{
	wrap_hook = hook;
}

/* Navigation uses the selected pane. Painting can temporarily use the other pane. */
static window_t *paint_window;

static int pane_cols(void)
{
	return window_width(paint_window ? paint_window : curwp);
}

static void clear_pane_line(int col)
{
	if (!side_by_side()) screen_clrtoeol();
	else for (; col < pane_cols(); col++) screen_addch(' ');
}

static int in_long_line(buffer_t *bp, point_t pos);
static point_t wrap_row_end(buffer_t *bp, point_t start)
{
	static char_t *text = NULL;
	static int capacity = 0;
	point_t size = document_size(bp), i;
	int cols = pane_cols(), len, count;

	/* a buffer without a file is known by its name (*scratch* ...) */
	const char *key = bp->b_fname[0] ? bp->b_fname : bp->b_bname;

	if (wrap_hook == NULL || cols <= 0 ||
	    wrap_hook(key, NULL, 0, cols) != -1)
		return NOMARK;
	if (start >= size) return size;
	if (in_long_line(bp, start)) return NOMARK;
	/* Four bytes per UTF-8 cell, plus the next character/newline. */
	len = (int) ((size - start < (point_t) cols * 4 + 4) ?
	             size - start : (point_t) cols * 4 + 4);
	if (capacity < len) {
		char_t *grown = realloc(text, len);
		if (grown == NULL) return NOMARK;
		text = grown;
		capacity = len;
	}
	for (i = 0; i < len; ++i) text[i] = *ptr(bp, start + i);
	count = wrap_hook(key, text, len, cols);
	return count > 0 && count <= len ? start + count : NOMARK;
}

/*
 * Long lines (tests/complexity.sh, 22 November 2026).  The display finds
 * the row of the screen that holds a position by scanning its line from
 * the start (segstart), and the start of a line by scanning back to its
 * newline (lnstart), several times a key.  At the end of a line of 10 MB
 * that cost seconds a key.  Both now remember, for the text as it is (the
 * buffer, its b_changes and size, the width of the window), what they
 * found in the last long line: where it starts, and the starts of rows
 * every LONG_STEP bytes along it.  A row starts with column 0, whatever
 * came before it, so a scan may begin at any row start it knows; it then
 * reads at most LONG_STEP bytes, and more only the first time.  A change
 * to the text (record_change counts it in b_changes) forgets it all.
 */
#define LONG_LINE 65536                 /* shorter lines are scanned as before */
#define LONG_STEP 32768
static struct {
	long id;                        /* the buffer (b_id: never reused) */
	unsigned long changes;          /* its b_changes then */
	point_t size;
	int cols;                       /* 2 x the width, + 1 for rows of words */
	point_t line;                   /* the start of the long line */
	point_t known;                  /* lnstart is line up to here */
	point_t *rows;                  /* row starts, increasing, past line */
	int nrows, cap;
} long_line = { -1, 0, 0, 0, 0, 0, NULL, 0, 0 };

/* CHEZWEB_LONG_LINES=scan: nothing is remembered, every scan from the
 * start as before -- tests/complexity.sh compares the two displays */
static int long_line_off = -1;

static int long_line_valid(buffer_t *bp)
{
	if (long_line_off < 0) {
		const char *v = getenv("CHEZWEB_LONG_LINES");
		long_line_off = v != NULL && strcmp(v, "scan") == 0;
	}
	return !long_line_off && long_line.id == bp->b_id && long_line.changes == bp->b_changes &&
	       long_line.size == document_size(bp);
}

static void long_line_reset(buffer_t *bp, point_t line)
{
	long_line.id = bp->b_id;
	long_line.changes = bp->b_changes;
	long_line.size = document_size(bp);
	long_line.cols = -1;                    /* no rows yet */
	long_line.line = line;
	long_line.known = line;
	long_line.nrows = 0;
}

/* Reverse scan for start of logical line containing offset */
point_t lnstart(buffer_t *bp, register point_t off)
{
	register char_t *p;
	point_t from = off;
	if (long_line_valid(bp) && long_line.line < off && off <= long_line.known)
		return long_line.line;
	do
		p = ptr(bp, --off);
	while (bp->b_buf < p && *p != '\n');
	off = bp->b_buf < p ? off + 1 : 0;
	if (from - off >= LONG_LINE) {
		if (!long_line_valid(bp) || long_line.line != off) long_line_reset(bp, off);
		if (long_line.known < from) long_line.known = from;
	}
	return off;
}

/*
 * Is POS in a line of LONG_LINE bytes or more?  Such a line is wrapped at
 * the window's edge, not at words: the words are a script's (wrap_hook),
 * asked a row at a time, and the first display after M-% in one line of
 * 1.4 MB asked 17,500 rows, 25 times (188 seconds; tests/complexity.sh).
 * Emacs's so-long mode gives up more for less.
 */
static int in_long_line(buffer_t *bp, point_t pos)
{
	point_t size = document_size(bp), a = pos, b = pos;
	if (long_line_valid(bp) && long_line.line <= pos && pos <= long_line.known &&
	    long_line.known - long_line.line >= LONG_LINE)
		return 1;
	while (a > 0 && pos - a < LONG_LINE && *ptr(bp, a - 1) != '\n') a--;
	while (b < size && b - a < LONG_LINE && *ptr(bp, b) != '\n') b++;
	return b - a >= LONG_LINE;
}

/* a row start of the long line starting at START, the last known at or
 * before FINISH, or START */
static point_t long_row_before(buffer_t *bp, point_t start, point_t finish, int words)
{
	int lo = 0, hi;
	if (!long_line_valid(bp) || long_line.line != start || long_line.cols != pane_cols() * 2 + words)
		return start;
	hi = long_line.nrows;
	while (lo < hi) {                       /* the first row past FINISH */
		int mid = (lo + hi) / 2;
		if (long_line.rows[mid] <= finish) lo = mid + 1; else hi = mid;
	}
	return lo > 0 ? long_line.rows[lo - 1] : start;
}

/* ROW starts a row of the long line starting at START: kept when it is
 * LONG_STEP past the last one kept */
static void long_row_seen(buffer_t *bp, point_t start, point_t row, int words)
{
	point_t last;
	if (row - start < LONG_STEP) return;
	if (!long_line_valid(bp) || long_line.line != start || long_line.cols != pane_cols() * 2 + words) {
		if (!long_line_valid(bp) || long_line.line != start) long_line_reset(bp, start);
		long_line.cols = pane_cols() * 2 + words;   /* another width or way: other rows */
		long_line.nrows = 0;
	}
	last = long_line.nrows ? long_line.rows[long_line.nrows - 1] : start;
	if (row < last + LONG_STEP) return;
	if (long_line.nrows == long_line.cap) {
		int cap = long_line.cap ? 2 * long_line.cap : 64;
		point_t *grown = realloc(long_line.rows, (size_t) cap * sizeof *grown);
		if (grown == NULL) return;
		long_line.rows = grown;
		long_line.cap = cap;
	}
	long_line.rows[long_line.nrows++] = row;
	if (long_line.known < row) long_line.known = row;
}

/*
 * The columns the character at OFF takes when it starts at column COL,
 * as the painter draws it: a tab to the next stop of eight, a control
 * character as ^X, a combining accent none (it is drawn on the character
 * before it), a wide character (CJK, emoji) two -- width.c.
 */
static int cluster_cell_width(buffer_t *bp, point_t off);

static int cell_width(buffer_t *bp, point_t off, int col)
{
	char_t c = *ptr(bp, off);

	if (c == '\t') return 8 - (col & 7);
	if (c >= 0xC0 && utf8_size(c) > 1)
		return screen_clusters ? cluster_cell_width(bp, off) : char_width(code_point_at(bp, off));
	if (isprint(c) || c == '\n') return 1;
	return (int) strlen(screen_unctrl(c));
}

/* C-x = reports the logical line column, independent of wrapping. */
int point_column(buffer_t *bp)
{
	point_t off = lnstart(bp, bp->b_point);
	int column = 0;

	while (off < bp->b_point) {
		column += cell_width(bp, off, column);
		off += utf8_size(*ptr(bp, off));
	}
	return column;
}

/* A character that starts a row of its own: a wide one at column COL
 * would cross the right edge (terminals move it to the next row) */
static int crosses_edge(buffer_t *bp, point_t off, int col, int width)
{
	return col > 0 && width > 1 && col + width > pane_cols() && *ptr(bp, off) >= 0xC0;
}

/* The offset where the character before OFF starts (OFF > 0) */
static point_t char_before(buffer_t *bp, point_t off)
{
	point_t p = off - 1;
	int k;
	for (k = 0; k < 3 && p > 0 && (*ptr(bp, p) & 0xC0) == 0x80; k++) p--;
	return p;
}

static int regional_at(buffer_t *bp, point_t off)
{
	unsigned long cp;
	if (off >= document_size(bp) || *ptr(bp, off) < 0xC0) return 0;
	cp = code_point_at(bp, off);
	return cp >= 0x1F1E6 && cp <= 0x1F1FF;
}

/*
 * Does a character start at OFF that the cursor may stand before?  Not
 * inside what is drawn as one character (Unicode's grapheme clusters, for
 * the cases a text has): a letter and its combining accents (e + U+0301);
 * an emoji and its variation selector (U+FE0F, the red heart); emoji
 * joined by U+200D (the family 👨‍👩‍👧); a flag, two regional letters (🇧🇷),
 * paired from the start of their run.  Typing inside a flag split it into
 * two letters (Eduardo, dem-unicode.txt, 25 November 2026).
 */
int cluster_boundary(buffer_t *bp, point_t off)
{
	point_t size = document_size(bp), q;
	char_t *p;
	int run;

	if (off <= 0 || off >= size) return 1;
	p = ptr(bp, off);
	if (*p < 0xC0) return 1;                        /* ASCII, a newline */
	if (char_width(code_point_at(bp, off)) == 0) return 0;   /* an accent */
	q = char_before(bp, off);
	if (*ptr(bp, q) >= 0xC0 && code_point_at(bp, q) == 0x200D) return 0;  /* joined */
	if (!regional_at(bp, off)) return 1;
	/* a flag: the regional letters before, back to the start of their run
	   (at most 256: a run longer than that is no text) */
	for (run = 0; run < 256 && q >= 0 && regional_at(bp, q); run++) {
		if (q == 0) { run++; break; }
		q = char_before(bp, q);
	}
	return run % 2 == 0;
}

/*
 * The window and the browser draw an emoji sequence as one picture in
 * two cells (screen_clusters, set by gui.c and web/screen.c): the red
 * heart (U+2764 U+FE0F), a flag (two regional letters), a family (emoji
 * joined by U+200D).  So the first character of the sequence takes two
 * cells and the rest none.  The terminal draws them as it can (term.c):
 * one column for the heart, one for each regional letter, two for each
 * joined emoji.
 */
int screen_clusters = 0;

static int cluster_cell_width(buffer_t *bp, point_t off)
{
	unsigned long cp = code_point_at(bp, off);
	int w = char_width(cp);
	point_t size = document_size(bp), next;

	if (!cluster_boundary(bp, off)) return 0;      /* drawn with the one before */
	next = off + utf8_size(*ptr(bp, off));
	if (next < size && *ptr(bp, next) >= 0xC0) {
		unsigned long n = code_point_at(bp, next);
		if (w == 1 && n == 0xFE0F) return 2;          /* the emoji, not the text */
		if (regional_at(bp, off) && regional_at(bp, next)) return 2;   /* a flag */
	}
	return w;
}

/* After a cursor column was reached: what is drawn with the character
 * before (accents, joined emoji, a flag's second letter) belongs to it, so
 * the cursor goes past it */
static point_t past_accents(buffer_t *bp, point_t off, point_t end)
{
	char_t *p;

	while (off < end && (p = ptr(bp, off)) < bp->b_ebuf && !cluster_boundary(bp, off))
		off += utf8_size(*p);
	return off;
}

/* Is the character at OFF a combining accent (drawn on the one before)? */
int accent_at(buffer_t *bp, point_t off)
{
	char_t *p;

	return off < document_size(bp) && (p = ptr(bp, off)) < bp->b_ebuf &&
	       *p >= 0xC0 && char_width(code_point_at(bp, off)) == 0;
}

/*
 * Forward scan for start of logical line segment containing 'finish'.
 * A segment of a logical line corresponds to a physical screen line.
 */
point_t segstart(buffer_t *bp, point_t start, point_t finish)
{
	char_t *p;
	int c = 0;
	point_t scan = start;
	point_t next = wrap_row_end(bp, start);

	if (next != NOMARK) {
		/* rows of words (wrap_hook): from the last row start known
		 * before FINISH in a long line, as below */
		point_t line = start, from = long_row_before(bp, line, finish, 1);
		int crossed = 0;
		if (from != line) {
			start = from;
			next = wrap_row_end(bp, start);
			if (next == NOMARK) return start;
		}
		while (next > start && next <= finish) {
			/*
			 * The end of the text closes the last row; the cursor
			 * there is still on that row (that is where it is
			 * drawn), not on a new empty one, unless a newline
			 * ends the text.  Without this, up at the end of a
			 * wrapped file moved to the row it was already on.
			 */
			if (next == finish && finish == document_size(bp) &&
			    finish > 0 && *ptr(bp, finish - 1) != '\n')
				break;
			start = next;
			if (*ptr(bp, start - 1) == '\n') crossed = 1;
			if (!crossed) long_row_seen(bp, line, start, 1);
			next = wrap_row_end(bp, start);
			if (next == NOMARK) break;
		}
		return start;
	}
	{
		/* a long line: from the last row start known before FINISH */
		point_t line = start, from = long_row_before(bp, line, finish, 0);
		int newline = 0;
		scan = start = from;
		while (scan < finish) {
			int w;
			p = ptr(bp, scan);
			w = cell_width(bp, scan, c);
			if (*p == '\n') {
				c = 0;
				start = scan+1;
				newline = 1;
			} else if (pane_cols() <= c || crosses_edge(bp, scan, c, w)) {
				c = 0;
				start = scan;
				if (*p == '\t') w = 8;
				if (!newline) long_row_seen(bp, line, start, 0);
			}
			scan += utf8_size(*p);
			c += w;
		}
	}
	/* upup may ask about the last byte of a multi-byte character.
	 * Keep that byte on its row; never return it as a cursor position. */
	if (scan > finish) return start;
	if (c >= pane_cols()) return scan;
	/* a wide character (CJK, emoji) that would cross the right edge starts
	 * the next row (segnext breaks there): FINISH, at it, starts that row.
	 * Taken for the row before, the display reframed one row too high, and
	 * C-n onto a line whose first row ended so drew the cursor on the mode
	 * line (a line of 中 after a newline, 23 November 2026) */
	if (scan < document_size(bp) && *ptr(bp, scan) != '\n' &&
	    crosses_edge(bp, scan, c, cell_width(bp, scan, c)))
		return scan;
	return start;
}

/* Forward scan for start of logical line segment following 'finish' */
point_t segnext(buffer_t *bp, point_t start, point_t finish)
{
	char_t *p;
	int c = 0;

	point_t scan = segstart(bp, start, finish);
	point_t next = wrap_row_end(bp, scan);
	if (next != NOMARK) return next;
	for (;;) {
		int w;
		p = ptr(bp, scan);
		if (bp->b_ebuf <= p || pane_cols() <= c)
			break;
		w = cell_width(bp, scan, c);
		if (crosses_edge(bp, scan, c, w))
			break;
		scan += utf8_size(*p);
		if (*p == '\n')
			break;
		c += w;
	}
	return (p < bp->b_ebuf ? scan : pos(bp, bp->b_ebuf));
}

/* Move up one screen line */
point_t upup(buffer_t *bp, point_t off)
{
	point_t curr = lnstart(bp, off);
	point_t seg = segstart(bp, curr, off);
	if (curr < seg)
		off = segstart(bp, curr, seg-1);
	else
		off = segstart(bp, lnstart(bp,curr-1), curr-1);
	/* fold.c: over a folded heading's text, to the heading's row */
	if (bp->b_nfolds && fold_hidden(bp, off)) {
		point_t a = fold_skip_backward(bp, off);
		off = segstart(bp, lnstart(bp, a), a);
	}
	return (off);
}

/* Move down one screen line */
point_t dndn(buffer_t *bp, point_t off)
{
	point_t next = segnext(bp, lnstart(bp,off), off);
	/* fold.c: over a folded heading's text, to the row after it */
	return bp->b_nfolds ? fold_skip_forward(bp, next) : next;
}

/* Return the offset of a column on the specified line */
point_t lncolumn(buffer_t *bp, point_t offset, int column)
{
	int c = 0;
	char_t *p;
	point_t end = wrap_row_end(bp, offset);
	if (end != NOMARK) {
		/* Clamp to this visual row; count a UTF-8 character as one cell. */
		while (offset < end && (p = ptr(bp, offset)) < bp->b_ebuf &&
		       *p != '\n' && c < column) {
			int bytes = utf8_size(*p);
			int width = *p == '\r' ? 0 : cell_width(bp, offset, c);
			if (offset + bytes == end && end < document_size(bp) && *p != '\r') break;
			c += width;
			offset += bytes;
		}
		return past_accents(bp, offset, end);
	}
	while ((p = ptr(bp, offset)) < bp->b_ebuf && *p != '\n' && c < column) {
		c += cell_width(bp, offset, c);
		offset += utf8_size(*p);
	}
	return past_accents(bp, offset, document_size(bp));
}

int is_upper_or_lower(char_t c)
{
	return ( (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c == '_'));
}

int is_digit(char_t c)
{
        return (c >= '0' && c <= '9');
}

/*
 * Syntax highlighting.
 *
 * The tokenizer used to live here, driven by tables filled from femtolisp.
 * It is now written in Common Lisp (lisp/highlight.lisp).  Before a window
 * is painted we hand Lisp a copy of the text, starting a little before the
 * top of the window so that comments and strings opened above the screen
 * are recognised, and Lisp gives back one colour per byte.
 */

#define HL_LOOKBACK 16384

static char_t *hl_text = NULL;
static char_t *hl_colors = NULL;
static int hl_cap = 0;
static point_t hl_start = 0;    /* buffer offset of hl_text[0] */
static int hl_len = 0;
static int hl_active = 0;

/*
 * The start of the line holding OFF, looked for at most MAX bytes back;
 * in a longer line, OFF itself (moved back to the start of its character).
 * The highlighter reads from the start of the line before the page: in a
 * line of 10 MB, all of it, for every key (tests/complexity.sh).  It then
 * starts inside the line, HL_LOOKBACK before the page: what the colours
 * of so long a line lose is less than seconds a key.
 */
#define HL_LONG_LINE 65536
static point_t lnstart_within(buffer_t *bp, point_t off, point_t max)
{
	point_t p = off, stop = off - max;
	if (stop < 0) stop = 0;
	while (p > stop && *ptr(bp, p - 1) != '\n') p--;
	if (p == 0 || *ptr(bp, p - 1) == '\n') return p;
	while (off > 0 && (*ptr(bp, off) & 0xC0) == 0x80) off--;
	return off;
}

static void highlight_window(buffer_t *bp, int rows)
{
	point_t size = document_size(bp);
	point_t start, end, i;
	int len;

	hl_active = 0;
	start = bp->b_page - HL_LOOKBACK;
	if (start <= 0)
		start = 0;
	else
		start = lnstart_within(bp, start, HL_LONG_LINE);
	/* a screen row shows at most pane_cols() characters of up to 4 bytes each */
	end = bp->b_page + (point_t) (rows + 1) * (pane_cols() + 1) * 4;
	if (end > size) end = size;
	len = (int) (end - start);
	if (len <= 0) return;

	if (len + 1 > hl_cap) {
		hl_cap = len + 1;
		hl_text = realloc(hl_text, hl_cap);
		hl_colors = realloc(hl_colors, hl_cap);
		assert(hl_text != NULL && hl_colors != NULL);
	}
	for (i = 0; i < len; i++)
		hl_text[i] = *ptr(bp, start + i);
	hl_text[len] = '\0';
	memset(hl_colors, ID_COLOR_ALPHA, len);

	hl_start = start;
	hl_len = len;
	/* a terminal's faces are its own (terminal.c), not a language's */
	hl_active = term_faces(bp, start, hl_colors, len) || call_lisp_highlight(bp, start, hl_text, len, hl_colors);
}

static int color_at(buffer_t *bp, char_t *p)
{
	point_t off = pos(bp, p) - hl_start;
	int c;

	if (!hl_active || off < 0 || off >= hl_len)
		return is_upper_or_lower(*p) ? ID_COLOR_ALPHA : ID_COLOR_SYMBOL;
	c = hl_colors[off];
	/* the token faces, the prose faces from ID_COLOR_HEADING on, and a
	 * terminal's colours (terminal.c) */
	if (c < 1 || (c > ID_COLOR_LINK && c < ID_COLOR_TERM0) || c > ID_COLOR_LAST || c == ID_COLOR_REGION)
		c = ID_COLOR_ALPHA;
	/* A terminal's cursor cell (terminal.c) belongs to the selected
	 * window: a terminal shown in another pane drew a second cursor
	 * beside the real one (C-x 3, 15 November 2026). */
	if (c == ID_COLOR_TERM_CURSOR && paint_window != NULL && paint_window != curwp)
		c = ID_COLOR_ALPHA;
	return c;
}

/*
 * The active region (between mark and point, see mark_active) is shaded
 * in the selected window, as in Emacs.
 */
static point_t region_lo = 0, region_hi = 0;

static void set_region(window_t *wp)
{
	buffer_t *bp = wp->w_bufp;

	region_lo = region_hi = 0;
	if (wp != curwp || !mark_active || bp->b_mark == NOMARK)
		return;
	region_lo = bp->b_mark < bp->b_point ? bp->b_mark : bp->b_point;
	region_hi = bp->b_mark < bp->b_point ? bp->b_point : bp->b_mark;
}

static int face_for(buffer_t *bp, char_t *p)
{
	point_t off = pos(bp, p);

	if (off >= region_lo && off < region_hi)
		return ID_COLOR_REGION;
	if (bp->b_paren != NOPAREN && (off == bp->b_paren_at || off == bp->b_paren))
		return ID_COLOR_BRACE;
	return color_at(bp, p);
}

void display_char(buffer_t *bp, char_t *p)
{
	face_on(face_for(bp, p));
	screen_addch(*p);
	face_on(ID_COLOR_SYMBOL);
}

char *get_file_extension(char *filename)
{
	static char exts[20];

	char *dot = strrchr(filename, '.');
	if (!dot || strlen(dot) >= sizeof(exts))
		strcpy(exts, "");
	else
		strcpy(exts, dot);
	return exts;
}

/*
 * The end of the text is on the page starting at b_page, ROWS rows high:
 * on the row of the last line, or on the row after it when the text ends
 * with a newline (where the cursor is drawn).
 */
static int end_on_page(buffer_t *bp, int rows)
{
	point_t p = bp->b_page, size = visible_end(bp);   /* narrow.c */
	int row = 0;

	if (p > size) return 0;
	while (p < size) {
		point_t next = dndn(bp, p);
		if (next <= p) break;
		if (next >= size) {
			if (*ptr(bp, size - 1) == '\n') row++;
			break;
		}
		p = next;
		if (++row >= rows) return 0;
	}
	return row < rows;
}

/*
 * Point is on the page starting at b_page, ROWS rows high, counted now --
 * not from b_epage, the page's end as last drawn, which an edit since then
 * has made stale: a yank before that end pushed point past it, and the
 * window jumped to put point on its last row (Complaint 2 of 9 November
 * 2026).  The end of the text is end_on_page's case.
 */
static int point_on_page(buffer_t *bp, int rows)
{
	point_t p = bp->b_page, size = visible_end(bp), point = bp->b_point;
	int row;

	if (point < p || p > size) return 0;
	if (point >= size) return end_on_page(bp, rows);
	for (row = 0; row < rows; row++) {
		point_t next = dndn(bp, p);
		if (point < next) return 1;
		if (next <= p || next >= size) return 0;
		p = next;
	}
	return 0;
}

void display(window_t *wp, int flag)
{
	char_t *p;
	int i, j, k, nch;
	buffer_t *bp = wp->w_bufp;
	point_t wrap_end, old_page, vend, fold_b;
	int found, tries = 0, watching;

again:
	/* the backdoor's "watch page" (backdoor.c): each reason the page
	 * moves here is said, with the values that decided it */
	watching = backdoor_on && (backdoor_watch & BACKDOOR_PAGE);
	/* narrow.c: point, mark and page inside the part shown */
	if (bp->b_narrowed) narrow_clamp(bp);
	/* fold.c: point moved into folded text (a search, M-<, a script)
	 * opens the folds around it, as in Emacs; the page starts on a row
	 * that is shown */
	if (bp->b_nfolds) {
		if (fold_hidden(bp, bp->b_point)) fold_reveal(bp, bp->b_point);
		if (fold_hidden(bp, bp->b_page)) {
			point_t a = fold_skip_backward(bp, bp->b_page);
			bp->b_page = segstart(bp, lnstart(bp, a), a);
		}
	}
	vend = visible_end(bp);
	old_page = bp->b_page;

	/* Recompute the visual row start after resizing or editing. */
	if (wrap_row_end(bp, bp->b_page) != NOMARK)
		bp->b_page = segstart(bp, lnstart(bp, bp->b_page), bp->b_page);
	if (bp->b_narrowed && bp->b_page < visible_start(bp)) bp->b_page = visible_start(bp);
	if (watching && bp->b_page != old_page)
		backdoor_note("  display %s: page %ld -> %ld, the start of its wrapped row",
			      bp->b_bname, (long) old_page, (long) bp->b_page);
	old_page = bp->b_page;

	/* find start of screen, handle scroll up off page or top of file  */
	/* point is always within b_page and b_epage */
	if (bp->b_point < bp->b_page)
		bp->b_page = segstart(bp, lnstart(bp,bp->b_point), bp->b_point);
	if (bp->b_narrowed && bp->b_page < visible_start(bp)) bp->b_page = visible_start(bp);
	if (watching && bp->b_page != old_page)
		backdoor_note("  display %s: page %ld -> %ld, point %ld was above the page",
			      bp->b_bname, (long) old_page, (long) bp->b_page, (long) bp->b_point);
	old_page = bp->b_page;

	/* reframe when scrolled off bottom -- unless point is still on the
	 * page, counted now: after an edit (a yank) the page's end as last
	 * drawn is stale (Complaint 2 of 9 November 2026); and point at the
	 * end of the text, that end on the page -- a click below the text of
	 * a window scrolled past it (the ghost window of 8 November 2026) --
	 * keeps the window as it is, as in Emacs */
	if (bp->b_epage <= bp->b_point &&
	    (bp->b_changes == bp->b_drawn
	     /* nothing changed since b_epage was drawn: it is right, and
	      * only the end of the text on the page keeps the window */
	     ? !(bp->b_point == vend && end_on_page(bp, wp->w_rows))
	     /* it may be stale: count the rows (Complaint 2) */
	     : !point_on_page(bp, wp->w_rows))) {
		/* Find end of screen plus one. */
		bp->b_page = dndn(bp, bp->b_point);
		/* if we scoll to EOF we show 1 blank line at bottom of screen */
		if (vend <= bp->b_page) {
			bp->b_page = vend;
			i = wp->w_rows - 1;
		} else {
			i = wp->w_rows - 0;
		}
		/* Scan backwards the required number of lines. */
		while (0 < i--)
			bp->b_page = upup(bp, bp->b_page);
		if (bp->b_narrowed && bp->b_page < visible_start(bp)) bp->b_page = visible_start(bp);
		if (watching)
			backdoor_note("  display %s: page %ld -> %ld, point %ld at or past the page's end %ld (as last drawn): point on the last row",
				      bp->b_bname, (long) old_page, (long) bp->b_page, (long) bp->b_point, (long) bp->b_epage);
	}

	highlight_window(bp, wp->w_rows);
	set_region(wp);

	screen_move(wp->w_top, window_left(wp)); /* start from top of window */
	i = wp->w_top;
	j = 0;
	bp->b_epage = bp->b_page;
	wrap_end = wrap_row_end(bp, bp->b_epage);
	found = 0;

	/* paint screen from top of page until we hit maxline */
	while (1) {
		/* reached point - store the cursor position */
		if (bp->b_point == bp->b_epage && i < wp->w_top + wp->w_rows) {
			found = 1;
			bp->b_row = i;
			bp->b_col = wrap_end != NOMARK && j >= pane_cols() ? pane_cols() - 1 : j;
		}
		p = ptr(bp, bp->b_epage);
		/*
		 * The guard: point inside a multi-byte character (a byte
		 * offset computed by a script, say) moves to the start of
		 * that character, where the cursor is drawn.  Lost, the
		 * cursor made the window reframe: the jump of 7 November 2026.
		 */
		if (!found && bp->b_epage < bp->b_point && p < bp->b_ebuf &&
		    bp->b_point < bp->b_epage + utf8_size(*p)) {
			if (backdoor_on)
				backdoor_note("guard: point %ld was inside the character at %ld",
					      (long) bp->b_point, (long) bp->b_epage);
			bp->b_point = bp->b_epage;
			found = 1;
			bp->b_row = i;
			bp->b_col = wrap_end != NOMARK && j >= pane_cols() ? pane_cols() - 1 : j;
		}
		nch = 1;
		if (wp->w_top + wp->w_rows <= i || bp->b_ebuf <= p ||
		    (bp->b_narrowed && vend <= bp->b_epage))   /* maxline; narrow.c */
			break;
		/* fold.c: a folded heading -- "..." ends its row, and the
		 * hidden text is skipped */
		if (bp->b_nfolds && (fold_b = fold_end_at(bp, bp->b_epage)) != NOMARK) {
			face_on(ID_COLOR_SYMBOL);
			if (j + 3 <= pane_cols()) { screen_addstr("..."); j += 3; }
			if (j < pane_cols()) clear_pane_line(j);
			j = 0;
			++i;
			screen_move(i, window_left(wp));
			bp->b_epage = fold_b + 1;
			if (wrap_end != NOMARK) wrap_end = wrap_row_end(bp, bp->b_epage);
			continue;
		}
		if (wrap_end != NOMARK && *p == '\n') {
			/* The row-end handling below clears this row once. */
		} else if (wrap_end != NOMARK && j >= pane_cols()) {
			/* A word-wrapped row may end with spaces hanging past the
			 * right edge, as in Emacs; they take no cell. */
			nch = *p == '\r' ? 1 : utf8_size(*p);
		} else if (*p != '\r') {
			nch = utf8_size(*p);
			if ( nch > 1) {
				int w = cell_width(bp, bp->b_epage, j);
				/* a wide character that would cross the edge starts the
				 * next row, as the terminal draws it */
				if (wrap_end == NOMARK && crosses_edge(bp, bp->b_epage, j, w)) {
					clear_pane_line(j);
					j = 0;
					screen_move(++i, window_left(wp));
					if (bp->b_point == bp->b_epage) {
						bp->b_row = i;
						bp->b_col = 0;
					}
					if (wp->w_top + wp->w_rows <= i)
						break;
				}
				j += w;	/* 0 for an accent, drawn on the cell before */
				face_on(face_for(bp, p));
				display_utf8(bp, *p, nch);
				face_on(ID_COLOR_SYMBOL);
			} else if ((wrap_end != NOMARK || side_by_side()) && *p == '\t') {
				int spaces = 8 - (j & 7);
				if (spaces > pane_cols() - j) spaces = pane_cols() - j;
				face_on(face_for(bp, p));
				while (spaces-- > 0) { screen_addch(' '); ++j; }
				face_on(ID_COLOR_SYMBOL);
			} else if (side_by_side() && *p == '\n') {
				clear_pane_line(j);
			} else if (isprint(*p) || *p == '\t' || *p == '\n') {
				j += *p == '\t' ? 8-(j&7) : 1;
				display_char(bp, p);
			} else {
				const char *ctrl = screen_unctrl(*p);
				if (wrap_end != NOMARK || side_by_side()) {
					while (*ctrl && j < pane_cols()) { screen_addch(*ctrl++); ++j; }
				} else {
					j += (int) strlen(ctrl);
					screen_addstr(ctrl);
				}
			}
		}
		if (wrap_end != NOMARK) {
			bp->b_epage += nch;
			/* The last row of a file that does not end in a newline keeps
			 * the cursor after its last character, not on a new row. */
			if (bp->b_epage >= wrap_end &&
			    (bp->b_epage < vend || *p == '\n')) {
				if (j < pane_cols()) clear_pane_line(j);
				j = 0;
				++i;
				screen_move(i, window_left(wp));
				wrap_end = wrap_row_end(bp, bp->b_epage);
			}
			continue;
		}
		if (*p == '\n' || pane_cols() <= j) {
			j -= pane_cols();
			if (j < 0)
				j = 0;
			++i;
			if (side_by_side()) screen_move(i, window_left(wp));
		}
		bp->b_epage = bp->b_epage + nch;
	}

	/* Point was not on the page a command left (it moved point past the
	 * page's end): show it, rather than put the cursor at a row kept from
	 * before, outside the window -- the mode line or the minibuffer. */
	if (!found && tries++ == 0) {
		if (backdoor_on)
			backdoor_note("reframe: point %ld not on the page from %ld to %ld",
				      (long) bp->b_point, (long) bp->b_page, (long) bp->b_epage);
		bp->b_epage = bp->b_point;
		goto again;
	}

	/* replacement for clrtobot() to bottom of window */
	for (k=i; k < wp->w_top + wp->w_rows; k++) {
		screen_move(k, window_left(wp) + j); /* clear from very last char not start of line */
		clear_pane_line(j);
		j = 0; /* thereafter start of line */
	}

	bp->b_drawn = bp->b_changes;    /* b_epage is now this text's */
	b2w(wp); /* save buffer stuff on window */
	modeline(wp);
	if (wp == curwp && flag) {
		dispmsg();
		screen_move(bp->b_row, window_left(wp) + bp->b_col); /* set cursor */
		screen_refresh();
	}
	wp->w_update = FALSE;
}

/*
 * work out number of bytes based on first byte 
 *
 * 1 byte utf8 starts 0xxxxxxx  00 - 7F : 000 - 127
 * 2 byte utf8 starts 110xxxxx  C0 - DF : 192 - 223
 * 3 byte utf8 starts 1110xxxx  E0 - EF : 224 - 239
 * 4 byte utf8 starts 11110xxx  F0 - F7 : 240 - 247
 *
 */
int utf8_size(char_t c)
{
	if (c >= 192 && c < 224) {
		return 2; // 2 top bits set mean 2 byte utf8 char
	} else if (c >= 224 && c < 240) {
		return 3; // 3 top bits set mean 3 byte utf8 char
	} else if (c >= 240 && c < 248) {
		return 4; // 4 top bits set mean 4 byte utf8 char
	}

	return 1; /* if in doubt it is 1 */
}

void display_utf8(buffer_t *bp, char_t c, int n)
{
	char sbuf[6];
	int i = 0;

	for (i=0; i<n; i++) {
		sbuf[i] = *ptr(bp, bp->b_epage + i);
	}
	sbuf[n] = '\0';
	screen_addstr(sbuf);
}

/*
 * The mode line:
 *   SBEmacs: Ctrl-h for help == file.c*, L. 3 == Ctrl c r calls Claude; ...
 * (== in the selected window, -- in the others; * when modified).
 * The two hints can be changed from Lisp (set-mode-line-hints).
 */
static char modeline_help[128] = "Ctrl-h for help";
static char modeline_tail[128] = "Ctrl c r calls Claude; Ctrl c g calls GPT";

void fe_set_modeline_hints(char *help, char *tail)
{
	safe_strncpy(modeline_help, help, sizeof(modeline_help));
	safe_strncpy(modeline_tail, tail, sizeof(modeline_tail));
	mark_all_windows();
}

/*
 * A buffer can have hints of its own in place of the tail, e.g. the
 * assistant's answer: "C-c y inserts the code and closes this window".
 */
#define MAX_BUFFER_HINTS 16

static struct {
	char name[NBUFN];
	char hint[128];
} buffer_hints[MAX_BUFFER_HINTS];

/* HINT for the mode line of buffer NAME; an empty HINT removes it */
void fe_set_buffer_hint(char *name, char *hint)
{
	int i, free_slot = -1;

	for (i = 0; i < MAX_BUFFER_HINTS; i++) {
		if (buffer_hints[i].name[0] != '\0' && strncmp(buffer_hints[i].name, name, NBUFN - 1) == 0)
			break;
		if (buffer_hints[i].name[0] == '\0' && free_slot < 0)
			free_slot = i;
	}
	if (i == MAX_BUFFER_HINTS)
		i = free_slot;
	if (i < 0)
		return;
	if (hint[0] == '\0') {
		buffer_hints[i].name[0] = '\0';
	} else {
		safe_strncpy(buffer_hints[i].name, name, NBUFN);
		safe_strncpy(buffer_hints[i].hint, hint, sizeof(buffer_hints[i].hint));
	}
	mark_all_windows();
}

/* the buffer's own hint, or NULL */
static char *buffer_hint(buffer_t *bp)
{
	int i;
	for (i = 0; i < MAX_BUFFER_HINTS; i++)
		if (buffer_hints[i].name[0] != '\0' && strcmp(buffer_hints[i].name, bp->b_bname) == 0)
			return buffer_hints[i].hint;
	return NULL;
}

/*
 * The mode line is written in Lisp (lisp/extensions/menu.lisp): for each
 * window, the hook below returns its pieces, and C only paints them.  A
 * piece is three fields separated by US (0x1F), the pieces by RS (0x1E):
 *
 *     face  id  text          e.g.  "15" "3" "[SAVE]"
 *
 * FACE is an ID_COLOR_* number; ID, when not 0, makes the piece a button:
 * C remembers where it is, lights it while it is pressed, and on release
 * raises the "menu" event with the ID.  Without the hook (or when it
 * fails), the C mode line below is drawn.
 */
typedef int (*fe_modeline_hook_t)(const char *name, const char *fname, const char *bname,
				  int line, int flags, int cols, char *out, int outlen);
static fe_modeline_hook_t modeline_hook = NULL;

void fe_set_modeline_hook(fe_modeline_hook_t hook)
{
	modeline_hook = hook;
	mark_all_windows();
}

#define MAX_MENU 32
#define MAX_MENU_ROWS 64

static int pressed_row = -1, pressed_id = -1;

static struct {
	int row, left, n;                     /* row -1: a free entry */
	short start[MAX_MENU], end[MAX_MENU];   /* columns, end excluded */
	int id[MAX_MENU];
} menu_rows[MAX_MENU_ROWS];

/* the entry of ROW, emptied, or -1 when the table is full */
static int menu_row_entry(int row, int left)
{
	static int cleared = 0;
	int i, free_slot = -1;

	if (!cleared) {
		for (i = 0; i < MAX_MENU_ROWS; i++) menu_rows[i].row = -1;
		cleared = 1;
	}
	for (i = 0; i < MAX_MENU_ROWS; i++) {
		if (menu_rows[i].row == row && menu_rows[i].left == left) break;
		if (menu_rows[i].row < 0 && free_slot < 0) free_slot = i;
	}
	if (i == MAX_MENU_ROWS) i = free_slot;
	if (i >= 0) {
		menu_rows[i].row = row;
		menu_rows[i].left = left;
		menu_rows[i].n = 0;
	}
	return i;
}

/* the id of the button at ROW, COL, or -1 */
int menu_hit(int row, int col)
{
	window_t *wp;
	int i, k;

	/* the row must still be a mode line */
	for (wp = wheadp; wp != NULL; wp = wp->w_next)
		if (wp->w_top + wp->w_rows == row && col >= window_left(wp) && col < window_left(wp) + window_width(wp)) break;
	if (wp == NULL) return -1;
	for (i = 0; i < MAX_MENU_ROWS; i++)
		if (menu_rows[i].row == row && menu_rows[i].left == window_left(wp))
			for (k = 0; k < menu_rows[i].n; k++)
				if (col >= menu_rows[i].start[k] && col < menu_rows[i].end[k])
					return menu_rows[i].id[k];
	return -1;
}

/* light the button ID of the mode line at ROW; menu_press(-1, -1): none */
void menu_press(int row, int id)
{
	pressed_row = row;
	pressed_id = id;
	mark_all_windows();
}

/* add the UTF-8 text S at the cursor, at most up to column COLS; N counts
 * the columns used so far */
static void add_cells(const char *s, int *n, int cols)
{
	size_t length = strlen(s);
	size_t i = 0;
	int k = *n;
	while (i < length) {
		int bytes = utf8_size((unsigned char)s[i]);
		if (bytes < 1 || (size_t)bytes > length - i) bytes = 1;
		unsigned long cp = (unsigned char)s[i];
		if (bytes > 1) {
			cp &= (1u << (7 - bytes)) - 1;
			for (int j = 1; j < bytes; j++)
				cp = (cp << 6) | ((unsigned char)s[i + j] & 63);
		}
		int width = char_width(cp);
		if (width < 0) width = 1;
		if (k + width > cols || (width == 0 && k == 0)) break;
		char cell[5];
		memcpy(cell, s + i, bytes);
		cell[bytes] = 0;
		screen_addstr(cell);
		i += bytes;
		k += width;
	}
	*n = k;
}

/* paint the pieces in OUT (see above) on ROW; E: its menu_rows entry */
static void paint_pieces(char *out, int row, int e, int cols, char lch)
{
	char *piece = out;
	int n = 0;

	while (piece != NULL && *piece != '\0') {
		char *next = strchr(piece, '\x1e');
		char *f2, *f3;
		int face, id;

		if (next) *next++ = '\0';
		f2 = strchr(piece, '\x1f');
		f3 = f2 ? strchr(f2 + 1, '\x1f') : NULL;
		if (f3 != NULL) {
			*f2 = '\0';
			*f3 = '\0';
			face = atoi(piece);
			id = atoi(f2 + 1);
			if (face < 1 || face > ID_COLOR_MENU_PRESSED) face = ID_COLOR_MODELINE;
			if (id > 0 && row == pressed_row && id == pressed_id)
				face = ID_COLOR_MENU_PRESSED;
			face_on(face);
			if (id > 0 && e >= 0 && menu_rows[e].n < MAX_MENU) {
				int k = menu_rows[e].n++;
				menu_rows[e].start[k] = (short) (menu_rows[e].left + n);
				menu_rows[e].id[k] = id;
				add_cells(f3 + 1, &n, cols);
				menu_rows[e].end[k] = (short) (menu_rows[e].left + n);
			} else {
				add_cells(f3 + 1, &n, cols);
			}
		}
		piece = next;
	}
	face_on(ID_COLOR_MODELINE);
	for (; n < cols; n++)
		screen_addch(lch);
	face_on(ID_COLOR_SYMBOL);
}

/* 1-based line number of offset OFF */
int line_number(buffer_t *bp, point_t off)
{
	point_t gap = bp->b_gap - bp->b_buf;
	char_t *p, *end;
	int n = 1;

	if (off > document_size(bp)) off = document_size(bp);
	end = bp->b_buf + (off < gap ? off : gap);
	for (p = bp->b_buf; p < end; p++)
		if (*p == '\n') n++;
	if (off > gap) {
		end = bp->b_egap + (off - gap);
		for (p = bp->b_egap; p < end; p++)
			if (*p == '\n') n++;
	}
	return n;
}

void modeline(window_t *wp)
{
	int n, cols = window_width(wp);
	char lch, mch, och;
	char *hint;
	static char modeline_buf[1024];
	char *name = get_buffer_modeline_name(wp->w_bufp);
	point_t point = (wp == curwp) ? wp->w_bufp->b_point : wp->w_point;

	if (wp == curwp)
		screen_set_title(wp->w_bufp->b_fname[0] ? wp->w_bufp->b_fname : wp->w_bufp->b_bname);
	face_on(ID_COLOR_MODELINE);
	screen_move(wp->w_top + wp->w_rows, window_left(wp));
	lch = (wp == curwp ? '=' : '-');
	mch = (wp->w_bufp->b_flags & B_READONLY) ? '%' :
	      ((wp->w_bufp->b_flags & B_MODIFIED) && !(wp->w_bufp->b_flags & B_SPECIAL) ? '*' : lch);
	och = ((wp->w_bufp->b_flags & B_OVERWRITE) ? 'O' : lch);

	/*
	 * a * after the name: modified (**: and not auto-saved, backup.c);
	 * [overwrite]: overwrite mode.  A
	 * buffer with a hint of its own (the assistants' windows) shows
	 * only that, to stay short:
	 *   SBEmacs: *discussion*, L. 8 == C-c r send; C-c t code-tangle
	 */
	{
		int row = wp->w_top + wp->w_rows;
		int e = menu_row_entry(row, window_left(wp));
		static char pieces[4096];
		int flags = (wp == curwp ? 1 : 0)
			| ((wp->w_bufp->b_flags & B_MODIFIED) ? 2 : 0)
			| ((wp->w_bufp->b_flags & B_OVERWRITE) ? 4 : 0)
			| ((wp->w_bufp->b_flags & B_SPECIAL) ? 8 : 0)
			| ((wp->w_bufp->b_flags & B_READONLY) ? 16 : 0)
			| (backdoor_on ? 32 : 0)
			| (wp->w_bufp->b_narrowed ? 64 : 0)   /* narrow.c */
			| (autosave_unprotected(wp->w_bufp) ? 512 : 0);  /* backup.c: ** */
		int ts = term_state(wp->w_bufp);       /* terminal.c */
		if (ts == 1 || ts == 2) flags = (flags & ~16) | (ts == 2 ? 256 : 128);

		if (modeline_hook != NULL &&
		    modeline_hook(name, wp->w_bufp->b_fname, wp->w_bufp->b_bname,
				  (int) (line_number(wp->w_bufp, point) + wp->w_bufp->b_line_base), flags, cols,
				  pieces, (int) sizeof(pieces)) > 0) {
			paint_pieces(pieces, row, e, cols, lch);
			return;
		}
	}
	hint = buffer_hint(wp->w_bufp);
	if (hint != NULL)
		snprintf(modeline_buf, sizeof(modeline_buf), "Chezemax: %s%s%s, L. %d%s %c%c %s ",
			 name, mch == '*' ? (autosave_unprotected(wp->w_bufp) ? "**" : "*") : "", och == 'O' ? " [overwrite]" : "",
			 (int) (line_number(wp->w_bufp, point) + wp->w_bufp->b_line_base), backdoor_on ? " B/D" : "", lch, lch, hint);
	else
		snprintf(modeline_buf, sizeof(modeline_buf), "Chezemax: %s %c%c %s%s%s, L. %d%s %c%c %s ",
			 modeline_help, lch, lch, name, mch == '*' ? (autosave_unprotected(wp->w_bufp) ? "**" : "*") : "",
			 och == 'O' ? " [overwrite]" : "",
			 (int) (line_number(wp->w_bufp, point) + wp->w_bufp->b_line_base), backdoor_on ? " B/D" : "", lch, lch, modeline_tail);
	/* too wide: "Ctrl-h" becomes "C-h", "Ctrl c r" "C-c r", then the end is cut */
	if ((int) strlen(modeline_buf) > cols) {
		char *p;
		while ((p = strstr(modeline_buf, "Ctrl-")) != NULL)
			memmove(p + 1, p + 4, strlen(p + 4) + 1);
		while ((p = strstr(modeline_buf, "Ctrl ")) != NULL) {
			memmove(p + 1, p + 4, strlen(p + 4) + 1);
			p[1] = '-';
		}
	}
	n = 0;
	add_cells(modeline_buf, &n, cols);

	for (; n < cols; n++)
		screen_addch(lch);
	face_on(ID_COLOR_SYMBOL);
}

void dispmsg()
{
	screen_move(MSGLINE, 0);
	if (msgflag) {
		screen_addstr(msgline);
		msgflag = FALSE;
	}
	screen_clrtoeol();
}

void clear_message_line()
{
	ZERO_STRING(msgline);
	msgflag = FALSE;
	screen_move(MSGLINE, 0);
	screen_clrtoeol();
}

void display_prompt_and_response(char *prompt, char *response)
{
	screen_mvaddstr(MSGLINE, 0, prompt);
	/* if we have a value print it and go to end of it */
	if (response[0] != '\0')
		screen_addstr(response);
	screen_clrtoeol();
}

void update_display()
{
	static int last_cols;
	window_t *wp;
	buffer_t *bp;

	/* A prompt may consume a resize key after the backend has resized.
	 * Check the pane layout before drawing, including during prompts. */
	for (wp = wheadp; wp->w_next != NULL; wp = wp->w_next)
		;
	if (wp->w_top + wp->w_rows + 2 != screen_rows() ||
	    (side_by_side() && last_cols != screen_cols())) {
		relayout_windows();
		screen_clear();
	}

	last_cols = screen_cols();
	bp = curwp->w_bufp;
	bp->b_cpoint = bp->b_point; /* cpoint only ever set here */
	screen_cursor_shown(!term_owns_cursor(bp));   /* terminal.c draws a shell's cursor */

	/* only one window */
	if (wheadp->w_next == NULL) {
		display(curwp, TRUE);
		screen_refresh();
		bp->b_psize = bp->b_size;
		return;
	}

	paint_window = curwp;
	display(curwp, FALSE); /* this is key, we must call our win first to get accurate page and epage etc */

	/* never curwp,  but same buffer in different window or update flag set*/
	for (wp=wheadp; wp != NULL; wp = wp->w_next) {
		if (wp != curwp && (wp->w_bufp == bp || wp->w_update)) {
			w2b(wp);
			paint_window = wp;
			display(wp, FALSE);
		}
	}

	paint_window = NULL;
	if (side_by_side()) {
		for (int row = 0; row < screen_rows() - 1; row++) {
			screen_move(row, window_left(wheadp->w_next) - 1);
			screen_addch('|');
		}
	}

	/* now display our window and buffer */
	w2b(curwp);
	dispmsg();
	screen_move(curwp->w_row, window_left(curwp) + (curwp->w_col < window_width(curwp) ? curwp->w_col : window_width(curwp) - 1)); /* set cursor for curwp */
	screen_refresh();
	bp->b_psize = bp->b_size;  /* now safe to save previous size for next time */
}

void w2b(window_t *w)
{
	w->w_bufp->b_point = w->w_point;
	w->w_bufp->b_page = w->w_page;
	w->w_bufp->b_epage = w->w_epage;
	w->w_bufp->b_row = w->w_row;
	w->w_bufp->b_col = w->w_col;
	/* the window's point and page have followed every change of the text
	   (record_change, undo.c): nothing to fix up here */
}

void b2w(window_t *w)
{
	w->w_point = w->w_bufp->b_point;
	w->w_page = w->w_bufp->b_page;
	w->w_epage = w->w_bufp->b_epage;
	w->w_row = w->w_bufp->b_row;
	w->w_col = w->w_bufp->b_col;
	w->w_bufp->b_size = (w->w_bufp->b_ebuf - w->w_bufp->b_buf) - (w->w_bufp->b_egap - w->w_bufp->b_gap);
}

/*
 * save buffer data on all windows that reference this buffer
 * special behaviour for where we want to see updates in real time
 * (for example *messages* buffer)
 */
void b2w_all_windows(buffer_t *bp)
{
	window_t *wp;

	for (wp=wheadp; wp != NULL; wp = wp->w_next) {
		if (wp->w_bufp == bp) {
			b2w(wp);
		}
	}
}

/*
 * Move the cursor to the buffer position shown at screen ROW, COL (a
 * mouse click).  Clicking in another window selects it.  The walk mirrors
 * the painting loop in display().
 */
/* select the window shown at screen ROW (its text or its mode line),
 * without moving any cursor; FALSE when no window is there */
int select_screen_window(int row, int col)
{
	window_t *wp;

	for (wp = wheadp; wp != NULL; wp = wp->w_next)
		if (row >= wp->w_top && row <= wp->w_top + wp->w_rows &&
		    col >= window_left(wp) && col < window_left(wp) + window_width(wp))
			break;
	if (wp == NULL)
		return FALSE;
	if (wp != curwp) {
		curwp->w_update = TRUE;
		curwp = wp;
		curbp = wp->w_bufp;
		if (curbp->b_cnt > 1)
			w2b(curwp);
	}
	return TRUE;
}

int goto_screen_position(int row, int col)
{
	window_t *wp;

	/* a window's text and its mode line below it */
	for (wp = wheadp; wp != NULL; wp = wp->w_next)
		if (row >= wp->w_top && row <= wp->w_top + wp->w_rows &&
		    col >= window_left(wp) && col < window_left(wp) + window_width(wp))
			break;
	if (wp == NULL)
		return FALSE;

	if (wp != curwp) {
		curwp->w_update = TRUE;
		curwp = wp;
		curbp = wp->w_bufp;
		if (curbp->b_cnt > 1)
			w2b(curwp);
	}
	if (row == wp->w_top + wp->w_rows)  /* the mode line selects only */
		return FALSE;
	return window_position(wp, row, col);
}

/*
 * Move the cursor of the current window WP to screen ROW, COL; rows
 * outside the window are taken as its first or last row (no scrolling).
 */
int window_position(window_t *wp, int row, int col)
{
	buffer_t *bp;
	point_t p, end;
	int i, j, w;
	char_t *c;

	if (row < wp->w_top) row = wp->w_top;
	if (row >= wp->w_top + wp->w_rows) row = wp->w_top + wp->w_rows - 1;
	col -= window_left(wp);
	if (col >= window_width(wp)) col = window_width(wp) - 1;
	if (col < 0) col = 0;
	bp = curbp;
	end = document_size(bp);
	p = bp->b_page;
	i = wp->w_top;
	j = 0;

	if (wrap_row_end(bp, p) != NOMARK) {
		while (i < row && p < end) {
			point_t next = wrap_row_end(bp, p);
			if (next == NOMARK || next <= p) break;
			p = next;
			++i;
		}
		bp->b_point = lncolumn(bp, p, col);
		return TRUE;
	}
	while (p < end) {
		c = ptr(bp, p);
		if (*c == '\t')
			w = 8 - (j & 7);
		else if (*c == '\n' || *c == '\r')
			w = 1;
		else
			w = cell_width(bp, p, j);
		if (crosses_edge(bp, p, j, w)) {
			j = 0;
			++i;
		}

		if (i == row && (col < j + w || *c == '\n'))
			break;
		if (i > row)
			break;

		p += (*c >= 0x80) ? utf8_size(*c) : 1;
		j += w;
		if (*c == '\n' || pane_cols() <= j) {
			j -= pane_cols();
			if (j < 0 || *c == '\n')
				j = 0;
			++i;
		}
	}
	bp->b_point = p;
	return TRUE;
}
