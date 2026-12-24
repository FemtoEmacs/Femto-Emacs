/*
 * interface.c, SBEmacs
 *
 * The bridge between the C editor core and SBCL.
 *
 * In the original FemtoEmacs the editor embedded femtolisp.  Here the roles
 * are reversed: SBCL is the host process.  It loads this library with
 * sb-alien:load-shared-object, installs three callbacks with fe_set_hooks()
 * and then calls fe_main().
 *
 *   Lisp -> C : every function in this file whose name starts with fe_
 *   C -> Lisp : the three hooks below
 *
 * Only fe_* symbols are meant to be called from Lisp; the editor's internal
 * names (left, right, copy, ...) are too generic to look up safely in a
 * process that also contains the SBCL runtime.
 */

#include "header.h"
#include "highlight.h"

/* ------------------------------------------------------------------ */
/* Hooks installed by Lisp                                             */
/* ------------------------------------------------------------------ */

/* evaluate EXPR, write the printed result (NUL terminated) into OUT */
typedef int (*fe_eval_hook_t)(const char *expr, char *out, int outlen);

/*
 * generic notification: ("key" "C-x C-b"), ("kill" "*scratch*"),
 * ("startup" ""), ("colors" "256"), ("self-insert" "\t").  Returns
 * non-zero when Lisp handled the event (for self-insert: the key was
 * consumed, e.g. TAB indented the line, so C must not insert it).
 */
typedef int (*fe_event_hook_t)(const char *event, const char *arg);

/*
 * syntax highlighting: given the buffer's file and buffer names and LEN
 * bytes of text starting at buffer offset START, fill COLORS[0..LEN-1]
 * with one of the ID_COLOR_* values
 */
typedef void (*fe_highlight_hook_t)(const char *fname, const char *bname, long start,
				    const char_t *text, int len, char_t *colors);

static fe_eval_hook_t      eval_hook      = NULL;
static fe_event_hook_t     event_hook     = NULL;
static fe_highlight_hook_t highlight_hook = NULL;

void fe_set_hooks(fe_eval_hook_t ev, fe_event_hook_t evt, fe_highlight_hook_t hl)
{
	eval_hook = ev;
	event_hook = evt;
	highlight_hook = hl;
}

/* evaluate a string of Lisp; result goes to out */
void call_lisp(char *expr, char *out, int outlen)
{
	if (outlen <= 0) return;
	out[0] = '\0';
	if (eval_hook == NULL) {
		safe_strncpy(out, "Lisp not available", outlen);
		return;
	}
	(void) eval_hook(expr, out, outlen);
	out[outlen - 1] = '\0';
}

/* Is there a Scheme runtime to send events to? */
int lisp_events_present(void) { return event_hook != NULL; }

int call_lisp_event(char *event, char *arg)
{
	if (event_hook != NULL)
		return event_hook(event, arg == NULL ? "" : arg);
	return 0;
}

/*
 * Ask Lisp for the colours of LEN bytes of TEXT.  Returns 0 when there is no
 * highlighter, in which case the caller uses the default colour.
 */
int call_lisp_highlight(buffer_t *bp, point_t start, char_t *text, int len, char_t *colors)
{
	if (highlight_hook == NULL || len <= 0)
		return 0;
	highlight_hook(bp->b_fname, bp->b_bname, (long) start, text, len, colors);
	return 1;
}

/* ------------------------------------------------------------------ */
/* Colours, settable from Lisp before fe_main() starts curses           */
/* ------------------------------------------------------------------ */

/*
 * Each face (ID_COLOR_*) has a foreground, a background and attributes.
 * -1 means the terminal's own default colour.  Using the terminal's
 * background (instead of forcing black, as FemtoEmacs did) keeps the
 * terminal's cursor visible on light and dark themes alike.
 *
 * The default theme is chosen when curses starts, because only then do we
 * know whether the terminal has 256 colours.  Faces set from Lisp before
 * that are remembered and applied on top of it.
 */

#define FE_MAX_COLOR 127        /* ID_COLOR_LAST: terminal.c's faces from 34 */

/* attribute bits used by fe_set_color: the same as SCR_* in screen.h */
#define FE_BOLD      SCR_BOLD
#define FE_UNDERLINE SCR_UNDERLINE
#define FE_REVERSE   SCR_REVERSE
#define FE_DIM       SCR_DIM
#define FE_ITALIC    SCR_ITALIC

/* basic colour numbers (the xterm palette) */
enum { C_BLACK, C_RED, C_GREEN, C_YELLOW, C_BLUE, C_MAGENTA, C_CYAN, C_WHITE };

static long  color_fg[FE_MAX_COLOR + 1];
static long  color_bg[FE_MAX_COLOR + 1];
static int   color_attr[FE_MAX_COLOR + 1];
static long  user_fg[FE_MAX_COLOR + 1];
static long  user_bg[FE_MAX_COLOR + 1];
static int   user_attr[FE_MAX_COLOR + 1];
static int   user_set[FE_MAX_COLOR + 1];
static int   colors_ready = 0;

static void face(int id, long fg, long bg, int attr)
{
	color_fg[id] = fg;
	color_bg[id] = bg;
	color_attr[id] = attr;
}

/* a fallback in case lisp/theme.lisp is missing or broken */
static void default_theme(int many_colors)
{
	int i;
	/* the faces terminal.c made (from ID_COLOR_TERM_POOL) keep their colours */
	for (i = 0; i < ID_COLOR_TERM_POOL; i++)
		face(i, -1, -1, 0);

	face(ID_COLOR_MODELINE, -1, -1, FE_REVERSE);
	face(ID_COLOR_BRACE, C_BLACK, C_CYAN, 0);
	face(ID_COLOR_REGION, -1, -1, FE_REVERSE);
	face(ID_COLOR_HEADING, -1, -1, FE_BOLD);
	face(ID_COLOR_EMPHASIS, -1, -1, FE_ITALIC);
	face(ID_COLOR_STRONG, -1, -1, FE_BOLD);
	face(ID_COLOR_STRIKE, -1, -1, SCR_STRIKE);
	face(ID_COLOR_LINK, -1, -1, FE_UNDERLINE);
	face(ID_COLOR_GRAMMAR, -1, -1, FE_UNDERLINE);
	face(ID_COLOR_GRAMMAR_NODE, -1, -1, FE_REVERSE);
	/* a terminal's colours (terminal.c): the 16 ANSI colours, the bright
	 * eight as the eight in bold where the terminal has only eight */
	for (i = 0; i < 16; i++)
		if (i < 8 || screen_colors() >= 16)
			face(ID_COLOR_TERM0 + i, i, -1, 0);
		else
			face(ID_COLOR_TERM0 + i, i - 8, -1, FE_BOLD);
	face(ID_COLOR_TERM_REVERSE, -1, -1, FE_REVERSE);
	/* M-x term's cursor: black on orange, seen on white and on black */
	face(ID_COLOR_TERM_CURSOR, C_BLACK, many_colors ? 208 : C_YELLOW, 0);

	if (many_colors) {
		face(ID_COLOR_KEYWORD,  127, -1, FE_BOLD);  /* purple */
		face(ID_COLOR_DIGITS,   166, -1, 0);        /* orange */
		face(ID_COLOR_COMMENTS, 244, -1, 0);        /* grey   */
		face(ID_COLOR_BLOCK,    244, -1, 0);
		face(ID_COLOR_STRING,    64, -1, 0);        /* olive green */
	} else {
		face(ID_COLOR_KEYWORD,  C_MAGENTA, -1, FE_BOLD);
		face(ID_COLOR_DIGITS,   C_RED,     -1, 0);
		face(ID_COLOR_COMMENTS, C_BLUE,    -1, 0);
		face(ID_COLOR_BLOCK,    C_BLUE,    -1, 0);
		face(ID_COLOR_STRING,   C_GREEN,   -1, 0);
	}
}

static void install_face(int id)
{
	screen_set_face(id, color_fg[id], color_bg[id], color_attr[id]);
}

/* A face terminal.c made for the colours a program uses (M-x term) */
void term_face(int id, long fg, long bg, int attr)
{
	if (id < ID_COLOR_TERM_POOL || id > FE_MAX_COLOR) return;
	face(id, fg, bg, attr);
	if (colors_ready) install_face(id);
}

/* draw with a face from now on */
void face_on(int id)
{
	screen_face(id);
}

/*
 * (set-color :keyword :red) ends up here.  Colours are 0-255 or -1 for
 * the terminal default; attr is a combination of the FE_* bits.
 */
int fe_set_color(int id, long fg, long bg, int attr)
{
	if (id < 1 || id > FE_MAX_COLOR) return 0;
	user_fg[id] = fg;
	user_bg[id] = bg;
	user_attr[id] = attr;
	user_set[id] = 1;
	if (colors_ready) {
		face(id, fg, bg, attr);
		install_face(id);
	}
	return 1;
}

/*
 * Used by the Lisp colour theme (lisp/theme.lisp) while init_colors runs:
 * like fe_set_color, but it sets the theme's face, which the user's own
 * set-color calls still override.
 */
int fe_set_theme_face(int id, long fg, long bg, int attr)
{
	if (id < 1 || id > FE_MAX_COLOR) return 0;
	face(id, fg, bg, attr);
	return 1;
}

/* number of colours the terminal supports (0 before curses starts) */
int fe_colors(void)
{
	return colors_ready ? screen_colors() : 0;
}

/* built-in fallback, then the Lisp theme, then the user's own faces */
static void apply_faces(void)
{
	int i;
	char ncolors[16];

	default_theme(screen_colors() >= 256);
	colors_ready = 1;
	snprintf(ncolors, sizeof(ncolors), "%d", screen_colors());
	call_lisp_event("colors", ncolors);
	for (i = 1; i <= FE_MAX_COLOR; i++) {
		if (user_set[i])
			face(i, user_fg[i], user_bg[i], user_attr[i]);
		install_face(i);
	}
}

void init_colors(void)
{
	apply_faces();
}

/* re-run the theme, e.g. after lisp/theme.lisp was edited and reloaded */
void fe_reapply_colors(void)
{
	if (!colors_ready) return;
	apply_faces();
	redraw();
}

/* ------------------------------------------------------------------ */
/* Functions called from Lisp                                          */
/* ------------------------------------------------------------------ */

/* movement */
void fe_backward_char(int n)    { while (n-- > 0) left(); }
void fe_forward_char(int n)     { while (n-- > 0) right(); }
void fe_backward_word(int n)    { while (n-- > 0) backward_word(); }
void fe_forward_word(int n)     { while (n-- > 0) forward_word(); }
void fe_backward_page(int n)    { while (n-- > 0) backward_page(); }
void fe_forward_page(int n)     { while (n-- > 0) forward_page(); }
void fe_next_line(int n)        { while (n-- > 0) down(); }
void fe_previous_line(int n)    { while (n-- > 0) up(); }
void fe_beginning_of_line(void) { lnbegin(); }
void fe_end_of_line(void)       { lnend(); }
void fe_beginning_of_buffer(void) { beginning_of_buffer(); }
void fe_end_of_buffer(void)     { end_of_buffer(); }
void fe_goto_line(int n)        { goto_line(n); }

/* point and mark */
long fe_get_point(void)         { return curbp->b_point; }
long fe_get_mark(void)          { return curbp->b_mark; }
long fe_buffer_size(void)       { return document_size(curbp); }
void fe_set_mark(void)          { i_set_mark(); }

/* the mark at offset P (negative: no mark), without touching the region state */
void fe_set_mark_at(long p)
{
	long size = document_size(curbp);
	if (p > size) p = size;
	curbp->b_mark = p < 0 ? NOMARK : p;
}

/* is the region active (shaded)?  Set it with fe_set_mark_active */
int  fe_mark_active(void)       { return mark_active && curbp->b_mark != NOMARK; }
void fe_set_mark_active(int on) { mark_active = on ? 1 : 0; }

void fe_set_point(long p)
{
	long size = document_size(curbp);
	if (p < 0) p = 0;
	if (p > size) p = size;
	curbp->b_point = p;
}

/* the character (byte) at the given offset, or -1 */
int fe_char_at(long p)
{
	if (p < 0 || p >= document_size(curbp)) return -1;
	return *ptr(curbp, p);
}

/*
 * Copy up to LEN bytes of the current buffer, starting at offset START,
 * into OUT.  Returns the number of bytes copied.  Used by the Lisp side to
 * read text in bulk (indentation, scanning) instead of byte by byte.
 */
long fe_copy_text(long start, long len, char *out)
{
	long size = document_size(curbp);
	long i;

	if (start < 0) start = 0;
	if (start + len > size) len = size - start;
	for (i = 0; i < len; i++)
		out[i] = (char) *ptr(curbp, start + i);
	return len < 0 ? 0 : len;
}

/*
 * (fe-syntax-open ID FROM TO): where a string or comment that is still
 * open at TO began, scanning the current buffer from FROM (a place where
 * none is open) with the tokenizer of language ID (highlight.c); -1 if
 * none is open, -2 if the language has no tokenizer.  Scanning 8 MB takes
 * milliseconds here; in Scheme it took half a second (tests/speed.sh).
 */
long fe_syntax_open(long id, long from, long to)
{
	long size = document_size(curbp), gap, r;
	const unsigned char *text;

	if (from < 0) from = 0;
	if (to > size) to = size;
	if (to <= from) return -1;
	/* the text read in place: if the gap is inside [FROM, TO), it moves
	   to TO, which is the line of point, where the next edit puts it */
	gap = curbp->b_gap - curbp->b_buf;
	if (from < gap && to > gap) {
		(void) movegap(curbp, (point_t) to);
		gap = curbp->b_gap - curbp->b_buf;
	}
	text = to <= gap ? curbp->b_buf + from : curbp->b_egap + (from - gap);
	r = highlight_open_id((int) id, text, (int) (to - from));
	return r < 0 ? r : r + from;
}

/*
 * (fe-buffer-search STRING FROM TO): the offset of the first STRING in the
 * current buffer in [FROM, TO), or -1; point does not move.  A primitive
 * like Emacs's search-forward: markdown.scm and org.scm look for the lines
 * of ``` and #+BEGIN_SRC with it instead of reading the text before the
 * line in Scheme.
 */
long fe_buffer_search(char *s, long from, long to)
{
	long size = document_size(curbp), n = (long) strlen(s);
	long gap = curbp->b_gap - curbp->b_buf;
	char_t *pre = curbp->b_buf, *post = curbp->b_egap;
	long p, k;

	if (from < 0) from = 0;
	if (to > size) to = size;
	if (n == 0) return from <= to ? from : -1;
	for (p = from; p + n <= to; p++) {
		if ((p < gap ? pre[p] : post[p - gap]) != (char_t) s[0]) continue;
		for (k = 1; k < n; k++) {
			long q = p + k;
			if ((q < gap ? pre[q] : post[q - gap]) != (char_t) s[k]) break;
		}
		if (k == n) return p;
	}
	return -1;
}

/* offset of the start of the logical line containing P */
long fe_line_start(long p)
{
	long size = document_size(curbp);
	if (p < 0) p = 0;
	if (p > size) p = size;
	return lnstart(curbp, p);
}

/* editing */
void fe_insert(char *s)         { insert_string(s); }
void fe_backward_delete_char(int n) { while (n-- > 0) backsp(); }
void fe_delete_char(int n)      { while (n-- > 0) delete(); }
void fe_kill_region(void)       { cut(); }
void fe_copy_region(void)       { copy(); }
void fe_yank(void)              { paste(); }
void fe_kill_line(void)         { killtoeol(); }
void fe_undo(void)              { undo_command(); }

/* the current buffer's id (see b_id), and its modified flag */
/* Without a buffer yet (chezemax --eval of a test program, before the first
 * buffer): -1, not a crash.  undo.scm asks for it when a history is
 * forgotten (tests/history-limits.sh crashed, 24 December 2026). */
long fe_buffer_id(void)         { return curbp ? curbp->b_id : -1; }
void fe_set_modified(int on)
{
	/* shard.c: undo back to a shard as read; another shard may be edited */
	if (!on && curbp->b_shard && shard_others_edited(curbp)) on = 1;
	if (on) add_mode(curbp, B_MODIFIED);
	else delete_mode(curbp, B_MODIFIED);
}

/* delete the bytes from START to END exactly (undo uses it) */
void fe_delete_region(long start, long end)
{
	long size = document_size(curbp);
	long len;

	if (read_only_refuses()) return;
	if (start < 0) start = 0;
	if (end > size) end = size;
	if (end <= start) return;
	len = end - start;
	curbp->b_point = movegap(curbp, start);
	/* the bytes are now at the end of the gap; report them before dropping them */
	record_change(curbp, 'd', start, curbp->b_egap, len);
	curbp->b_egap += len;
	curbp->b_point = start;
	/* the mark has followed the deletion (record_change, undo.c) */
	add_mode(curbp, B_MODIFIED);
}

/* insert LEN bytes exactly, at P (undo uses it: the bytes need not be UTF-8) */
void fe_insert_bytes(long p, char *bytes, long len)
{
	long size = document_size(curbp);

	if (read_only_refuses()) return;
	if (len <= 0) return;
	if (p < 0) p = 0;
	if (p > size) p = size;
	if (len >= curbp->b_egap - curbp->b_gap && !growgap(curbp, len))
		return;
	curbp->b_point = movegap(curbp, p);
	memcpy(curbp->b_gap, bytes, len);
	curbp->b_gap += len;
	record_change(curbp, 'i', p, (char_t *) bytes, len);
	curbp->b_point = p + len;
	/* a mark after P has followed the insertion (record_change, undo.c);
	   the scripts' insertions also push on a mark at P, as they always did */
	if (curbp->b_mark == p)
		curbp->b_mark += len;
	add_mode(curbp, B_MODIFIED);
}
void fe_discard_undo_history(void) { discard_undo_history(); }

/* clipboard */
/* (fe-scrap-length): the bytes of the last kill, without copying them:
   core.scm asks before it takes a kill into the kill ring */
long fe_scrap_length(void) { return scrap != NULL ? (long) nscrap : 0; }

char *fe_get_clipboard(void)
{
	static char empty[] = "";
	char *p = (char *) get_scrap();
	return p == NULL ? empty : p;
}

/* the text C-y inserts, without touching the system clipboard */
void fe_set_scrap(char *str)
{
	/*
	 * the string belongs to Lisp, take a malloc'd copy so that the
	 * editor can later free() it like any other scrap
	 */
	size_t len = strlen(str);
	unsigned char *p = malloc(len + 1);
	assert(p != NULL);
	memcpy(p, str, len + 1);
	set_scrap(p);
}

/* the text C-y inserts, also put on the system clipboard */
void fe_set_clipboard(char *str)
{
	fe_set_scrap(str);
	screen_set_clipboard(str);
	clipboard_copied_scrap();
}

/* how the system clipboard is reached (screen.h) */
char *fe_clipboard_tool(void)
{
	return (char *) screen_clipboard_tool();
}

/* put STR on the system clipboard only: what C-y inserts is unchanged
 * (copy-on-select: the next C-y takes it in, as another program's copy) */
void fe_set_system_clipboard(char *str)
{
	screen_set_clipboard(str);
}

/*
 * What other programs put on the system clipboard, or NULL.  NULL too when
 * the clipboard holds exactly the text C-y inserts: then it is this
 * editor's own last C-w or M-w, nothing new to adopt (and a cut of 21 MB is
 * not read back into C and into the compiled program at the next C-y).
 *
 * The clipboard may not give back what it was given: a C string stops at
 * a NUL byte, and pbcopy may change bytes that are not UTF-8.  Then the
 * first read after this editor's own copy (clipboard_copied_scrap) is
 * taken for that copy as the clipboard keeps it, and remembered (its
 * length and a hash), so that C-y inserts the cut and not its damaged
 * image (tests/paste-stress.sh).  The text another program copies after
 * it differs, and is adopted.
 *
 * fe_system_clipboard_length reads it and keeps it for what follows in the
 * same command: fe_get_system_clipboard, which hands it to Lisp, or
 * fe_system_clipboard_to_scrap, which makes it what C-y inserts without
 * passing it through Lisp (for a text too long for the kill ring, or with
 * NUL bytes, which a Lisp string from C cannot carry).
 */
static char *clipboard_read = NULL;    /* read by fe_system_clipboard_length */
static size_t clipboard_len = 0;       /* its bytes, NUL bytes included */
static int own_copy_pending = 0;       /* the scrap was put on the clipboard */
static int own_image_known = 0;        /* and the clipboard keeps it as: */
static size_t own_image_len = 0;
static unsigned long long own_image_hash = 0;

static unsigned long long clip_hash(const char *s, size_t n)
{
	unsigned long long h = 1469598103934665603ULL;        /* FNV-1a */
	size_t i;
	for (i = 0; i < n; i++) { h ^= (unsigned char) s[i]; h *= 1099511628211ULL; }
	return h;
}

/* 1 when the N bytes of S are UTF-8 with no NUL: what the clipboard gives
 * back whole, since nothing in them can be cut or changed */
static int clip_clean(const unsigned char *s, size_t n)
{
	size_t i = 0;
	while (i < n) {
		unsigned c = s[i];
		size_t k, need;
		unsigned long cp;
		if (c == 0) return 0;
		if (c < 0x80) { i++; continue; }
		if (c >= 0xC2 && c <= 0xDF) { need = 1; cp = c & 0x1F; }
		else if (c >= 0xE0 && c <= 0xEF) { need = 2; cp = c & 0x0F; }
		else if (c >= 0xF0 && c <= 0xF4) { need = 3; cp = c & 0x07; }
		else return 0;
		if (i + need >= n) return 0;            /* cut short */
		for (k = 1; k <= need; k++) {
			if ((s[i + k] & 0xC0) != 0x80) return 0;
			cp = (cp << 6) | (s[i + k] & 0x3F);
		}
		if ((need == 2 && cp < 0x800) || (need == 3 && (cp < 0x10000 || cp > 0x10FFFF)) ||
		    (cp >= 0xD800 && cp <= 0xDFFF)) return 0;
		i += need + 1;
	}
	return 1;
}

/* This editor put the scrap on the system clipboard.  Text that is UTF-8
 * without NUL comes back whole, and then the first read finds it the same:
 * anything else is another program's copy, made after (copied in a browser
 * after a C-k, and then C-y: the browser's text, not the kill).  Only a
 * scrap the clipboard may damage makes the first read stand for it. */
void clipboard_copied_scrap(void)
{
	const unsigned char *s = (const unsigned char *) get_scrap();
	own_copy_pending = s != NULL && !clip_clean(s, (size_t) nscrap);
	own_image_known = 0;
}

static char *read_system_clipboard(size_t *len)
{
	const char *s = (const char *) get_scrap();
	int same = 0;
	char *text = screen_get_clipboard_unless(s, s != NULL ? (size_t) nscrap : 0, len, &same);
	if (same) { own_copy_pending = 0; return NULL; }        /* our copy, whole */
	if (text == NULL) return NULL;
	if (own_copy_pending) {                 /* our copy, as the clipboard keeps it */
		own_copy_pending = 0;
		own_image_known = 1;
		own_image_len = *len;
		own_image_hash = clip_hash(text, *len);
		free(text);
		*len = 0;
		return NULL;
	}
	if (own_image_known && *len == own_image_len && clip_hash(text, *len) == own_image_hash) {
		free(text);
		*len = 0;
		return NULL;
	}
	own_image_known = 0;                    /* another program's copy */
	return text;
}

long fe_system_clipboard_length(void)
{
	free(clipboard_read);
	clipboard_read = read_system_clipboard(&clipboard_len);
	return clipboard_read != NULL ? (long) clipboard_len : 0;
}

/* (fe-system-clipboard-nul): 1 when the text read has a NUL byte */
int fe_system_clipboard_nul(void)
{
	return clipboard_read != NULL && memchr(clipboard_read, '\0', clipboard_len) != NULL;
}

int fe_system_clipboard_to_scrap(void)
{
	if (clipboard_read == NULL) return 0;
	set_scrap_len((unsigned char *) clipboard_read, (point_t) clipboard_len);
	clipboard_read = NULL;
	return 1;
}

/* Lisp copies the string at once; it is freed at the next call */
char *fe_get_system_clipboard(void)
{
	static char *last = NULL;
	size_t len;
	free(last);
	if (clipboard_read != NULL) {
		last = clipboard_read;
		clipboard_read = NULL;
	} else {
		last = read_system_clipboard(&len);
	}
	return last;
}

/* searching: returns 1 when found (and moves there), 0 otherwise */
int fe_search_forward(char *str)
{
	point_t found = search_forward(str);
	move_to_search_result(found);
	return found != -1;
}

int fe_search_backward(char *str)
{
	point_t found = search_backwards(str);
	move_to_search_result(found);
	return found != -1;
}

/* buffers */
int   fe_buffer_count(void)          { return count_buffers(); }
char *fe_buffer_name(void)           { return get_current_bufname(); }
char *fe_buffer_filename(void)       { return curbp->b_fname; }
int   fe_buffer_modified(void)       { return curbp && (curbp->b_flags & B_MODIFIED) != 0; }
/* The first buffer with changes not saved, as C-x C-c counts them (not
   the special ones), or "": normal mode's :q */
char *fe_modified_buffer(void)
{
	for (buffer_t *bp = bheadp; bp != NULL; bp = bp->b_next)
		if (!(bp->b_flags & B_SPECIAL) && (bp->b_flags & B_MODIFIED))
			return bp->b_bname;
	return "";
}
int   fe_buffer_read_only(void)      { return (curbp->b_flags & B_READONLY) != 0; }
void  fe_set_read_only(int on)       { if (on) add_mode(curbp, B_READONLY); else delete_mode(curbp, B_READONLY); }
int   fe_select_buffer(char *name)   { return select_buffer(name); }
int   fe_kill_buffer(char *name)     { return delete_buffer_byname(name); }
int   fe_save_buffer(char *name)     { return save_buffer_byname(name); }
void  fe_find_file(char *fname)      { readfile(fname); }
void  fe_list_buffers(void)          { list_buffers(); }
char *fe_rename_buffer(char *name)   { return rename_current_buffer(name); }

/* windows and display */
/* Window layout changed by a script: repaint everything on the next update,
 * or rows the new layout makes shorter keep stale text at their ends. */
static void relayout(void)
{
	if (screen_active()) { screen_clear(); mark_all_windows(); }
}

void fe_delete_other_windows(void)   { delete_other_windows(); relayout(); }
void fe_other_window(void)           { other_window(); }
void fe_split_window(void)           { split_window(); relayout(); }
void fe_update_display(void)         { if (screen_active() && curwp != NULL) update_display(); }
void fe_refresh(void)                { if (screen_active()) redraw(); }
void fe_delete_window(void)          { delete_window(); }
int  fe_window_count(void)           { return count_windows(); }
int  fe_window_rows(void)            { return curwp == NULL ? 0 : curwp->w_rows; }
void fe_recenter(void)               { if (screen_active()) recenter(); }

/* show the selected window from offset P (the start of a line) */
void fe_set_window_start(long p)
{
	if (p < 0) p = 0;
	if (p > document_size(curbp)) p = document_size(curbp);
	curbp->b_page = p;
	if (curbp->b_point < p)
		curbp->b_point = p;
}
int  fe_line_number(long p)          { return line_number(curbp, p); }

/*
 * Run a command of the C core by name ("query-replace", "exec-lisp-command"
 * ...).  Returns 0 when there is no such command.
 */
/* run the C core's binding of the key NAME ("C-x C-s"); 0 if it has none */
int fe_run_c_key(char *name)
{
	keymap_t *k;
	for (k = keymap; k->key_name != NULL; k++)
		if (strcmp(k->key_name, name) == 0) {
			whatKey = k->key_name;
			(k->func)();
			return 1;
		}
	return 0;
}

int fe_execute_command(char *name)
{
	command_t *fn;
	for (fn = commands; fn->name != NULL; fn++)
		if (strcmp(fn->name, name) == 0) {
			whatKey = fn->name;
			(fn->func)();
			return 1;
		}
	return 0;
}

/* the name of the C command number I, or NULL after the last one */
char *fe_command_name(int i)
{
	int n;
	for (n = 0; n < i && commands[n].name != NULL; n++)
		;
	return commands[n].name;
}

/* message line */
void fe_message(char *s)             { msg("%s", s); }
void fe_clear_message_line(void)     { if (screen_active()) clear_message_line(); }
void fe_log_debug(char *s)           { debug("%s", s); }
void fe_log_message(char *s)         { log_message(s); }

/* keyboard */
char *fe_get_key(void)
{
 for (;;) {
  char *key = fe_get_input_key();
  if (key_return == &idle_key) continue;
  if (key_return && key_return->func == editor_mouse_event &&
      (mouse_button & 32) && (mouse_button & 3) == 3) continue;
  return key;
 }
}

char *fe_get_key_name(void)
{
	return key_return == NULL ? "" : key_return->key_name;
}

char *fe_get_key_binding(void)
{
	return key_return == NULL ? "" : key_return->key_desc;
}

/* prompt on the message line; returns a static buffer */
char *fe_prompt(char *prompt, char *initial)
{
	static char response[TEMPBUF];
	safe_strncpy(response, initial, TEMPBUF);
	if (!getinput(prompt, response, TEMPBUF - 1, F_NONE))
		response[0] = '\0';
	return response;
}

/* misc */
void  fe_shell_command(char *cmd)    { shell_command(cmd); }
int   fe_add_mode_global(char *mode) { return add_mode_global(mode); }
char *fe_version(void)               { return get_version_string(); }
void  fe_quit(void)                  { done = 1; }
int   fe_screen_rows(void)           { return screen_active() ? screen_rows() : 0; }
int   fe_screen_cols(void)           { return screen_active() ? screen_cols() : 0; }

/* can this back end start here?  (the GUI needs a display) */
int fe_screen_probe(void)            { return screen_probe(); }

/* which back end this library was built with: "terminal" or "gui" */
const char *fe_backend(void)         { return screen_backend(); }

/*
 * GUI settings, given by lisp/gui.lisp before fe_main (no-ops in the
 * terminal library).  Colours as in fe_set_color.
 */
void fe_gui_set_font(char *path, int points)          { screen_set_font(path, points); }
void fe_gui_set_colors(long fg, long bg, long cursor) { screen_set_default_colors(fg, bg, cursor); }
void fe_gui_set_option(char *name, int value)         { screen_set_option(name, value); }

/* Help queries inspect bindings without reading or executing a key. */
char *fe_key_command(char *name)
{
 for (keymap_t *k = key_map ? key_map : keymap; k->key_bytes != NULL; k++)
  if (strcmp(k->key_name, name) == 0) return k->key_desc;
 return "";
}

/* -3: release, -2: motion, -1: press outside a button, otherwise action id. */
int fe_mouse_menu_hit(void)
{
 if (mouse_release) return -3;
 if ((mouse_button & (32 | 64)) || (mouse_button & 3) != 0) return -2;
 return menu_hit(mouse_row, mouse_col);
}

/* Editable filename prompt with the same completion as Save As. */
char *fe_file_prompt_default(char *question, char *initial)
{
 static char response[4096];
 safe_strncpy(response, initial, sizeof response);
 if (!getfilename_default(question, response, sizeof response - 1)) response[0] = 0;
 return response;
}
